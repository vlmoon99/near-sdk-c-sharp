# Findings: wasm imports vs. the current NEAR runtime (Wasmtime)

Status: **checked on testnet. The imports are clean and deploy works. Every method call works but
costs ~44 Tgas, and errors burn all prepaid gas.** Task COM-23 (W1). Date: 2026-12-06.
Nothing was deployed to mainnet.

Companion doc: `docs/FINDINGS-mainnet-failure.md` (COM-22) explains the old bulk-memory failure
and why protocol 84 fixed it. This doc does not repeat it.

## TL;DR

| Check | Result |
|---|---|
| Import modules | only `env` (7 imports). No WASI imports in the final module. |
| Import names/signatures | all 57 SDK bindings match nearcore's host function list exactly (after the snake_case rename) |
| Wasm features used | MVP + `bulk-memory` + `sign-extension` + `saturating-float-to-int`. All are enabled in nearcore. |
| nearcore limits | all are well within the limits (functions, locals, body size, table, size) |
| Deploy on testnet (protocol 89) | **OK**: 46.4 Tgas, 638 KB |
| Calls on testnet | **all 8 methods return the right result** |
| Gas per call | **~44 Tgas for a no-op method** (~42 Tgas `WASM_INSTRUCTION`) |
| Error path | **a managed exception burns all prepaid gas** (`Exceeded the prepaid gas`) |

Runtime facts (queried 2026-12-06): **mainnet is protocol 88 (nearcore 2.14.1), testnet is protocol
89 (2.15.0-rc.1)**. Both use `vm_kind: Wasmtime`. The plan says "protocol 84". That is the version
that switched to Wasmtime; today's target is 88/89.

## 1. What I built

- Source: `ContractProof/` from `develop` @ `59ba4e7`, built with its own script,
  `scripts/build_smart_contract.sh` (publish → `wasm-tools component unbundle` → `wasm2wat` →
  perl rename `-`→`_` in `env` imports → `wat2wasm`).
- Toolchain (throwaway Docker image, linux/arm64): `mcr.microsoft.com/dotnet/sdk:10.0`
  (SDK 10.0.404), WASI SDK 27, wasm-tools 1.243.0, wabt from Debian.
- The floating `Microsoft.DotNet.ILCompiler.LLVM 10.0.0-*` resolved to
  **`10.0.0-rc.1.26357.1`**, and the build warned:
  `Wasi SDK version 27.0 is being used. This differs from the expected 29.0`.
- Output: `contract.wasm`, 638,629 bytes,
  sha256 `3e1ae96b55a82923d4e104fed881803abee992c9409d3de618eba9ccaedace9d` (not committed).
- **NativeAOT-LLVM has no macOS host package** (`runtime.osx-arm64.*` does not exist on the
  dotnet-experimental feed; only `linux-x64`, `linux-arm64`, `win-x64`). macOS developers must
  build in Docker/Linux.

## 2. Imports and exports

```text
$ wasm-objdump -x -j Import contract.wasm
 - func[0] <- env.input
 - func[1] <- env.log_utf8
 - func[2] <- env.read_register
 - func[3] <- env.register_len
 - func[4] <- env.storage_read
 - func[5] <- env.storage_write
 - func[6] <- env.value_return

$ wasm-objdump -x -j Export contract.wasm
 memory, _initialize, retrieve, store, greet, loginput, returnvalueinput,
 helloworld, returnvalue, returnowner, cabi_realloc
```

- **No WASI imports survive.** The C++ stubs in `stubs/stubs.cpp` satisfy every
  `wasi_snapshot_preview1` import at link time. Only `env` remains. nearcore rejects any import
  module other than `env` (`prepare_v3.rs`: `import.module != "env"` → `PrepareError::Instantiate`).
- **The `-`→`_` rename is load-bearing.** The bindings use WIT kebab-case names
  (`DllImport("env", EntryPoint = "read-register")`). Without the perl step the module imports
  `env.read-register`, which fails at the first call with `Link Error: unknown or invalid import`
  (confirmed in COM-22). Note that nearcore's prepare step does **not** check import names or
  types; a bad import only fails when a method is called, not on deploy.
- **Extra exports:** `_initialize` (WASI reactor init) and `cabi_realloc` (component ABI) are
  public contract methods. `cabi_realloc` takes params, so NEAR cannot call it. Anyone can call
  `_initialize`. It should not be exported.
- **Unused bindings are dropped.** Only the 7 host functions that the contract uses are imported,
  so binding all 57 costs nothing.

### 2.1 SDK bindings vs. nearcore host functions

I compared `ContractProof/wasi_interfaces_type/smartcontract.wit` (the same 57 functions as
`lib/NearSystemImports.cs`) with `runtime/near-vm-runner/src/imports.rs` at nearcore `1905aa5`
(2026-12-04). After `-`→`_`: **57/57 names exist and 57/57 signatures match** (all `u64`;
`promise_yield_resume` returns `u32` on both sides).

Host functions that the SDK does **not** bind yet:

| Group | Functions | Notes |
|---|---|---|
| Should bind for beta | `panic`, `abort`, `chain_id`, `current_contract_code`, `refund_to_account_id`, `promise_set_refund_to` | `panic` is needed for a cheap abort (see 4.2) |
| Crypto | `sha3_256/384/512` (gate `sha3_host_fns`, p87), `p256_verify`, `ml_dsa_verify` (gate p87), `bls12381_*` (9 fns) | after the beta |
| Global contracts | `promise_batch_action_{deploy,use}_global_contract[_by_account_id]` | after the beta |
| State init / universal accounts | `promise_batch_action_state_init[_by_account_id]`, `set_state_init_data_entry`, `universal_state_init_to_account_id`, `promise_batch_action_universal_state_init` (gate p88) | after the beta |
| Gas keys | `promise_batch_action_transfer_to_gas_key`, `promise_batch_action_add_gas_key_with_{full_access,function_call}` | after the beta |
| Yield with id | `promise_yield_create_with_id`, `promise_yield_resume_with_yield_id` | after the beta |
| Do not bind | `storage_iter_*` (deprecated), `finite_wasm_*`, `gas_seen_from_wasm` (injected by the gas meter), `sandbox_debug_log` (sandbox builds only), `sleep_nanos`, `burn_gas` (`test_features` only) | |

A function that is behind a protocol gate is only linkable on protocols where the gate is on.
Contracts that import a sha3/ml-dsa function fail on a protocol < 87 node.

## 3. Wasm features and limits

```sh
# all features except one → which ones are required
REQUIRED: saturating-float-to-int
REQUIRED: sign-extension
REQUIRED: bulk-memory
```

nearcore `features.rs`: `SATURATING_FLOAT_TO_INT = true`, `SIGN_EXTENSION = true`,
`REFTYPES_BULK_MEMORY = true` (protocol ≥ 84). SIMD, exceptions, tail-call, multi-value and
threads are `false`; the module uses none of them. Opcode counts: `memory.fill` ×110, `memory.copy`
×26, `trunc_sat` ×39, `extend{8,16}_s` ×30, `call_indirect` ×495. No `try`/`throw`/`v128`.

Limits from `parameters.yaml` (+ `87.yaml`, which added `min_contract_size_per_local: 2`):

| Limit | nearcore | contract.wasm |
|---|---:|---:|
| `max_contract_size` | 4,194,304 | 638,629 |
| `max_functions_number_per_contract` (incl. imports) | 10,000 | 2,346 |
| `max_locals_per_contract` / size÷2 (p87) | 1,000,000 / 319,314 | 5,724 declared locals |
| `max_function_body_size` | 196,608 | 12,046 (largest) |
| `max_tables_per_contract` | 1 | 1 |
| `max_elements_per_contract_table` | 10,000 | 659 |
| memory | normalized by nearcore (the module's own memory is replaced) | declares 18..32768 pages |

None of these will block examples of hello/counter/FT size. The locals rule (p87) is the one to
watch if the binary grows (e.g., a JSON library).

## 4. Testnet run

Throwaway account `csharp-sdk-w1-1796591700.testnet` (faucet-funded; the key stays in the
runner's local keychain, not in the repo). near-cli-rs 0.31.1.

| Call | Result | Gas burnt (receipt) |
|---|---|---|
| deploy (`DeployContract`, 638 KB) | OK, tx `8eavNVeg4X8xhiuFSX269wr41veguuoQn58WDVeEku9j` | 41.53 Tgas |
| view `returnowner` | `vlmoon.near` | – |
| view `returnvalue` | `hello world` | – |
| view `helloworld` | log `hello world` | – |
| view `returnvalueinput {"hello":"world"}` | echoes input | – |
| view `loginput {"hello":"world"}` | log `Received input: {"hello":"world"}` | – |
| view `greet "Vlad"` | `Hello, Vlad!` | – |
| tx `store "TestData"` | log `Stored: TestData`, tx `HBtbCUvMLQkB5cJxRurrGfz8CKNhnsLNKBVxTr76XzHV` | **43.73 Tgas** |
| view `retrieve` (after store) | `TestData` | – |
| tx `returnowner` (no-op) | OK, tx `BoA5TRXqR2J51PKupqXmuahSiGWC7og73GK1VVnshCFN` | **~44 Tgas** |
| view `retrieve` (before store, key missing) | `HostError(GasLimitExceeded)` | all view gas |
| tx `greet ""` (empty input) | logs the error, then `Exceeded the prepaid gas`, tx `9k4GyzNrZ9TojDaZwK5Xz4mvcBCPvHpzREpeXpyTUhZz` | **all 50 Tgas** |

### 4.1 Fixed cost per call (~42 Tgas)

Gas profile of `store`: `WASM_INSTRUCTION` 41.96 Tgas, `CONTRACT_LOADING_BYTES` 0.70 Tgas,
`STORAGE_WRITE_BASE` 0.13 Tgas, everything else < 0.02 Tgas. At 822,756 gas per instruction that
is **~51 million wasm instructions** before the method body does any real work. Every export starts
by calling a runtime-entry helper (in the stripped binary, `func 665` is called first by each
export), so the cost is almost certainly NativeAOT runtime/GC initialization, repeated on every
call because NEAR creates a fresh instance each time. This makes cross-contract calls hard
(300 Tgas per transaction) and is the top risk for the SDK. Needs a profile (follow-up C).

### 4.2 Errors burn all gas

Confirmed: `Execute()` logs and rethrows, and the call then runs until the gas runs out instead of
trapping. Likely cause (not traced yet): the unhandled exception goes to the .NET fail-fast path,
which ends in WASI `proc_exit`/abort. Our stub makes `proc_exit` a no-op that **returns**, so
nothing traps. Two consequences:

- A failed call costs the caller **all prepaid gas** (50 Tgas in the test), not ~44 Tgas.
- The error is not a clean `FunctionCallError` with a message. Callers and tests only see
  `Exceeded the prepaid gas`.

Fix: at the export boundary, catch exceptions and call `env.panic_utf8(msg)`. Make the
`proc_exit`/abort stubs trap (`__builtin_trap()`) so that nothing can return from them.

The `retrieve`-before-`store` case is the same bug. `storage_read` returns 0 for a missing key,
`StorageRead` throws `ErrFailedToReadKey`, and the call runs out of gas.

## 5. Other problems found on the way

1. **Private key in git:** `ContractProof/near_creds/test.near.json` holds an ed25519 private key
   for `test.near` (the localnet account used by the deploy scripts). It must be removed. If the
   key was ever used outside a throwaway localnet, rotate it.
2. **Build outputs in git:** `ContractProof/stubs/stubs.o`, `WasmCase1/stubs/stubs.o`,
   `Case1/wasm_case_1.wasm`. There is no `.gitignore`. The `.o` files should be built from
   `stubs.cpp` in the Docker build.
3. **The build script ignores errors:** `wasm-tools component unbundle ... || true` and
   `wasm2wat ... || true`, so a broken step still produces a stale or missing `contract.wasm`.
   There is no import check at the end.
4. **Floating toolchain:** `10.0.0-*` picked a different `rc` build than the one that produced the
   old contract, with a WASI SDK version mismatch warning (27 vs. expected 29).
5. **`stubs.cpp` returns fake values:** `args_sizes_get` reports `argc = 100` with no argv buffer,
   `random_get` writes 4 zero bytes whatever length is asked, and `clock_time_get` returns 0 without writing the result.
   If any runtime path relies on them it reads garbage. Contracts must use `env.random_seed` and
   `env.block_timestamp` instead, and the stubs should trap or return `ENOSYS`.
6. **`ReadRegisterSafe` bug:** it calls `AssertValidAccountId(length.ToString())` on every register
   read (`NearBlockchainEnv.cs:89`). That is a wrong check and wasted gas.
7. **Exports are lowercase-only by convention:** method names come from `EntryPoint`, so an
   attribute-based API must generate them (tracked by the API task).

## 6. Cleanup needed (summary)

1. Build: pin .NET SDK + `ILCompiler.LLVM` + WASI SDK (29) in Docker; fail on every step; build
   `stubs.o` from source; drop `|| true`.
2. Imports: use snake_case `EntryPoint` names directly, so the perl/`wat2wasm` round-trip is not
   needed. Ideally link a core module without the component/WIT step.
3. Strip `_initialize` and `cabi_realloc` from the exports.
4. Add a CI check: imports ⊆ `env.*` ∩ nearcore host list with the same signatures, required wasm
   features ⊆ {bulk-memory, sign-ext, sat-float}, and the nearcore limits from section 3.
5. Errors → `panic_utf8`; stubs trap.
6. Profile and reduce the ~42 Tgas start-up cost.
7. Remove the committed key and build outputs; add `.gitignore`.

## How to reproduce

```sh
docker build -t csnear-w1 - <<'EOF'
FROM mcr.microsoft.com/dotnet/sdk:10.0
RUN apt-get update && apt-get install -y --no-install-recommends curl xz-utils wabt ca-certificates
RUN curl -sL https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-27/wasi-sdk-27.0-arm64-linux.tar.gz | tar xz -C /opt && mv /opt/wasi-sdk-27.0-arm64-linux /opt/wasi-sdk
ENV WASI_SDK_PATH=/opt/wasi-sdk
RUN curl -sL https://github.com/bytecodealliance/wasm-tools/releases/download/v1.243.0/wasm-tools-1.243.0-aarch64-linux.tar.gz | tar xz -C /opt && mv /opt/wasm-tools-1.243.0-aarch64-linux/wasm-tools /usr/local/bin/
EOF
docker run --rm -v "$PWD/ContractProof:/src" -w /src csnear-w1 bash scripts/build_smart_contract.sh
W=ContractProof/bin/Release/net10.0/wasi-wasm/publish/contract.wasm
wasm-objdump -x -j Import $W
wasm-tools validate --features=mvp,mutable-global,floats,sign-extension,saturating-float-to-int,bulk-memory,reference-types $W

near account create-account sponsor-by-faucet-service <name>.testnet autogenerate-new-keypair save-to-legacy-keychain network-config testnet create
near contract deploy <name>.testnet use-file $W without-init-call network-config testnet sign-with-legacy-keychain send
near contract call-function as-transaction <name>.testnet returnowner json-args '{}' prepaid-gas '100.0 Tgas' attached-deposit '0 NEAR' sign-as <name>.testnet network-config testnet sign-with-legacy-keychain send
```

On x86-64 hosts use the `x86_64-linux` WASI SDK and wasm-tools archives.

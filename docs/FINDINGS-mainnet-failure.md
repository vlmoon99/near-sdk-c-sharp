# Findings: the old mainnet/testnet failure of C# contracts

Status: **reproduced, root cause confirmed, fixed by NEAR protocol 84.** Task COM-22 (W1).
Date: 2026-12-06. Nothing was deployed to mainnet; mainnet was only queried read-only.

## TL;DR

- **The failure:** the README (section 7) says a C# contract deploys, but every call fails with a
  `Deserialization` error, "because NEAR does not support bulk memory". That is correct.
- **The exact error** (reproduced on a protocol 83 node):
  `CompilationError(PrepareError(Deserialization))`. The deploy transaction succeeds, because NEAR
  only validates the code when a function is first called.
- **Root cause:** NativeAOT-LLVM (via wasi-sdk/LLVM) emits bulk-memory instructions
  (`memory.copy` x8, `memory.fill` x24 in the old contract). Up to protocol 83, nearcore validates
  contracts with `bulk_memory = false` and `reference_types = false`, so the module is rejected.
- **Fixed upstream:** protocol 84 (nearcore 2.12.0) set `reftypes_bulk_memory: true` and switched
  `vm_kind` from NearVm to Wasmtime. Mainnet is now on protocol 88 (Wasmtime,
  `reftypes_bulk_memory: true`). Testnet is on protocol 89.
- **The same old wasm now works:** deployed and called on a protocol 88 sandbox and on **testnet**
  without changes (`helloworld` logs `hello world`, `returnvalue` returns `hello world`).
- **New problems for the SDK (not blockers for deploy):**
  1. **Gas:** a trivial `helloworld` call burns **~43.5 Tgas**, of which **41.85 Tgas is
     `WASM_INSTRUCTION`**. A Rust hello-world costs a few Tgas. This is almost certainly the .NET
     runtime start-up running on every call. This is the top risk for C# on NEAR.
  2. **The import rename step is still required:** the raw linker output imports `env.log-utf8`,
     `env.value-return` (kebab-case from WIT). On protocol 88 that fails with
     `ExecutionError("Link Error: unknown or invalid import")`. The build must produce `log_utf8`.
  3. **Extra exports:** `_initialize` and `cabi_realloc` are exported as public contract methods.
  4. **Size:** 714 KB for a 2-method contract (NEAR limit is 4 MiB; cost: 0.78 Tgas loading per call).

## Evidence

### 1. Where the failure is documented

- `README.md`, section 7 "Deploy Smart Contract": mainnet and testnet "do not support bulk memory
  WASM feature", deploy gives a "Deserialization" error, so the author used a local nearcore node.
- History: `DEBUG_INSTRUCTION.md` and `csharpsdk.patch` (commit `b77509c`, removed later) show the
  author patched and built nearcore locally to debug it. `test-wasm/src/main.rs` used
  `near-workspaces 0.21` (sandbox) for the same check.

### 2. Artifacts used

The old contract wasm files were committed to git and later removed. I used them byte-for-byte
instead of rebuilding (see "Limits" for why).

| File (from commit `b77509c`) | What it is | sha256 |
|---|---|---|
| `smartcontract/test-wasm/test.wasm` | final contract after unbundle + import rename + `wat2wasm` (last built in `367f0b2`, 2025-10-14) | `2dda242bbd788cf9730b9503aa378f2b91770af97ea12ea7c6b09114d57a2aa8` |
| `smartcontract/test-wasm/unbundled-module0.wasm` | raw core module from `wasm-tools component unbundle`, before renaming | `be45f0873a3f09ec43aa5925c43c2e8e7b1b35263589663cfd30a42070a840ba` |

Get them with: `git show b77509c:smartcontract/test-wasm/test.wasm > test.wasm`.

`test.wasm` imports `env.input`, `env.log_utf8`, `env.value_return` and exports `memory`,
`_initialize`, `helloworld`, `returnvalue`, `helloworldnative`, `returnvaluenative`, `cabi_realloc`.
Its source is `smartcontract/SmartContract.cs` at the same commit. Producer metadata:
`wit-component 0.234.0`, `wit-bindgen-c 0.17.0`. The .NET packages were floating
(`Microsoft.DotNet.ILCompiler.LLVM 10.0.0-*`), so the exact ILCompiler build is not recorded.

### 3. Static check against nearcore's feature set

nearcore's validator feature set is in `runtime/near-vm-runner/src/features.rs` (2.14.1): MVP +
`sign_extension` + `saturating_float_to_int` + `mutable_global` + `floats`, plus
`reference_types` and `bulk_memory` only when `reftypes_bulk_memory` is true
(`core/parameters/res/runtime_configs/84.yaml`: `reftypes_bulk_memory: { old: false, new: true }`,
`vm_kind: { old: "NearVm", new: "Wasmtime" }`).

```sh
PRE=-all,mutable-global,saturating-float-to-int,sign-extension,floats   # protocol <= 83
wasm-tools validate --features=$PRE test.wasm
#   error: func 1018 failed to validate
#     0: bulk memory support is not enabled (at offset 0x3ce29)
wasm-tools validate --features=$PRE,bulk-memory test.wasm                  # OK: bulk memory is the only problem
wasm-tools validate --features=$PRE,bulk-memory,reference-types test.wasm  # OK (protocol >= 84)

wasm-tools validate --features=$PRE,bulk-memory unbundled-module0.wasm
#   0: zero byte expected (at offset 0x1d9f)
```

The second error is the `call_indirect` table index, which `wasm-ld` writes as a padded 5-byte
LEB (`80 80 80 80 00`). Before reference types the byte must be a single `0x00`. The `wat2wasm`
round trip in the old build script hid this, so the only error left in `test.wasm` was bulk
memory. On protocol >= 84 both encodings are valid.

### 4. Local reproduction (NEAR sandbox)

Script: [`scripts/sandbox-repro.sh`](../scripts/sandbox-repro.sh). It starts a fresh sandbox node,
deploys a wasm to `test.near` with the node's own validator key (in a temp dir, deleted on exit),
then calls the given methods. Note: it adds a `sbx<port>` connection to your near-cli config.

```sh
# macOS arm64 sandbox builds; on Linux replace Darwin-arm64 with Linux-x86_64
mkdir -p p83 p88
curl -sL https://s3-us-west-1.amazonaws.com/build.nearprotocol.com/nearcore/Darwin-arm64/2.11.0/near-sandbox.tar.gz | tar xz -C p83
curl -sL https://s3-us-west-1.amazonaws.com/build.nearprotocol.com/nearcore/Darwin-arm64/2.14.1/near-sandbox.tar.gz | tar xz -C p88
scripts/sandbox-repro.sh p83/Darwin-arm64/near-sandbox test.wasm 3130 helloworld
scripts/sandbox-repro.sh p88/Darwin-arm64/near-sandbox test.wasm 3140 helloworld returnvalue helloworldnative
```

| Node | Protocol | wasm | Deploy | Call result |
|---|---|---|---|---|
| sandbox 2.11.0 | 83 | `test.wasm` | OK (51.6 Tgas) | **`CompilationError(PrepareError(Deserialization))`** — the old failure |
| sandbox 2.14.1 | 88 | `test.wasm` | OK (51.8 Tgas) | OK: `helloworld` logs `hello world`; `returnvalue` returns `hello world`; `helloworldnative` OK |
| sandbox 2.14.1 | 88 | `unbundled-module0.wasm` | OK | `ExecutionError("Link Error: unknown or invalid import")` (kebab-case import names) |

### 5. Testnet reproduction

Account `cs-w1-repro-1796591771.testnet` (faucet-funded, made for this test only; its key is not
in the repo). Testnet: nearcore 2.15.0-rc.1, protocol 89.

| Step | Transaction | Result |
|---|---|---|
| deploy `test.wasm` | `CUEB8WwUZYaxnY27KpLfvU4iyNPkFYBAKQxk4djx2WUu` | OK, 51.8 Tgas |
| call `helloworld` | `C55VoKNy3S3r9TAdKomwpxGwyVYksFZ6uyMLsuJ5HXXw` | OK, log `hello world`, 44.1 Tgas |
| call `returnvalue` | `CrUB4p5q5ZBVk1Fd7WDT9Rt6ce5RydJDLe6sU8bjxEcp` | OK, returns `hello world`, 44.1 Tgas |
| view `returnvalue` | – | OK, `hello world` |

Gas profile of the `helloworld` receipt (`EXPERIMENTAL_tx_status`): total 43.54 Tgas;
`WASM_INSTRUCTION` 41.85 Tgas; `CONTRACT_LOADING_BYTES` 0.78 Tgas; all host calls together < 0.02 Tgas.

### 6. Mainnet (read-only)

`EXPERIMENTAL_protocol_config` on `rpc.mainnet.near.org` (2026-12-06): protocol 88,
`vm_kind: Wasmtime`, `reftypes_bulk_memory: true`. That is the same config as the protocol 88
sandbox where the old contract works. **No mainnet deploy was done** (needs the board's OK).

## Toolchain versions used for this report

| Tool | Version |
|---|---|
| wasm-tools | 1.264.0 |
| near-cli-rs | 0.31.1 |
| NEAR sandbox | 2.11.0 (protocol 83), 2.14.1 (protocol 88) |
| nearcore source read | tag 2.14.1 |
| Host | macOS 27 arm64 |
| Old contract build (from repo docs) | .NET 10 SDK, `Microsoft.DotNet.ILCompiler.LLVM 10.0.0-*`, WASI SDK 27 (earlier 24), wasm-tools/wabt unpinned |

## Root cause

1. **Confirmed:** NEAR protocol <= 83 rejected any module using bulk-memory opcodes during
   preparation, reported as `PrepareError::Deserialization`. The opcodes come from the compiled
   runtime and libc (`memcpy`/`memset` lowered to `memory.copy`/`memory.fill`; recent LLVM enables
   bulk memory by default), not from contract code, so they could not be avoided from C#. The only
   workaround then was a post-link lowering pass, which the old build did not have.
2. **Confirmed:** protocol 84 enabled reference types and bulk memory with the Wasmtime runtime, so
   the failure is gone on testnet and mainnet today, with no change to the old contract.

## What this means for the SDK plan

- W2 (pinned toolchain) can target protocol >= 84 directly. No need to lower bulk memory
  (e.g. `wasm-opt --llvm-memory-copy-fill-lowering`) unless we must support old nodes.
- **Gas is the next real blocker.** 41.85 Tgas of instructions for a log call leaves ~250 Tgas for
  real work and makes cross-contract calls expensive. Next step (new hard task): profile what runs
  before the method body (runtime init, GC heap setup/clear, static constructors) and test
  NativeAOT-LLVM switches that cut it. This needs a working build, so it comes after the W2 Docker
  toolchain.
- The build must **rename imports** (`-` to `_`) with a tool, not with `perl` on WAT, and fail if any
  import is not `env.<known NEAR host function>`. It should also **drop `_initialize` and
  `cabi_realloc` exports** (or decide that the SDK calls init itself).
- **Repo hygiene (light tasks):** `ContractProof/near_creds/test.near.json` holds a private key
  (a local-node validator key, no value on real networks, but it breaks the "never commit keys"
  rule and is in history in several paths). `stubs.o` files and `Case1/wasm_case_1.wasm` are
  committed build outputs. Remove them and add a `.gitignore`.

## Limits of this report

- **Not rebuilt from source.** NativeAOT-LLVM host packages exist only for linux-x64,
  linux-arm64 and win-x64 (feed `dotnet-experimental`; newest `10.0.0-rc.1.26357.1`). There is no
  macOS host package, and this machine has no Docker. A rebuild with the current toolchain belongs to
  the W2 Docker task. The floating `10.0.0-*` version also means the old build cannot be repeated
  exactly; W2 must pin it.
- The gas cause (runtime start-up) is a hypothesis. The gas profile shows it is wasm instructions,
  not host calls, but no instruction-level profile was done yet.

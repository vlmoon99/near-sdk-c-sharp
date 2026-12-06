# Committed keys and build outputs — inventory and cleanup plan

Audit date: 2026-12-06. Repo: `github.com/vlmoon99/near-sdk-c-sharp`.
Baseline: `develop` at `59ba4e7` (identical to `main` at the time of the audit).
Scope: read-only. **No files are deleted in this task and no history is rewritten.**
This document is the deliverable; the actual removals belong to a follow-up task.

## Summary

- One localnet credential file is committed and still in the tree:
  `ContractProof/near_creds/test.near.json` (220 B, account `test.near`).
- Two different ed25519 private keys have been committed over the repo's history
  (2025-01-12 onward). Both are still recoverable from git history today.
- Read-only RPC checks on testnet and mainnet show that **neither key is an access
  key on the public `test.near` account**, so the committed keys control no public
  funds. They are localnet/sandbox keys used by the shell scripts.
- Three build artifacts are committed in the current tree (one `.wasm`, two `.o`
  files). A larger set of `.wasm` / `.wat` / `bin/` artifacts exists only in
  history and was already removed from the tree.
- The `.gitignore` files cover only `/bin` and `/obj` per project. There is no
  root `.gitignore` and nothing ignores `*.wasm`, `*.o`, `*.bc`, `*.ll`, `.vs/`
  or `near_creds/`.
- Recommended cleanup does **not** require a history rewrite: rotate the localnet
  key, remove the file from the tree, add ignores. History rewrite is a board
  decision (see §6.4).

## 1. Credential-like files

### 1.1 Current tree

| Path | Size | sha256 (first 8) | Account | Public key | Network use |
|---|---:|---|---|---|---|
| `ContractProof/near_creds/test.near.json` | 220 B | `0ec2e4fb` | `test.near` | `ed25519:3D2HaLhjHzAHUNVhmU9WdtQfBpkJnNge4PnPFA37GZAs` | localnet (`--network-config localnet`) |

The file contains `account_id`, `public_key` and `private_key`. The private key
is **not** reproduced in this document or in the PR. It is a 96-character
`ed25519:<base58>` value.

Used by:

- `ContractProof/scripts/deploy_smart_contract.sh` — `sign-with-access-key-file ./near_creds/test.near.json`
- `ContractProof/scripts/test_smart_contract_functions_execution.sh` — same file, `sign-as test.near`

Both scripts pass `network-config localnet`.

### 1.2 Git history (`git log --follow`)

The file has been moved twice and therefore appears under four paths:

| Path | Presence | Commit |
|---|---|---|
| `smartcontract/test-wasm/test.near.json` | added 2025-01-12, content changed 2025-01-20 and 2025-10-16 | `d352581` → `5375d38` → `ed7b824` |
| `smartcontract/test.near.json` | added (copy) 2025-10-14 | `367f0b2` |
| `ContractProof/test.near.json` | renamed into `ContractProof/` 2025-11-20 | `c2e1c45` |
| `ContractProof/near_creds/test.near.json` | renamed into `near_creds/` 2025-11-27 (current path) | `b09fb8a` |

`git log --follow` on the current path reports 5 commits, first added 2025-01-12,
last modified 2025-11-27.

### 1.3 Key material ever committed

There are **two distinct key pairs** in history:

| Key | Public key | Private material in | Date range |
|---|---|---|---|
| A (old) | `ed25519:Ev9PBTUbbZA1qMv9amgrqmTEgx1tkdD8Ug5xfeR7dGdk` | blob `22db35a` (`secret_key` + `private_key`); earlier `secret_key` form in blob `1757f1a` | 2025-01-12 → 2025-10-16 |
| B (current) | `ed25519:3D2HaLhjHzAHUNVhmU9WdtQfBpkJnNge4PnPFA37GZAs` | blob `4be3077` (`private_key`) | 2025-10-16 → present |

Both private keys are recoverable from the repository history even after the
current file is deleted. Any cleanup note must say this explicitly.

### 1.4 Other credential-like hits

- `README.md` §7.6 / §7.8 explains copying `validator_key.json` into
  `test.near.json` and says the committed example contains "keys from my local
  node". This text should be updated as part of the follow-up.
- No seed phrases / mnemonics were found in the tree or in history.
- `broadcast_tx_commit__params_field.json` (a ~963 KB debug RPC dump, history
  only) contains a signed transaction payload and logs, but **no private key**.
  It is a large debug artifact rather than a credential, listed in §3 for size
  cleanup.

## 2. On-chain exposure check (read-only)

Queried with JSON-RPC `query` (`view_account`, `view_access_key`,
`view_access_key_list`) against `https://rpc.testnet.near.org` and
`https://rpc.mainnet.near.org`. No transactions were signed.

Account `test.near` exists on both networks:

| Network | Block height | Balance | Contract |
|---|---:|---:|---|
| testnet | 280,954,201 | 1,262.718264 NEAR | none (`code_hash` all-ones) |
| mainnet | 227,868,381 | 34.558124 NEAR | none (`code_hash` all-ones) |

Access-key checks for both committed public keys returned
`access key ... does not exist while viewing` on both networks:

| Network | Key A | Key B |
|---|---|---|
| testnet | not an access key (height 280,954,274) | not an access key (height 280,954,266) |
| mainnet | not an access key (height 227,868,454) | not an access key (height 227,868,447) |

`view_access_key_list test.near` returned one key on testnet
(`ed25519:23vYngy8iL7q94jby3gszBnZ9JptpMf5Hgf7KVVa2yQi`) and four on mainnet;
none match Key A or Key B.

Conclusion: **the committed keys have no funds and no access on public
testnet/mainnet `test.near`.** They are localnet keys. The public balances above
belong to other key holders and are shown only to document the check.

## 3. Committed build outputs

### 3.1 In the current tree

| Path | Size | sha256 (first 8) | First added | Last touched | Notes |
|---|---:|---|---|---|---|
| `Case1/wasm_case_1.wasm` | 702,879 B | `c0d2f557` | `89dbeb9` 2025-11-28 | `89dbeb9` | Generated by `WasmCase1/scripts/build_clean_wasm.sh`; loaded by `Case1/Program.cs` as a sample input |
| `ContractProof/stubs/stubs.o` | 3,378 B | `6065fe3e` | `6767ca4` 2024-12-04 | `b09fb8a` 2025-11-27 | LLVM object compiled from `stubs/stubs.cpp`; referenced by `ContractProof.csproj` as `<NativeLibrary>` |
| `WasmCase1/stubs/stubs.o` | 3,378 B | `6065fe3e` | `6767ca4` 2024-12-04 | `b09fb8a` 2025-11-27 | Same object, referenced by `WasmCase1.csproj` |

No `obj/`, `publish/`, `out/` or `dist/` directory is committed at this commit.
`bin/` exists only in history (see below).

Important build dependency: `ContractProof.csproj` and `WasmCase1.csproj` point
at `stubs/stubs.o` directly, and no checked-in script currently compiles
`stubs.cpp` into `stubs.o`. Removing the `.o` files requires adding a pre-build
step (for example an MSBuild target that runs `clang --target=wasm32 ...` on
`stubs.cpp`) in the same follow-up PR, otherwise the build breaks.

### 3.2 History only (already deleted from the tree)

These paths were removed before this audit. They still occupy git history.
Sizes are the blob size at the last commit that contained the path.

| Path | Size | Last commit | Date |
|---|---:|---|---|
| `Test1/bin/Debug/net10.0/LLVMSharp.Interop.dll` | 282,328 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/LLVMSharp.dll` | 90,840 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/Test1` | 76,640 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/Test1.deps.json` (1,543 B), `Test1.dll` (8,704 B), `Test1.pdb` (12,472 B), `Test1.runtimeconfig.json` (274 B) | 22,993 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/go_example.wasm` | 40,014 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/output.bc` | 1,764 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/output.ll` | 369 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/output_opt.o` | 282 B | `6a4388c` | 2025-10-11 |
| `Test1/bin/Debug/net10.0/output_opt.wasm` | 333 B | `6a4388c` | 2025-10-11 |
| `Test1/output.ll` | 188 B | `367f0b2` | 2025-10-14 |
| `smartcontract/stubs.o` | 3,378 B | `b77509c` | 2025-11-21 |
| `ContractProof/.vs/slnx.sqlite` | 0 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/defi.wasm` | 108,959 B | `f08985b` | 2025-01-20 |
| `smartcontract/test-wasm/defi.wat` | 1,485,781 B | `f08985b` | 2025-01-20 |
| `smartcontract/test-wasm/new_sharp.wasm` | 717,272 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/smartcontract.wasm` | 772,714 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/status_message_rust.wasm` | 83,369 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/status_message_rust.wat` | 739,309 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/test.wasm` | 714,294 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/test.wat` | 7,294,172 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/test1.wasm` | 748,192 B | `9d13ec8` | 2024-12-05 |
| `smartcontract/test-wasm/unbundled-module0.wasm` | 772,151 B | `b77509c` | 2025-11-21 |
| `ContractProof/broadcast_tx_commit__params_field.json` | 963,198 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/broadcast_tx_commit__params_field.json` | 956,722 B | `b77509c` | 2025-11-21 |
| `smartcontract/test-wasm/testwasm.ipynb` | 14,892 B | `b77509c` | 2025-11-21 |

Total history-only artifact size above: about 15.2 MiB uncompressed. The whole
`.git` directory is currently 5.5 MiB, so most large blobs are already packed.
The largest single objects ever written were `smartcontract/test-wasm/test.wat`
versions of ~7.3–8.0 MB.

## 4. `.gitignore` state

Current files:

- `Case1/.gitignore`, `ContractProof/.gitignore`, `WasmCase1/.gitignore`
  each contain only:
  ```
  /bin
  /obj
  ```
- No root `.gitignore`. A root `.gitignore` existed early in history and was
  deleted; its last tracked version before deletion ignored
  `/smartcontract/bin`, `/smartcontract/obj`, `/test-wasm/target/`,
  `near-sdk-c-sharp.sln`, `/Test1/obj`.

Nothing currently ignores `*.wasm`, `*.o`, `*.bc`, `*.ll`, `*.wat`, `.vs/`,
`near_creds/`, `*.near.json`, publish output or `.DS_Store`.

## 5. Cleanup plan (follow-up task, docs only here)

### 5.1 Remove from the tree

1. `ContractProof/near_creds/test.near.json`
   - `git rm` the file (or `git rm --cached` if a local copy is kept untracked).
   - Replace it with `ContractProof/near_creds/test.near.example.json`
     containing `account_id`, an empty `private_key`, and a comment in the README
     explaining how to generate the real file locally.
2. `ContractProof/stubs/stubs.o` and `WasmCase1/stubs/stubs.o`
   - Add a build step that compiles `stubs/stubs.cpp` to `stubs/stubs.o`, then
     `git rm --cached` both objects.
   - Until the build step exists, removing them breaks both `.csproj` files.
3. `Case1/wasm_case_1.wasm`
   - It is a checked-in sample consumed by `Case1/Program.cs`. Either
     (a) keep it as an intentional fixture with a documented exception in
     `.gitignore` and a regeneration script, or
     (b) move it to a release artifact and add a `Case1` build step that
     produces it. Pick one in the follow-up; do not silently delete the sample.
4. Update `README.md` §7.6 / §7.8 to say "generate a local key", not "copy the
   example keys from the repo", and remove the "keys from my local node" note.

No history-only files need tree removal; they are already gone.

### 5.2 Root `.gitignore` additions

Proposed root `.gitignore` (project-level files can stay):

```gitignore
# .NET build output
bin/
obj/
**/publish/

# Native / generated artifacts
*.o
*.bc
*.ll
*.wat
*.wasm

# Keep intentional sample fixtures explicit (revisit in the Case1 follow-up)
!Case1/wasm_case_1.wasm

# IDE / OS
.vs/
.DS_Store

# Local credentials and generated key files
near_creds/
*.near.json
!**/*.near.example.json
```

Caveat: a blanket `*.wasm` ignore is correct only after deciding that no
`.wasm` file is an intentional sample. `Case1/wasm_case_1.wasm` is the only
candidate today; the exception above keeps it tracked until the follow-up
decides otherwise.

### 5.3 Key rotation advice

Both keys are localnet-only and control no public funds, but they are public
secrets now and must be treated as burned:

1. Generate a fresh localnet key locally, never in the repo, for example with
   `near generate-key test.near --network-id localnet` or by copying
   `~/.near/validator_key.json` into a file under `~/.near/`.
2. Point the scripts at an untracked path (environment variable or
   `~/.near/test.near.json`) instead of `./near_creds/test.near.json`.
3. If either old key was ever imported into a wallet or reused for a public
   testnet account, add the new key and delete the old one with
   `near account add-key` / `near account delete-key` from another full-access
   key. On public `test.near` there is nothing to delete: neither key is present
   in the access-key list.
4. Do not reuse the old keys for any new account. Treat Key A and Key B as
   compromised in documentation and release notes.
5. Keep `private_key` out of any example file and out of CI logs.

### 5.4 History rewrite — board decision, **do not rewrite in this task**

- Not required to make the build or the repo safe, given the keys have no public
  access and are being rotated.
- If the board wants the secret bytes to be unrecoverable from git, a rewrite
  with `git-filter-repo` is needed. It must remove all versions of:
  - `smartcontract/test-wasm/test.near.json`
  - `smartcontract/test.near.json`
  - `ContractProof/test.near.json`
  - `ContractProof/near_creds/test.near.json`
  - plus the historical blobs `1757f1a`, `22db35a`, `4be3077` anywhere they appear.
- A rewrite changes every commit SHA after the first affected commit, requires a
  coordinated force-push of `main` and `develop`, and invalidates open PRs,
  clones and forks. **Nobody should do it without an explicit board decision.**
- Optional size cleanup (drop historical `.wat` / `.wasm` / `bin/` blobs) can use
  the same rewrite, but it is not urgent at 5.5 MiB of `.git`.

## 6. Verification commands

```bash
# credential-like paths, ever
git log --all --pretty=format: --name-only --diff-filter=A \
  | sort -u | grep -iE 'cred|near_creds|test\.near|secret|seed|mnemonic|\.pem$|\.key$'

# history of the key file across renames
git log --follow --stat -- ContractProof/near_creds/test.near.json

# current build outputs
git ls-files | grep -iE '\.(wasm|o|dll|pdb|exe)$|(^|/)(bin|obj|publish)/'

# build outputs that exist only in history
git log --all --pretty=format: --name-only --diff-filter=A \
  | sort -u | grep -iE '(^|/)(bin|obj|publish)/|\.(wasm|o|bc|ll)$'

# public exposure (read-only, no signing)
curl -s -X POST https://rpc.testnet.near.org -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"query","params":{"request_type":"view_access_key","finality":"final","account_id":"test.near","public_key":"ed25519:3D2HaLhjHzAHUNVhmU9WdtQfBpkJnNge4PnPFA37GZAs"}}'
```

## 7. Follow-up checklist

- [ ] Follow-up task: remove `near_creds/test.near.json`, add example file, update README.
- [ ] Follow-up task: compile `stubs.cpp` in the build, then remove both `stubs.o` files.
- [ ] Follow-up task: decide the fate of `Case1/wasm_case_1.wasm` (fixture vs generated).
- [ ] Follow-up task: add root `.gitignore` as in §5.2.
- [ ] Board decision: rewrite history or leave it (recommended: leave it, rotate keys).
- [ ] Rotate localnet keys locally and update scripts/README.

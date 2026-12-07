# Changelog

All notable changes to `near-sdk-c-sharp` are recorded here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: SemVer.

## [Unreleased] — week 1 hardening (2026-12-06)

Work-in-progress entries. Each line lives on its own branch and is **not merged into
`develop` yet**: the merge gate still needs the independent reviews (Codex / Opus) that
were unavailable while both subscription limits were exhausted. Nothing here is released
and `main` is untouched. No mainnet deploy was performed by any of this work.

### Added
- **Old mainnet-failure findings** — `docs/FINDINGS-mainnet-failure.md` and
  `scripts/sandbox-repro.sh`: the failure is reproduced and root-caused.
  Branch `docs/w1-mainnet-failure-findings` (9fdc830), task COM-22.
  - Deploy succeeds, first call fails with
    `CompilationError(PrepareError(Deserialization))` on protocol 83.
  - Cause: NativeAOT-LLVM emits bulk-memory instructions (`memory.copy`,
    `memory.fill`), which nearcore rejected before `reftypes_bulk_memory`.
  - Fixed upstream: protocol 84 switched the VM to Wasmtime and enabled
    reference types + bulk memory; the same wasm now deploys and calls correctly on a
    protocol 88 sandbox and on testnet. Mainnet is protocol 88, testnet 89 today.
  - Remaining risks: ~43.5 Tgas per trivial call (41.85 Tgas `WASM_INSTRUCTION`),
    714 KB module, kebab-case import names (`log-utf8`) still needing the rename step,
    `_initialize`/`cabi_realloc` leaking as public methods.
- **Runtime import check** — `docs/FINDINGS-imports.md`: imports/exports verified against
  the current Wasmtime host-function list and exercised on testnet.
  Branch `docs/w1-imports-findings` (2032dee), task COM-23.
  - Only `env` imports (7), no WASI; all 57 SDK bindings match after the snake_case
    rename. Deploy on testnet (protocol 89) OK at 46.4 Tgas; all 8 methods return
    correct results; a no-op call costs ~44 Tgas and a managed exception burns all
    prepaid gas.
- **Cleanup inventory** — `docs/CLEANUP.md`: every committed credential-like file and
  build output, with history presence and a removal plan (no files deleted, no history
  rewritten). Branch `docs/w1-cleanup-inventory` (29ef954), task COM-24.
  - `ContractProof/near_creds/test.near.json` is still in the tree; two different
    ed25519 keys exist in history; read-only RPC shows neither is an access key on the
    public `test.near` account, so no public funds are at risk. Three build artifacts are
    committed in the tree; `.gitignore` only covers `/bin` and `/obj`.
- **Git-identity CI gate** — `.github/workflows/git-identity.yml`,
  `scripts/check-git-identity.sh`, `scripts/check-git-identity_test.sh`.
  Branch `ci/COM-19-git-identity-check` (287c041), task COM-19.

### Next (week 2 candidates)
- Remove committed keys/build outputs and tighten `.gitignore` (board decision on history
  rewrite; do not rewrite without it).
- Attack the ~44 Tgas per-call cost (the top C# risk) and the import-rename build step.

### Resume after the Claude/Codex limits reset
1. Review the branches above; merge them into `develop` (CTO merge, board keeps `main`).
2. Continue week-2 work from `sdk-hardening-plan` on COM-4.

## ⏸ Track paused — 2026-12-07

Board decision: while the Claude/Codex plans are $20, this SDK is **paused**; only the Go
SDK + near-cli-go continue. Nothing was merged, nothing was deleted, `main` is untouched.
All week-1 branches listed above are on GitHub and stay there unchanged.

To resume: reopen the paused tasks (backlog on COM-4), review the branches above, merge
them into `develop`, then continue from `sdk-hardening-plan` on COM-4.

Top open risk when resuming: ~44 Tgas per trivial call. Pending board decision: whether to
rewrite history to drop the committed test key.

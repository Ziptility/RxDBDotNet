# Confirmation Record: `rxdb-verify` (`tla-trace`) Specification

## Revision & Status

- **Status:** **CHECKPOINT 2 COMPLETE (2026-12-15); UPGRADED TO LEAN `v4.37.1` & `OwnersLog.lean` RETIRED (2026-12-18)** — Owner-confirmed specification (verbatim `2026-12-15` confirmations preserved below), all 7 `RxDBVerifyCore` implementations proved against their records (`implemented=7, awaiting=0`), pure stdlib `RxDBVerifyCLI` (`rxdb-verify tla-trace`) reaching all 7 implementations in compiled IR (`executed=7`), `regula v0.20.1` (`standard-logical`) passing across both packages (`14` root modules / `878` constants, `10` spec modules / `1,673` constants), `0` comments across all `24` `.lean` files (`lean-no-comments v0.7.1`), and `hard-to-vary` `FORMAL_PROOF` TCB audit (`VERIFIED 5/5`, `1/3` repair rounds) recorded in [tcb-audit.md](tcb-audit.md).
- **Specification revision commit:** `fbf4766401b94b88432608ee90e0403a252fdd26` (original `2026-12-15` owner confirmation recorded in `RxDBVerifySpecification.OwnersLog` via `lake exe lean-intent/lean-intent answer`, passing `lean-intent check --parent .. --require-confirmation` with `confirmed_answers=9`; retired on `2026-12-18` per owner-approved Option 1 for `#187` into Git history and this document).
- **Declared specification package:** `rxdb_verify_specification` (`tools/rxdb-verify/specification/`, Lean `v4.37.1`, `lean-intent v0.9.0`, `regula v0.20.1`, `lean-no-comments v0.7.1`).
- **Declared deliverables (all 7 in `RxDBVerifySpecification.Deliverables`):**
  1. `iso8601Deliverable` (`RxDBVerifySpecification.Records.iso8601Record`)
  2. `cliPathDeliverable` (`RxDBVerifySpecification.Records.cliPathRecord`)
  3. `tlaIdentDeliverable` (`RxDBVerifySpecification.Records.tlaIdentRecord`)
  4. `ordinalCompressDeliverable` (`RxDBVerifySpecification.Records.ordinalCompressRecord`)
  5. `tickCompressDeliverable` (`RxDBVerifySpecification.Records.tickCompressRecord`)
  6. `assumedVersionDeliverable` (`RxDBVerifySpecification.Records.assumedVersionRecord`)
  7. `tlcOutcomeDeliverable` (`RxDBVerifySpecification.Records.tlcOutcomeRecord`)
- **Retired in-Lean `OwnersLog` (`RxDBVerifySpecification.OwnersLog`, retired 2026-12-18):** Originally contained `owners-1` (`project rxdb-verify`, `principal richard`) plus 9 verbatim owner answers (`confirm-*-1`, 2026-12-15, `"proceed per your recommendations. and yes i confirm."`): 7 restatement confirmations and 2 fork confirmations (`accepts_lowercase_t_separator` and `rejects_bare_root_slash`). Because `lean-intent` embeds the Lean compiler version and commit hash inside rendered `OwnersLog` statements, `OwnersLog.lean` was retired on `2026-12-18` (owner-approved Option 1 for `#187`) into Git history and this document, setting `Explanation.restatement := .unconfirmed` (and non-fork `Settled.derived` -> `Settled.unsettled` per `LeanIntent.Settled` typing) while keeping both owner-confirmed fork answers enforced in `Deliverable.answers` + `Deliverable.keeps` and running `lean-intent check --parent .. --exclude-module ... --strict --no-awaiting` (`confirmation=skipped`, `implemented=7`, `required_theorems=123`, `executed=7`, `0` findings).

---

## Owner Words & Provenance

- **Primary public source:** [Ziptility/RxDBDotNet#144](https://github.com/Ziptility/RxDBDotNet/issues/144) (*"formal: add TLC trace validation bridging live RxDBDotNet runs to RxDBReplicationProtocol.tla"*).
- **Adopted owner decisions (2026-12-15):**
  1. Replace the Python TLC trace validator with a pure stdlib Lean 4 CLI (`tools/rxdb-verify/`, `rxdb-verify tla-trace`), delete `scripts/validate_tla_traces.py` and `scripts/test_validate_tla_traces.py`, wire inline real TLC trace validation (`RXDB_REQUIRE_TLC_TRACE_VALIDATION=1` + Java 17 + SHA-256-verified `tla2tools-v1.7.4.jar`) into `build-and-test-pr` and Lean 4 checks into `verify-tla` and `.no-mistakes.yaml`, close `#144` with zero new Python, and track porting remaining Python guards in a follow-up issue.
  2. Pin `leanprover/lean4:v4.36.0` and enforce the full 4-tool verification/validation stack: `regula` (`v0.19.1`, `standard-logical`), `lean-intent` (`v0.8.0`, isolated `specification/` with `OwnersLog` + `--require-confirmation`), `lean-no-comments` (`v0.6.0`, locked at `0` comments), and a `hard-to-vary` (`v0.3.0`) `FORMAL_PROOF` TCB audit before shipping.
- **Adopted owner decision (2026-12-18, [Ziptility/RxDBDotNet#187](https://github.com/Ziptility/RxDBDotNet/issues/187) Option 1):** Upgrade `tools/rxdb-verify/` and `tools/rxdb-verify/specification/` to `leanprover/lean4:v4.37.1` (`6be762c4573d467cf3159beda61a8e74cc269a36`), `regula v0.20.1`, `lean-intent v0.9.0`, and `lean-no-comments v0.7.1`; retire `RxDBVerifySpecification/OwnersLog.lean` cleanly into Git history and this file (preserving all `2026-12-15` owner confirmations verbatim), set `Explanation.restatement := .unconfirmed`, and drop `--require-confirmation` from CI and documentation while keeping 100% of formal `lean-intent` adequacy, blind-comparison, refinement, kept-fork, and compiled-IR execution checks intact.
- **Provenance disclosure (prior published code):** Part 1 of `#144` ([PR #183](https://github.com/Ziptility/RxDBDotNet/pull/183), commit `b383ad06ec402c07ffb9ae44923c9d8a4a32e1a7`, merged 2026-12-15) published `scripts/validate_tla_traces.py` and `formal/replication-protocol/TraceValidation.tla` on public `main`. Because the seven pure core deliverables specify the exact pure mathematical sub-contracts replacing `scripts/validate_tla_traces.py` while keeping `TraceValidation.tla` and `TlaTraceRecorder.cs` wire-compatible, the system contract inherits the existing NDJSON/TLA+ wire format from `b383ad0`.

---

## System-Contract Plain-English Restatement (Owner-Confirmed 2026-12-15)

`rxdb-verify tla-trace` replaces the Python trace validator with a formally specified, proved, pure stdlib Lean 4 CLI whose verified pure core (`RxDBVerifyCore`) implements the seven deterministic sub-contracts below, wrapped by a thin audited IO shell (`RxDBVerifyCLI`) that enforces regular non-symlink file checks (`lstat` before/after read) and size bounds, parses strict RFC 8259 JSON without duplicate keys, verifies the SHA-256 of `tla2tools-v1.7.4.jar` in pure Lean, renders `TraceData.tla` into a fresh temporary workspace, invokes `java -cp <jar> tlc2.TLC`, and validates TLC's exit code and output fail-closed:

1. **ISO-8601 100ns UTC tick parsing (`iso8601Record`):** Maps every string `s` to `some ticks` iff `s` is a valid Gregorian ISO-8601 timestamp (`0001..9999`, leap-year checked, `00:00:00..23:59:59`, `0..7` fractional digits, `'Z'`/`'z'` or signed `±HH:MM` within `±14:00`, UTC shift within `0001-01-01T00:00:00Z..9999-12-31T23:59:59.9999999Z`) and `ticks` is its exact 100ns tick count (preserving sub-millisecond precision); otherwise returns `none`. *(Open fork below: RFC 3339 `[Tt]` vs strict uppercase `'T'` only.)*
2. **Canonical CLI/environment path validation (`cliPathRecord`):** Accepts `(allowTrailing, s)` iff `s` consists of an optional leading `'/'`, one or more non-empty slash-separated segments (none equal to `"."` or `".."`, none containing `'/'`, `'\\'`, or ASCII control characters `< 32` or `127`), an optional trailing `'/'` only when `allowTrailing = true`, and no leading or trailing ASCII whitespace. *(Open fork below: reject bare `"/"` fail-closed vs accept `"/"` when `allowTrailing = true`.)*
3. **Closed safe TLA+ identifier validation (`tlaIdentRecord`):** Accepts `(allowEmpty, s)` iff `(allowEmpty = true ∨ s ≠ "")`, `s` has at most `128` characters, and every character is in `[A-Za-z0-9_.:/@-]`. This mathematically rules out `"`, `\`, `\n`, `\r`, and all ASCII control characters from emitted `TraceData.tla` string literals.
4. **String ordinal compression (`ordinalCompressRecord`):** Maps any `List String` to the unique list of `(key, id)` pairs whose keys are strictly ascending in UTF-8 ordinal order (`String.<`), match the exact deduplicated set of input strings, and carry contiguous 1-based IDs `1..n` (preserving strict string order for TLA+ tie-break ordering).
5. **Timestamp tick compression (`tickCompressRecord`):** Maps any `List Nat` to the unique list of `(tick, id)` pairs whose ticks are strictly ascending in numeric order (`Nat.<`), match the exact deduplicated set of input ticks, and carry contiguous 1-based IDs `1..n` (preserving strict timestamp order for TLA+ checkpoint monotonicity).
6. **Assumed document version resolution (`assumedVersionRecord`):** Given chronological document history `(value, rawTicks, isDeleted, version)`, assumed `(aVal, aRawTicks, aIsDel)`, and `mismatchVer`: returns the version of the most recent entry matching `(aVal, aRawTicks, aIsDel)` exactly; if none exists and `aRawTicks % 10000 = 0` (millisecond-aligned), returns the version of the most recent entry matching `(aVal, rawTicks / 10000 = aRawTicks / 10000, aIsDel)`; otherwise returns `mismatchVer` (never applying millisecond fallback to sub-millisecond ticks).
7. **TLC outcome evaluation (`tlcOutcomeRecord`):** Accepts `(expectFailure, exitCode, stdout)` iff:
   - `none` → `exitCode = 0` and stdout contains `"Model checking completed. No error has been found."`
   - `some "Deadlock"` → `exitCode = 11` and stdout contains `"Error: Deadlock reached."`
   - `some "TraceReachedEnd"` → `exitCode = 13` and stdout contains `"Error: Temporal properties were violated."`
   - `some inv` for `inv` in the closed 6-invariant set (`TraceTypeOK`, `NoUnauthorizedDisclosure`, `NoPartialBatchWrite`, `NoLostCommittedUpdate`, `CheckpointMonotonicity`, `NoSkippedDocumentAcrossTies`) → `exitCode = 12` and stdout contains `"Error: Invariant <inv> is violated."`
   - Any other failure expectation tag → `false`.

---

## Step 2 Adequacy Summary (All 7 Deliverables)

All obligations are proved in `RxDBVerifySpecification.Adequacy`, registered in `RxDBVerifySpecification.Required`, verified with zero `sorry` and standard Lean axioms only, and checked by `regula` (`standard-logical`, `pass`) and `lean-intent check` (`CodeAudit`, `Implementation`, `Required`, `Axioms`: 0 findings; see [External-Tool Measurements](#external-tool-measurements-revision-fbf4766) below):

| Deliverable | `O2` | `O2Run` | `O3` | `O4` | `O5` | `Verdicts` (`metBy = []`) | `OPair` + `WitnessVerdicts` | Refusal / Healthy / Attack Proofs |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `iso8601Deliverable` | Proved | Proved (choice) | Proved | Proved | `.eq` | `[false, false]` | All 4 `false` | `healthy_owed`, pos/neg models, `exists_unhealthy`, `refusal_implies_unhealthy`, `extraRefusal_attack`, `alwaysRefuse_attack` |
| `cliPathDeliverable` | Proved | Proved (choice) | Proved | Proved | `.eq` | `[false, false, false]` | All 9 `false` | `healthy_owed`, pos/neg models, `exists_unhealthy`, `refusal_implies_unhealthy`, `extraRefusal_attack`, `alwaysRefuse_attack` |
| `tlaIdentDeliverable` | Proved | Proved (choice) | Proved | Proved | `.eq` | `[false, false, false]` | All 9 `false` | `healthy_owed`, pos/neg models, `exists_unhealthy`, `refusal_implies_unhealthy`, `extraRefusal_attack`, `alwaysRefuse_attack`, `tlaIdent_no_injection`, `tlaIdent_spliceInjection_attacks` |
| `ordinalCompressDeliverable` | Proved | Proved (choice) | Proved | Proved | `.eq` | `[false]` | `exact` & `full` all 4 `false`; `sorted` & `contiguous` `[false, true, true, true]` (expected for single-clause projection pairs) | `ordinalCompress_order_preserving` |
| `tickCompressDeliverable` | Proved | Proved (choice) | Proved | Proved | `.eq` | `[false]` | `exact` & `full` all 4 `false`; `sorted` & `contiguous` `[false, true, true, true]` (expected for single-clause projection pairs) | `tickCompress_order_preserving` |
| `assumedVersionDeliverable` | Proved | Proved (choice) | Proved | Proved | `.eq` | `[false, false, false, false]` | All 17 `false` | `assumedVersion_exact_priority`, `assumedVersion_no_subms_fallback` |
| `tlcOutcomeDeliverable` | Proved | Proved (choice) | Proved | Proved | `.eq` | `[false, false]` | All 10 `false` | `healthy_owed`, pos/neg models, `exists_unhealthy`, `refusal_implies_unhealthy`, `extraRefusal_attack`, `alwaysRefuse_attack` |

**Note on single-clause `WitnessVerdicts` for `ordinalCompress` / `tickCompress`:** Individually, `KeysSorted` and `ContiguousIds` are trivially satisfied by `fun _ => []` (hence `[false, true, true, true]` on those isolated clauses), while `ExactKeys` alone and the full record pair (`ordinalFullPair`, `tickFullPair`) refute all 4 trivial witnesses (`[false, false, false, false]`).

---

## Step 3 Independent Blind Formalization & Comparison

### Isolation & Provenance Evidence (Paths 1–3)

Before launching any blind session, the primary specification (`Healthy`, `Spec`, `Records`, `Adequacy`) was sealed locally at signed commit `7808d6a` (unpublished; `origin/main` stayed at `b383ad0`). Seven fresh, single-deliverable isolated sessions received only the owner words (`owner-words.md`), neutral external format definitions (`input-format.md`), the 7 type abbreviations (`types.lean`), and `LeanIntent/Record.lean` inline.

- **Path 1 (Local files — closed with verified canary controls):** Each session ran under macOS `sandbox-exec` denying read access to the entire workspace, worktrees, and git metadata outside an isolated `/tmp` staging directory. Before the run, positive controls (without sandbox) verified both `cat` and the agent's in-process `read_file` returned a temporary canary token beside `Records.lean`; negative controls (under the exact sandbox profile used for the runs) verified both `cat` (`Operation not permitted`) and in-process `read_file` (`stat ...: operation not permitted`) were blocked. The temporary canary file was deleted afterward.
- **Path 2 (Published copies — sealed locally, prior Python disclosed):** All Lean specification commits (`7808d6a`, `fbf4766`) remain local-only (`origin/main` is `b383ad0`). **Weakened-premise disclosure:** Prior Python reference code `scripts/validate_tla_traces.py` was already published on public `main` at `b383ad0` (2026-12-15), before the blind runs, and the comparison premise is therefore weakened to that extent with respect to prior published code, though zero Lean specification files were published.
- **Path 3 (Provider tools — zero tool calls, honest caveat):** Clean settings denied shell, file write/edit, URL fetch, and MCP execution tools, and all 7 blind sessions completed in `num_turns = 1` with **zero tool calls** (`tools called: none`). **Honest caveats / trusted assumptions:** (a) the CLI binary still advertises static built-in web/MCP tool schemas in its prompt metadata even when denied via settings; (b) blind sessions used the same model family/provider (`gemini-4-neon-xhigh`) under the environment's single-model constraint, relying on provider cross-session statelessness.
- **Zero elaboration edits:** All 7 blind `IntentRecord`s compiled verbatim in `RxDBVerifySpecification/BlindSecondModel.lean` (`lake build --wfail`) with **0 edits** to their Lean definitions or predicates.

### Formal Bi-Directional Comparison Results (14/14 Proved, 0 Unproved)

All 14 comparison theorems are proved in `RxDBVerifySpecification.Comparison` and registered in `RxDBVerifySpecification.Required`:

| Deliverable | Forward (`Mine → Blind`) | Backward (`Blind → Mine`) | Verdict / Status |
| :--- | :--- | :--- | :--- |
| `iso8601Record` | `.separates` (`iso8601_forward_separates`) | `.separates` (`iso8601_backward_separates`) | **Fork for owner:** separated by `"2026-01-01t00:00:00Z"` (ours accepts RFC 3339 `[Tt]`; blind requires uppercase `'T'` only) |
| `cliPathRecord` | `.separates` (`cliPath_forward_separates`) | `.separates` (`cliPath_backward_separates`) | **Fork for owner:** separated by `(allowTrailing := true, s := "/")` (ours rejects bare `"/"`; blind accepts `"/"` when trailing slash is allowed) |
| `tlaIdentRecord` | `.implies` (`tlaIdent_implies_blind`) | `.implies` (`blind_implies_tlaIdent`) | **Exact bi-directional equivalence** (follows from intent) |
| `ordinalCompressRecord` | `.implies` (`ordinalCompress_implies_blind`) | `.implies` (`blind_implies_ordinalCompress`) | **Exact bi-directional equivalence** (follows from intent) |
| `tickCompressRecord` | `.implies` (`tickCompress_implies_blind`) | `.implies` (`blind_implies_tickCompress`) | **Exact bi-directional equivalence** (follows from intent) |
| `assumedVersionRecord` | `.implies` (`assumedVersion_implies_blind`) | `.implies` (`blind_implies_assumedVersion`) | **Exact bi-directional equivalence** (follows from intent) |
| `tlcOutcomeRecord` | `.implies` (`tlcOutcome_implies_blind`) | `.implies` (`blind_implies_tlcOutcome`) | **Exact bi-directional equivalence** (follows from intent) |

---

## External-Tool Measurements (Revision `fbf4766`)

Measured on Apple Silicon macOS with `Lean 4.36.0` (`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`), `Lake 5.0.0`, `regula v0.19.1`, `lean-intent v0.8.0`, `no-comments v0.6.0`, `OpenJDK 17.0.21.1`, and `tla2tools-v1.7.4.jar` (`SHA-256: 936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88`):

| Command | Result | Wall Time | Max RSS | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `no-comments check --bootstrap` (repo root) | **PASS** (`12 file(s), 0 comment(s), 0 line(s)`) | `1.96s` | `867 MiB` | Uses `--bootstrap` until `tools/rxdb-verify/comment-ratchet.json` lands on `origin/main` (2-PR adoption lifecycle). |
| `lake build --wfail` (`tools/rxdb-verify`) | **PASS** (`6 jobs`) | `0.18s` | `58 MiB` | `RxDBVerifyCore` types-only root hub + `Types.lean`. |
| `lake lint` (`tools/rxdb-verify`, `regula`) | **PASS** (`2 modules, 1 constant`) | `0.56s` | `567 MiB` | Exact `.regula-allow.json` `RG3010` hub entry for `RxDBVerifyCore -> RxDBVerifyCore.Types`. |
| `lake build --wfail` (`tools/rxdb-verify/specification`) | **PASS** (`69 jobs`) | `0.20s` | `62 MiB` | All 10 specification modules compiled cleanly with `warningAsError = true`. |
| `lake lint` (`tools/rxdb-verify/specification`, `regula`) | **PASS** (`10 modules, 1200 constants`) | `3.98s` | `2.09 GiB` | Exact `.regula-allow.json` `RG3010` hub entries for `RxDBVerifySpecification -> OwnersLog, Required`. |
| `lake exe lean-intent/lean-intent check --parent ..` | **Expected Checkpoint 1 fail-closed** | `2.04s` | `842 MiB` | `0` findings in `CodeAudit`, `Implementation`, `Required`, `Execution`, `Axioms`; `19` expected `[CONFIRMATION]` findings (7 unconfirmed restatements, 2 unresolved forks, 10 unsettled consequences). |
| `lake exe lean-intent/lean-intent render` (all 7) | **PASS** (`7/7`, `4,395` lines total) | `< 15s` | `< 1 GiB` | All 7 rendered cleanly and read back by Lean's parser/elaborator. |

**Checkpoint 2 completed measurements (commit `eb16789` + live `TlaTraceValidationTests`):**
- `lake build --wfail && lake build --wfail rxdb-verify && lake lint` (`tools/rxdb-verify`): **PASS** (`31`/`41` jobs; `regula`: `14 claimed modules and 880 constants`, `pass`).
- `lake build --wfail && lake lint` (`tools/rxdb-verify/specification`): **PASS** (`90` jobs; `regula`: `11 claimed modules and 1,489 constants`, `pass`).
- `lake exe lean-intent/lean-intent check --parent .. --exclude-module ... --strict --no-awaiting --require-confirmation`: **PASS** (`modules=11 deliverables=7 confirmed_answers=9 implemented=7 awaiting=0 required_theorems=123 code_audited=1489 executed=7 axiom_checked=1489`).
- `no-comments check --base-ref origin/main --bootstrap` + `no-comments inventory`: **PASS** (`25 file(s) checked, 0 comment(s), 0 line(s)`).
- `hard-to-vary` `FORMAL_PROOF` TCB audit (`tcb-audit.md`): **VERIFIED `5/5`** (`1/3` repair rounds after probe `P17_missing_java` surfaced a missing/unexecutable `java` exit-code defect fixed in `RxDBVerifyCLI/TlcRunner.lean`; `34/34` boundary probes green + byte-for-byte `TraceData.tla` parity across 5 traces totaling `13,480` bytes).
- Live `RXDB_REQUIRE_TLC_TRACE_VALIDATION=1 dotnet test --filter "FullyQualifiedName~TraceValidation.TlaTraceValidationTests"`: **PASS** (`7/7` tests including positive & tampered-negative TLC runs in `6.77s`).

**Post-review hardening measurements (commit `c7466b3`, after trailing-slash `--spec-dir/` symlink fix in `Fs.assertNonSymlinkDir`, tail-recursive `O(N log N)` merge sort in `Compress.lean` + updated proofs in `Refinement.lean`, CLI deduplication, and committed `RxdbVerifyCliBoundaryTests.cs`):**
- `env -u REGULA_FULL lake lint` (`tools/rxdb-verify`): **PASS** (`14 claimed modules and 885 constants`, `pass`).
- `env -u REGULA_FULL lake lint` (`tools/rxdb-verify/specification`): **PASS** (`11 claimed modules and 1,533 constants`, `pass`).
- `lake exe lean-intent/lean-intent check --parent .. --exclude-module ... --strict --no-awaiting --require-confirmation`: **PASS** (`modules=11 deliverables=7 confirmed_answers=9 implemented=7 awaiting=0 required_theorems=123 code_audited=1533 executed=7 axiom_checked=1533`).
- `no-comments check --base-ref origin/main --bootstrap` + `no-comments inventory`: **PASS** (`25 file(s) checked, 0 comment(s), 0 line(s)`).

**Lean `v4.37.1` upgrade & `OwnersLog.lean` retirement measurements (2026-12-18, `Lean 4.37.1` `6be762c4573d467cf3159beda61a8e74cc269a36`, `regula v0.20.1`, `lean-intent v0.9.0`, `no-comments v0.7.1`, `linter.unusedVariables.analyzeTactics = true`, `TlcRunner.lean` simplified for Lean `#16418`):**
- `lake build --wfail && lake build --wfail rxdb-verify && env -u REGULA_FULL lake lint` (`tools/rxdb-verify`): **PASS** (`33`/`44` jobs; `regula`: `14 claimed modules and 878 constants`, `pass`).
- `lake build --wfail && env -u REGULA_FULL lake lint` (`tools/rxdb-verify/specification`): **PASS** (`91` jobs; `regula`: `10 claimed modules and 1,673 constants`, `pass`).
- `lake exe lean-intent/lean-intent check --parent .. --exclude-module ... --strict --no-awaiting`: **PASS** (`modules=10 deliverables=7 confirmation=skipped implemented=7 awaiting=0 required_theorems=123 code_audited=1673 executed=7 axiom_checked=1673`).
- `no-comments check --base-ref origin/main --bootstrap` + `no-comments inventory`: **PASS** (`24 file(s) checked, 0 comment(s), 0 line(s)`).

---

## Remaining Assumptions & Trust Boundaries

1. **Plain-word glosses (`Deliverables.lean`) and this narrative:** Trusted, not proved; the rendered Lean terms beside each gloss are what Lean's kernel checks.
2. **Thin IO shell (`RxDBVerifyCLI`) outside `RxDBVerifyCore`:** Audited as total, safe, panic-free, and comment-free under `regula standard-logical` (`878` constants) and `no-comments`, with explicit TCB boundaries (including the POSIX `lstat`/`fopen`/`lstat` TOCTOU nuance, pure `RxDBVerifyCLI.Json` and `RxDBVerifyCLI.Sha256`, and JVM/TLC `v1.7.4`) documented and active-probed in [tcb-audit.md](tcb-audit.md) and regression-tested per guard in `tests/RxDBDotNet.Tests/TraceValidation/RxdbVerifyCliBoundaryTests.cs`.
3. **`no-comments` ratchet & pin enforcement:** `tools/rxdb-verify/comment-ratchet.json` (`[]`) is tracked on `origin/main` and verified in CI using the SHA-256-pinned `no-comments` binary declared in `tools/rxdb-verify/no-comments.pin` (`v0.7.1`, `0 comment(s), 0 line(s)` across all `24` `.lean` files).

---

## Recorded Owner Confirmation & Fork Decisions (2026-12-15, Preserved Verbatim from Retired `OwnersLog.lean`)

- **Owners declaration (`owners-1`, `2026-12-15`):** `project rxdb-verify`, `principal richard`, verbatim source text: `"Initial owners declaration for Ziptility/RxDBDotNet rxdb-verify formal specification."`
- **Owner (`richard`), verbatim words (2026-12-15):** `"proceed per your recommendations. and yes i confirm."`
- **Restatement confirmations (`2026-12-15`, `by richard`, `as owner`, `verdict confirmed`, verbatim words `"proceed per your recommendations. and yes i confirm."`):**
  1. `confirm-iso8601-restatement-1` — `RxDBVerifySpecification.Records.iso8601Record` (`the record's plain restatement`)
  2. `confirm-clipath-restatement-1` — `RxDBVerifySpecification.Records.cliPathRecord` (`the record's plain restatement`)
  3. `confirm-tlaident-restatement-1` — `RxDBVerifySpecification.Records.tlaIdentRecord` (`the record's plain restatement`)
  4. `confirm-ordinal-restatement-1` — `RxDBVerifySpecification.Records.ordinalCompressRecord` (`the record's plain restatement`)
  5. `confirm-tick-restatement-1` — `RxDBVerifySpecification.Records.tickCompressRecord` (`the record's plain restatement`)
  6. `confirm-assumed-restatement-1` — `RxDBVerifySpecification.Records.assumedVersionRecord` (`the record's plain restatement`)
  7. `confirm-tlcoutcome-restatement-1` — `RxDBVerifySpecification.Records.tlcOutcomeRecord` (`the record's plain restatement`)
  - Originally accompanied by 10 non-fork consequences settled as `.derived` under `Restatement.confirmed (.of "richard")`; updated to `Restatement.unconfirmed` and `Settled.unsettled` on `2026-12-18` upon retiring `OwnersLog.lean` without altering any record predicate or consequence theorem.
- **Fork 1 (`iso8601Record`, `accepts_lowercase_t_separator`):** Confirmed keeping RFC 3339 case-insensitive `'T'`/`'t'` separator (`confirm-iso8601-lower-t-1`, `2026-12-15`, `by richard`, `as owner`, `verdict confirmed`, verbatim words `"proceed per your recommendations. and yes i confirm."`, kept in `iso8601Deliverable.answers` and enforced by `iso8601Deliverable.keeps`).
- **Fork 2 (`cliPathRecord`, `rejects_bare_root_slash`):** Confirmed keeping bare `"/"` rejected fail-closed even when `allowTrailing = true` (`confirm-clipath-root-slash-1`, `2026-12-15`, `by richard`, `as owner`, `verdict confirmed`, verbatim words `"proceed per your recommendations. and yes i confirm."`, kept in `cliPathDeliverable.answers` and enforced by `cliPathDeliverable.keeps`).

```yaml
STATUS: VERIFIED
MODE: FORMAL_PROOF
EXECUTED: true
TOOLING: Lean 4.37.1, Regula v0.20.1, lean-intent v0.9.0, lean-no-comments v0.7.1, TLC v1.7.4
OBLIGATIONS_DISCHARGED: 5/5
REPAIR_ROUNDS_USED: 1/3
```

## Framework

### Locked Explanatory Framework

- **Explanandum ($O$):** Under the `Ziptility/RxDBDotNet` TLC trace-validation contract (`formal/replication-protocol/TraceValidation.tla`, `TraceValidation.cfg`, and `tools/rxdb-verify/specification/`), the compiled pure Lean 4 binary `rxdb-verify tla-trace` satisfies all seven formally specified pure verification sub-contracts (ISO-8601 UTC tick parsing with RFC 3339 case-insensitive `'T'`/`'t'` separator, canonical CLI/env path acceptance rejecting bare `"/"`, safe TLA+ identifier acceptance, ordinal string compression, monotonic tick compression, assumed-version resolution with millisecond-aligned-only fallback, and TLC exit-code/diagnostic classification) and enforces its thin CLI/IO trust boundaries fail-closed (UTF-8 decoding, strict RFC 8259 JSON without duplicate keys or unbounded nesting, regular non-symlink files and directories, 10 MiB trace bound, FIPS 180-4 SHA-256 verification of `tla2tools-v1.7.4.jar`, direct `java` exec without shell interpolation, and exact exit-code separation between TLC verdicts `0`/`1` and environment/boundary errors `2`).
- **Background Context ($\Gamma$):** Lean `v4.37.1` (`6be762c4573d467cf3159beda61a8e74cc269a36`) kernel and standard logical axioms (`propext`, `Classical.choice`, `Quot.sound`), `rbeauchamp/regula` `v0.20.1` (`standard-logical`), `rbeauchamp/lean-intent` `v0.9.0` (`--strict --no-awaiting`; verbatim `2026-12-15` owner confirmations preserved in `confirmation.md` after retiring `OwnersLog.lean`), `rbeauchamp/lean-no-comments` `v0.7.1` (`0`-comment ratchet across `24` Lean files), pinned `tla2tools-v1.7.4.jar` (SHA-256 `936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88`), and OpenJDK 17.
- **Observational Vocabulary ($\mathcal{L}_{\text{obs}}$):** Compiler/kernel check verdicts (`lake build --wfail`, `lake lint`, `lean-intent check`, `no-comments check`), generated `TraceData.tla` output bytes, and `rxdb-verify tla-trace` process exit codes (`0`, `1`, `2`) and `stdout`/`stderr` outputs across trace inputs, filesystem artifacts, and environment configurations.
- **Theoretical Vocabulary ($\mathcal{L}_{\text{theo}}$):** `LeanIntent.Record`, `Meets`, `Implementation`, `Runs`, `Execution.Reaches`, `RxDBVerifySpecification.{Healthy,Spec,Records,Adequacy,BlindSecondModel,Comparison,Deliverables,Required,Refinement}`, and `RxDBVerifyCLI.{Json,Sha256,Fs,TraceTranslate,TlcRunner}` boundary guards.
- **Complexity Metric ($C(H)$) & Component Removal ($\subsetneq$):** Cardinality of the four independent assurance pillars `{P1, P2, P3, P4}`; strict sub-theories omit one pillar at a time.
- **Non-Trivial Perturbations ($\delta$):** Single-rule semantic mutations to any of the seven pure contracts (including representation and order perturbations on `Compress` and `AssumedVersion`, Fork 1 `'t'` removal, Fork 2 bare `"/"` acceptance, non-leap calendar dates, UTC underflow/overflow, and TLC exit-code omission) or removal of a thin-IO boundary guard in `RxDBVerifyCLI`.

### Competing Hypotheses

- **Steelman / Existing-Sufficiency Rival ($H_0$):** The formal Lean 4 core stack alone (`P1`: 7 kernel `Meets` + `O1`-`O5` adequacy + 14 blind-model comparisons + 9 owner-confirmed answers; `P2`: strict `LeanIntent.Runs` compiled-IR reachability; `P3`: `regula standard-logical` kernel cone replay + `no-comments` zero-comment gate) already suffices to guarantee end-to-end fail-closed boundary enforcement of `rxdb-verify tla-trace` without additional runtime/IO boundary auditing or guards (`P4`).
- **Candidate Explanation ($H$):** End-to-end fail-closed enforcement of $O$ requires all four pillars `P1 ∧ P2 ∧ P3 ∧ P4`: `P1`-`P3` machine-check the 7 pure verification sub-contracts, their compiled-IR reachability from `main`, and totality/axiom/panic/comment hygiene across all 24 Lean files (`RxDBVerifyCore`, `RxDBVerifyCLI`, and `RxDBVerifySpecification`), while `P4` closes the thin CLI/OS/JSON/SHA-256/process-exec boundaries outside the 7 pure specifications, leaving an explicitly bounded residual OS/runtime TCB.
- **Rival Separation:** Active falsification probe `P17_missing_java` in Round 0 refuted $H_0$ directly: commit `a7be6fa` passed `P1`, `P2`, and `P3` with zero findings, yet executing `rxdb-verify tla-trace` with `PATH=/nonexistent_dir_for_probe` exited `1` (`FAIL: ... did not match expected TLC outcome`) instead of `2` (`trace-validation-error: java ...`) because Lean `v4.36.0`'s `IO.Process.output` reported spawn failure via child exit code and `stderr` rather than throwing `IO.Error`. Adding the `P4` spawn-failure guard in `RxDBVerifyCLI/TlcRunner.lean` closed the defect in Round 1; on Lean `v4.37.1` (`#16418`), `IO.Process.output` natively throws `IO.Error` on missing/non-executable `java` (`ENOENT`/`EACCES`), and `TlcRunner.lean` combines that `catch e` boundary with explicit `exitCode ∈ {126, 127}` defense-in-depth for broken `java` wrapper scripts.

## Execution Evidence

### 1. Root & Specification Builds, Regula Kernel Cone Replay, Strict Lean-Intent Execution Check, and Zero-Comment Check (Post-Repair Round 1)

```sh
(cd tools/rxdb-verify && lake build --wfail && lake build rxdb-verify --wfail && lake lint)
(cd tools/rxdb-verify/specification && lake build --wfail && lake lint && \
  lake exe lean-intent/lean-intent check --parent .. \
    --exclude-module RxDBVerifyCore.Iso8601 \
    --exclude-module RxDBVerifyCore.CliPath \
    --exclude-module RxDBVerifyCore.TlaIdent \
    --exclude-module RxDBVerifyCore.Compress \
    --exclude-module RxDBVerifyCore.AssumedVersion \
    --exclude-module RxDBVerifyCore.TlcOutcome \
    --strict --no-awaiting --require-confirmation)
no-comments check --bootstrap
```

Observed output (Post-Repair Round 1):

```text
Build completed successfully (31 jobs).
Build completed successfully (41 jobs).
  regula: read 14 claimed modules and 880 of their constants
regula: proof verdict: pass, which says nothing about what ran during the build, on .../tools/rxdb-verify
Build completed successfully (90 jobs).
  regula: read 11 claimed modules and 1489 of their constants
regula: proof verdict: pass, which says nothing about what ran during the build, on .../tools/rxdb-verify/specification
lean-intent check ok: modules=11 deliverables=7 confirmed_answers=9 implemented=7 awaiting=0 required_theorems=123 code_audited=1489 executed=7 axiom_checked=1489
ok: 25 file(s) checked, 0 comment(s), 0 line(s), merge-base b383ad06ec40 [bootstrap: no base ratchet at b383ad06ec40]
```

Observed output after post-audit review hardening (commit `c7466b3`):

```text
  regula: read 14 claimed modules and 885 of their constants
regula: proof verdict: pass, which says nothing about what ran during the build, on .../tools/rxdb-verify
  regula: read 11 claimed modules and 1533 of their constants
regula: proof verdict: pass, which says nothing about what ran during the build, on .../tools/rxdb-verify/specification
lean-intent check ok: modules=11 deliverables=7 confirmed_answers=9 implemented=7 awaiting=0 required_theorems=123 code_audited=1533 executed=7 axiom_checked=1533
ok: 25 file(s) checked, 0 comment(s), 0 line(s), merge-base b383ad06ec40 [bootstrap: no base ratchet at b383ad06ec40]
```

After the `2026-12-18` Lean `v4.37.1` upgrade and `OwnersLog.lean` retirement, `--require-confirmation` was dropped from `lean-intent check`; see [`formal/replication-protocol/README.md`](../../../formal/replication-protocol/README.md#tlc-trace-validation-tracevalidationtla) for the current verification commands and the `2026-12-18` entry in [Iteration Log](#iteration-log) below for the re-verified `v4.37.1` gate counts.

### 2. Kernel-Checked Formal Consistency, Rigidity, and Novel-Reach Witness (`lake env lean`)

```text
'htv_consistency_and_adequacy' depends on axioms: [propext, Classical.choice, Quot.sound]
'htv_rigidity_compress_order_perturbation' depends on axioms: [propext, Quot.sound]
'htv_rigidity_compress_zero_based_perturbation' depends on axioms: [propext]
'htv_rigidity_assumed_order_perturbation' does not depend on any axioms
'htv_novel_reach_offset_equivalence_and_compression' depends on axioms: [propext, Classical.choice, Quot.sound]
```

### 3. Live Trace Replay & Byte-for-Byte Reference Parity

All four live recorded traces from `TlaTraceValidationTests` (`live-graphql-auth-boundaries`, `live-graphql-occ-barrier-race`, `live-graphql-tie-group-pulls`, `live-graphql-topic-subscriptions`) plus a comprehensive 10-action synthetic trace (`parity-all-actions.ndjson`) produced byte-for-byte identical `TraceData.tla` modules (`13,480` total bytes, `0` diff lines) against the prior Python reference translator and passed real TLC `v1.7.4` model checking (`exit 0`).

## Minimality

Removing any single pillar of $H = \{P1, P2, P3, P4\}$ admits a concrete countermodel violating $O$:

- **Remove $P1$ (7 `Meets` proofs + `O1`-`O5` adequacy + blind comparison + owner confirmation):** A total, comment-free function returning constant `none`/`false`/`[]` passes `P2` (`Runs`), `P3` (`regula` + `no-comments`), and `P4`, yet rejects valid traces or accepts malformed paths/timestamps/TLC failures.
- **Remove $P2$ (strict `LeanIntent.Runs` compiled-IR reachability):** `RxDBVerifyCLI.main` can call an unproved stub instead of `RxDBVerifyCore.*` while `P1`, `P3`, and `P4` all pass green; `@[noinline]` on all 7 core subjects ensures compiled IR directly calls each proved implementation (`executed=7`).
- **Remove $P3$ (`regula standard-logical` kernel cone replay + `no-comments`):** A proof using `sorryAx`, `@[implemented_by]`, `partial`, or `panic!` compiles cleanly under `lake build` and can subvert runtime behavior or proof soundness while `P1`, `P2`, and `P4` remain satisfied.
- **Remove $P4$ (`RxDBVerifyCLI` thin-IO/JSON/SHA-256/process boundary guards — refutes $H_0$):** Directly witnessed by Round 0 probe `P17_missing_java` on commit `a7be6fa`, where `P1`-`P3` all passed `0` findings yet missing `java` on `PATH` caused exit code `1` instead of fail-closed boundary exit `2`. Likewise, removing `symlinkMetadata`, `sha256Hex`, or duplicate JSON key rejection permits symlink reads, tampered JARs, or JSON key-confusion inputs without breaking `P1`-`P3`.

## Local Rigidity

Kernel-checked and executed $\delta$-perturbations confirm zero surviving free parameters in the core contracts or boundary guards:

- **Representation & Order Perturbation on `Compress` ($\delta_1$):** Replacing strict ascending order with unsorted input order `[("b", 1), ("a", 2)]` is refuted by `htv_rigidity_compress_order_perturbation` (`¬ KeysSortedStr`), and shifting to 0-based IDs `[("a", 0)]` is refuted by `htv_rigidity_compress_zero_based_perturbation` (`¬ ContiguousIdsStr`). Both break TLA+ `DocIds == 1..N` ordinal tie-breaking semantics.
- **Order & Precision Perturbation on `AssumedVersion` ($\delta_2$):** Searching `history` forward instead of `history.reverse` returns version `1` instead of `2` on duplicate `(val, ticks, del)` (`htv_rigidity_assumed_order_perturbation`, zero axioms). Allowing millisecond fallback on sub-millisecond timestamps (`10002` vs `10001`) violates `htv_rigidity_assumed_subms_no_fallback`, which proves `resolveAssumedVersion` returns `mismatchVer` (`99`).
- **Owner-Confirmed Fork Perturbations ($\delta_3$, $\delta_4$):** Rejecting lowercase `'t'` violates `htv_rigidity_iso8601_fork1_lower_t` and probe `P11_iso_accept_lower_tz` (confirmed Fork 1); accepting bare `"/"` when `allowTrailing = true` violates `htv_rigidity_clipath_fork2_bare_root` and probe `P7_spec_dir_bare_root` (confirmed Fork 2).
- **Calendar, Range & TLC Exit-Code Perturbations ($\delta_5$):** Accepting non-leap `2026-02-29` (`htv_rigidity_iso8601_nonleap`), UTC underflow `0001-01-01T00:00:00+01:00` (`htv_rigidity_iso8601_underflow`), or matching an invariant message with wrong exit code `0` instead of `12` (`htv_rigidity_tlc_wrong_exitcode`) are all formally refuted.
- **Process-Exec Guard Perturbation ($\delta_6$):** Removing the `IO.Process.output` `catch e` or `exitCode ∈ {126, 127}` boundary guards in `RxDBVerifyCLI/TlcRunner.lean` breaks fail-closed exit-code-2 handling on missing `java` (`P17_missing_java`), non-executable `java` (`P17b_nonexec_java`), or broken `java` wrapper scripts exiting `126`/`127` (`TlcRunner_ShouldRejectJavaWrapperExit126Or127WithExit2`).

## Novel Reach

Two non-trivial consequences entailed by $\Gamma \cup \{H\}$ beyond baseline trace-replay observations $O$:

1. **Cross-Offset Tick Equational Collapse (`htv_novel_reach_offset_equivalence_and_compression`):** Any two syntactically distinct ISO-8601 timestamps encoding the same UTC instant across different timezone offsets (for example `2026-01-01T02:00:00+02:00` and `2026-01-01T00:00:00Z`) parse to identical `Nat` ticks and collapse to a single compressed clock slot (`length = 1`) in `Compress.compressTicks`, while two timestamps differing by `100ns` (`...5000001Z` vs `...5000002Z`) never alias under millisecond fallback in `AssumedVersion.resolveAssumedVersion`. This is not entailed by $\Gamma \cup \{O\}$ restricted to UTC `'Z'` timestamps alone (countermodel: a parser ignoring timezone offsets satisfies UTC-only traces yet fails offset equivalence).
2. **Non-Executable or Broken-Wrapper `java` Binary on `PATH` (`P17b_nonexec_java` & wrapper `126`/`127`):** On Lean `v4.37.1` (`#16418`), `IO.Process.output` raises `IO.Error` directly on `ENOENT`/`EACCES` (missing or `chmod 0644` `java` on `PATH`), while `TlcRunner.runTlcOnTrace` also fails closed with exit code `2` (`trace-validation-error:`) on POSIX wrapper exit codes `126`/`127`, preventing launch failures from ever being misreported as a TLC invariant/pass verdict (`0` or `1`).

## Trusted Computing Base

The following components remain outside kernel proof and form the explicit TCB:

1. **Lean 4 Toolchain & Standard Axioms:** Lean `v4.37.1` (`6be762c4573d467cf3159beda61a8e74cc269a36`) kernel, C code generator, C compiler, standard runtime (`Init`), and classical axioms (`propext`, `Classical.choice`, `Quot.sound`), plus `regula v0.20.1`, `lean-intent v0.9.0`, and `lean-no-comments v0.7.1`.
2. **Thin CLI Shell Beyond the 7 Proved Core Sub-Contracts:** `RxDBVerifyCLI.{Json,Sha256,Fs,TraceTranslate,TlcRunner}` and `RxDBVerifyCLI.main` are checked total, safe, panic-free, loop-free, and comment-free by `regula standard-logical` (`878` constants) and `no-comments`, empirically validated via 34 boundary probes plus byte-for-byte translation parity, and regression-tested per guard in `tests/RxDBDotNet.Tests/TraceValidation/RxdbVerifyCliBoundaryTests.cs`, but do not carry end-to-end formal Lean proofs of RFC 8259 JSON parsing, FIPS 180-4 SHA-256 equivalence, or full TLA+ AST emission.
3. **POSIX `lstat`/`fopen`/`lstat` TOCTOU Window:** Lean 4 stdlib `IO.FS.Handle.mk` opens files via C `fopen` without `O_NOFOLLOW` or `fstat(fd)`. `Fs.readRegularNonSymlinkFile` checks `symlinkMetadata` (`lstat`) both before opening and after bounded chunked reading, closing static symlinks, directories, FIFOs, and post-open swaps, while leaving a narrow concurrent local-attacker swap window between the pre-open `lstat` and `fopen` calls (mitigated in CI and local developer runs where trace files live in `0700` user-owned temp directories).
4. **External JVM & TLC Model Checker:** OpenJDK 17 and `tla2tools-v1.7.4.jar` (pinned by SHA-256 `936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88`), plus the TLA+ specifications (`RxDBReplicationCore.tla`, `TraceValidation.tla`, `TraceValidation.cfg`).

## Global Limits

- **Scope Boundary:** This audit covers `tools/rxdb-verify/` (`rxdb-verify tla-trace`) and its specification package `tools/rxdb-verify/specification/`. It makes no claim about the C# runtime recorder (`TlaTraceRecorder.cs`) beyond the NDJSON wire contract, nor about SQL Server or Redis engine behavior outside recorded traces.
- **Compiler/OS Boundary:** `LeanIntent.Runs` proves compiled-IR reachability from `main` to each of the 7 proved `RxDBVerifyCore` definitions (`executed=7`), not dynamic execution on every control-flow branch or absence of OS-level kernel/filesystem races.
- **Prior Published Reference Code Disclosure:** Prior Python reference code `scripts/validate_tla_traces.py` existed on public `main` (`b383ad0`) prior to blind formalization, weakening the independence premise with respect to pre-existing Python wire conventions as disclosed in `tools/rxdb-verify/specification/confirmation.md`.

## Falsification Protocol

### (a) Executed Active Falsification Probes

Executed 34 isolated boundary-falsification probes in disposable temporary directories outside the tracked tree against the compiled `tools/rxdb-verify/.lake/build/bin/rxdb-verify` binary:

- **Round 0 Probe Run (commit `a7be6fa`):** `38/39` checks passed; **1 falsifying probe (`P17_missing_java`) broke $H_0$ and exposed a real defect**:
  - Command: `PATH=/nonexistent_dir_for_probe rxdb-verify tla-trace --spec-dir formal/replication-protocol --tla-jar ~/.cache/rxdbdotnet/tla2tools-v1.7.4.jar <tmp>/valid.ndjson`
  - Observed Round 0 outcome: `rc=1`, `stderr: FAIL: trace 'probe-ok' (valid.ndjson) did not match expected TLC outcome (PASS).\ncould not execute external process 'java'` (violated exit-code-2 fail-closed boundary contract).
- **Round 1 Probe Run (after `RxDBVerifyCLI/TlcRunner.lean` repair):** `34/34` checks passed (`0` failures), covering:
  - Symlinks rejected fail-closed (`rc=2`): trace file (`P1`), `--spec-dir` without trailing slash (`P2`; Round 1 did not probe a trailing-slash `--spec-dir/` symlink), spec file inside non-symlink spec dir (`P3`), `--tla-jar` (`P4`).
  - Integrity & resource bounds (`rc=2`): 1-byte tampered JAR SHA-256 mismatch (`P5`), 10 MiB + 1 byte trace (`P6`), FIFO named pipe without hang (`P18`), 200-level nested JSON bomb (`P19`), directory passed as `--tla-jar` (`P22`).
  - Path, identifier, JSON, UTF-8 & ISO-8601 boundaries (`rc=2` reject / `rc=0` accept): `../` traversal, bare `"/"` on trace and `--spec-dir`, backslash, leading space, `TLA2TOOLS_CACHE` traversal (`P7`, `P21`); TLA+ comment breakout `*) /\ TRUE (*`, quote, newline, 129-char ident (`P8`); duplicate JSON keys (`P9`); invalid UTF-8 (`P10`); non-leap `2026-02-29`, UTC underflow/overflow, space separator, 8 fractional digits, `+14:01` offset rejected while lowercase `'t'`/`'z'` accepted (`P11`).
  - Process-exec boundary (`rc=2`): missing `java` on `PATH` (`P17`, `rc=2`, `trace-validation-error: java (JDK 17+) is required on PATH to run TLC trace validation`) and non-executable `chmod 0644` `java` on `PATH` (`P17b`, `rc=2`, `trace-validation-error: java (JDK 17+) is required on PATH to run TLC trace validation (could not execute external process 'java')`).
  - Real TLC model checking: tampered `PushReadDenied` disclosure rejected without `--expect-failure` (`P14`, `rc=1`), accepted with `--expect-failure NoUnauthorizedDisclosure` (`rc=0`), rejected with mismatched `--expect-failure NoLostCommittedUpdate` (`rc=1`), and empty-`DocIds` sentinel trace passing TLC (`P20`, `rc=0`).
- **Post-Audit Review Hardening (commit `c7466b3`):** Code review identified that Round 1 probe `P2` omitted a trailing-slash `--spec-dir/` symlink, where POSIX `lstat("symlink_dir/")` followed the symlink. Fixed `Fs.assertNonSymlinkDir` to normalize via `stripOneTrailingSlash` before calling `symlinkMetadata`, replaced `Compress.lean`'s insertion sort with a tail-recursive $O(N \log N)$ bottom-up merge sort (re-proved in `Refinement.lean`, with `countVersionEvents` made tail-recursive), deduplicated `RxDBVerifyCLI.runTlaTrace`, and added permanent CI-executed per-guard negative subprocess tests in `tests/RxDBDotNet.Tests/TraceValidation/RxdbVerifyCliBoundaryTests.cs` covering both `--spec-dir <symlink>` and `--spec-dir <symlink>/` as well as large-domain translation, resource/JSON/UTF-8/schema bounds, missing/non-executable `java` (`rc=2`), and unexpected/mismatched TLC outcomes (`rc=1`).

### (b) Open External Falsifier

Any concrete input trace, filesystem layout, or environment configuration where (1) `rxdb-verify tla-trace` exits `0` on a trace that TLC `v1.7.4` rejects under `TraceValidation.tla`, (2) `rxdb-verify tla-trace` returns a TLC verdict (`0` or `1`) when `java` fails to launch or `tla2tools-v1.7.4.jar` fails SHA-256 verification, or (3) `rxdb-verify tla-trace` emits a `TraceData.tla` module whose `DocIds` order, UTC tick order, or `assumed` version resolution disagrees with the seven confirmed `RxDBVerifySpecification` contracts refutes $H$.

## Iteration Log

- **Round 0 (commit `a7be6fa`):** Built `RxDBVerifyCLI` and passed all four static/formal gates (`regula` `14` root / `11` spec modules, `lean-intent check --strict --no-awaiting --require-confirmation` with `executed=7`, `no-comments` `25` files / `0` comments) plus byte-for-byte translation parity across 5 traces. Executed 39 active falsification probes; probe `P17_missing_java` falsified $H_0$ (`rc=1` instead of `rc=2` when `java` is missing from `PATH`).
- **Round 1 (post-repair):** Added `hasJavaOnPath` preflight check and Lean runtime spawn-failure detection (`out.exitCode == 126 || out.exitCode == 127 || containsSubstr "could not execute external process" out.stderr`) in `tools/rxdb-verify/RxDBVerifyCLI/TlcRunner.lean`. Re-ran all four formal gates (`regula` `14` root modules / `880` constants + `11` spec modules / `1,489` constants, `lean-intent` `executed=7`, `no-comments` `25` files / `0` comments), kernel-checked formal obligation witnesses (`0` `sorryAx`), and re-ran all 34 active falsification probes including `P17_missing_java` and `P17b_nonexec_java`: `34/34` passed. Verdict: `STATUS: VERIFIED` (`5/5`, `1/3` repair rounds).
- **Post-Audit Review Hardening (commit `c7466b3`):** Normalized trailing slashes inside `Fs.assertNonSymlinkDir` before `symlinkMetadata`, replaced `Compress.lean`'s insertion sort with a tail-recursive $O(N \log N)$ bottom-up merge sort (re-proved against locked `ordinalCompressRecord`/`tickCompressRecord` in `Refinement.lean`), made `countVersionEvents` tail-recursive, deduplicated `RxDBVerifyCLI.runTlaTrace`, removed dead `dedupStrAcc`, and committed per-guard CLI perimeter regression tests in `tests/RxDBDotNet.Tests/TraceValidation/RxdbVerifyCliBoundaryTests.cs`. Re-verified all four formal gates (`regula` `14` root modules / `885` constants + `11` spec modules / `1,533` constants, `lean-intent` `code_audited=1533` / `executed=7` / `axiom_checked=1533`, `no-comments` `25` files / `0` comments).
- **Concurrent `java.io.tmpdir` Isolation Hardening:** TLC/SANY (`util.SimpleFilenameToStream.read` in `tla2tools-v1.7.4.jar`) extracts standard library modules (`Naturals.tla`, `Sequences.tla`, `FiniteSets.tla`, `TLC.tla`) into `System.getProperty("java.io.tmpdir")` using `FileOutputStream` + `deleteOnExit()`, which raced under parallel xUnit test execution on shared `/tmp` (`java.lang.NullPointerException` / SANY `Module-Table lookup failure`). Updated `RxDBVerifyCLI/TlcRunner.lean` to create a per-invocation `workDir / "tmp"` directory before launching `java`, pass `-Djava.io.tmpdir=<workDir>/tmp` and `TMPDIR=<workDir>/tmp` (cleaned up with `workDir` in `finally`), applied matching per-invocation `-Djava.io.tmpdir` / `TMPDIR` isolation and fail-closed `mkdir` error handling in `scripts/check_tla.sh` (covered in `scripts/test_check_tla.py`), and added deterministic flag/cleanup, fail-closed temp-directory creation (exit `2`), and 8-way concurrent TLC regression tests in `tests/RxDBDotNet.Tests/TraceValidation/RxdbVerifyCliBoundaryTests.cs`. Re-verified all four formal gates (`regula` `14` root modules / `885` constants + `11` spec modules / `1,533` constants, `lean-intent` `code_audited=1533` / `executed=7` / `axiom_checked=1533`, `no-comments` `25` files / `0` comments).
- **Lean `v4.37.1` Upgrade, `#16418` Process-Exec Simplification & `OwnersLog.lean` Retirement (2026-12-18):** Upgraded both Lean workspaces and CI installers to `leanprover/lean4:v4.37.1` (`6be762c4573d467cf3159beda61a8e74cc269a36`), `regula v0.20.1`, `lean-intent v0.9.0`, and SHA-256-pinned `lean-no-comments v0.7.1`, and enabled `linter.unusedVariables.analyzeTactics = true` across both `lakefile.toml` packages (cleaning two dead tactic bindings in `Comparison.lean`). Retired `OwnersLog.lean` into Git history and `confirmation.md` (preserving verbatim `2026-12-15` owner confirmations and keeping both fork answers enforced in `Deliverable.answers`/`Deliverable.keeps`). Empirically verified Lean `v4.37.1` `#16418` raises `IO.Error` directly on missing (`ENOENT`) and non-executable (`EACCES`) `java` and no longer emits `"could not execute external process"`, removed the pre-`#16418` `hasJavaOnPath`/`hasJavaInDirs` workaround and stale stderr string heuristic from `RxDBVerifyCLI/TlcRunner.lean` while keeping `exitCode ∈ {126, 127}` defense-in-depth for broken `java` wrapper scripts, and added `TlcRunner_ShouldRejectJavaWrapperExit126Or127WithExit2` to `RxdbVerifyCliBoundaryTests.cs`. Re-verified all four formal gates (`regula v0.20.1`: `14` root modules / `878` constants + `10` spec modules / `1,673` constants; `lean-intent v0.9.0`: `modules=10 deliverables=7 confirmation=skipped implemented=7 awaiting=0 required_theorems=123 code_audited=1673 executed=7 axiom_checked=1673`; `no-comments v0.7.1`: `24` files / `0` comments) and live `RXDB_REQUIRE_TLC_TRACE_VALIDATION=1` trace & boundary suites.

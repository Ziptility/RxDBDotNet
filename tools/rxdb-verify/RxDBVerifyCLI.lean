module

import RxDBVerifyCore.TlcOutcome
import RxDBVerifyCLI.Fs
import RxDBVerifyCLI.TraceTranslate
import RxDBVerifyCLI.TlcRunner

public section

namespace RxDBVerifyCLI

def cliVersion : String := "0.1.0"

def validExpectedFailures : List String :=
  ["Deadlock", "TraceReachedEnd"] ++ RxDBVerifyCore.TlcOutcome.expectedInvariants

def usageText : String :=
  "Usage: rxdb-verify <subcommand> [options]\n\n" ++
  "Subcommands:\n" ++
  "  tla-trace [--spec-dir <dir>] [--tla-jar <jar>] [--translate-only]\n" ++
  "            [--expect-failure <tag>] <trace.ndjson> [<trace2.ndjson> ...]\n" ++
  "  --help, -h, help    Show this help message\n" ++
  "  --version           Show version\n"

structure TlaTraceOpts where
  specDir : Option String := none
  tlaJar : Option String := none
  translateOnly : Bool := false
  expectFailure : Option String := none
  traces : List String := []
  showHelp : Bool := false

def setOnce (cur : Option String) (val flag : String) : Except String (Option String) :=
  match cur with
  | none => .ok (some val)
  | some _ => .error s!"Duplicate option {flag}"

def parseTlaTraceArgsGo (positionalOnly : Bool) (opts : TlaTraceOpts) :
    List String → Except String TlaTraceOpts
  | [] => .ok { opts with traces := opts.traces.reverse }
  | arg :: rest =>
    if positionalOnly then
      parseTlaTraceArgsGo true { opts with traces := arg :: opts.traces } rest
    else if arg == "--" then
      parseTlaTraceArgsGo true opts rest
    else if arg == "--help" || arg == "-h" then
      .ok { opts with showHelp := true }
    else if arg == "--translate-only" then
      parseTlaTraceArgsGo false { opts with translateOnly := true } rest
    else if arg == "--spec-dir" then
      match rest with
      | val :: tl => do
        let next ← setOnce opts.specDir val "--spec-dir"
        parseTlaTraceArgsGo false { opts with specDir := next } tl
      | [] => .error "Option --spec-dir requires a value"
    else if arg.startsWith "--spec-dir=" then do
      let val := (arg.drop 11).toString
      let next ← setOnce opts.specDir val "--spec-dir"
      parseTlaTraceArgsGo false { opts with specDir := next } rest
    else if arg == "--tla-jar" then
      match rest with
      | val :: tl => do
        let next ← setOnce opts.tlaJar val "--tla-jar"
        parseTlaTraceArgsGo false { opts with tlaJar := next } tl
      | [] => .error "Option --tla-jar requires a value"
    else if arg.startsWith "--tla-jar=" then do
      let val := (arg.drop 10).toString
      let next ← setOnce opts.tlaJar val "--tla-jar"
      parseTlaTraceArgsGo false { opts with tlaJar := next } rest
    else if arg == "--expect-failure" then
      match rest with
      | val :: tl => do
        let next ← setOnce opts.expectFailure val "--expect-failure"
        parseTlaTraceArgsGo false { opts with expectFailure := next } tl
      | [] => .error "Option --expect-failure requires a value"
    else if arg.startsWith "--expect-failure=" then do
      let val := (arg.drop 17).toString
      let next ← setOnce opts.expectFailure val "--expect-failure"
      parseTlaTraceArgsGo false { opts with expectFailure := next } rest
    else if arg.startsWith "-" then
      .error s!"Unknown option: {arg}"
    else
      parseTlaTraceArgsGo false { opts with traces := arg :: opts.traces } rest

def validateTracePaths : List String → Except String (List System.FilePath)
  | [] => .ok []
  | raw :: rest => do
    let p ← Fs.validatePathArg false raw "trace file"
    let tail ← validateTracePaths rest
    .ok (p :: tail)

def processTraces (specDir : System.FilePath) (tlaJar? : Option System.FilePath)
    (translateOnly : Bool) (expectFailure : Option String) :
    List System.FilePath → IO UInt32
  | [] => pure 0
  | tracePath :: rest => do
    let name := tracePath.fileName.getD tracePath.toString
    match ← Fs.readRegularNonSymlinkFile tracePath "trace file" Fs.maxTraceFileBytes with
    | .error err =>
      IO.eprintln s!"trace-validation-error: {err}"
      pure 2
    | .ok rawBytes =>
      match TraceTranslate.parseAndTranslateTrace rawBytes tracePath.toString with
      | .error err =>
        IO.eprintln s!"trace-validation-error: {err}"
        pure 2
      | .ok (scenario, eventCount, tlaText) =>
        if translateOnly then
          IO.println s!"  [TRANSLATED] {scenario} ({eventCount} events) <- {name}"
          processTraces specDir tlaJar? translateOnly expectFailure rest
        else
          match tlaJar? with
          | none =>
            IO.eprintln "trace-validation-error: tla2tools.jar was not resolved"
            pure 2
          | some jarAbs =>
            match ← TlcRunner.runTlcOnTrace tlaText specDir jarAbs expectFailure with
            | .error err =>
              IO.eprintln s!"trace-validation-error: {err}"
              pure 2
            | .ok (passed, tlcOutput) =>
              if !passed then
                let expLabel := expectFailure.getD "PASS"
                IO.eprintln s!"FAIL: trace '{scenario}' ({name}) did not match expected TLC outcome ({expLabel})."
                IO.eprintln tlcOutput
                pure 1
              else
                let label := match expectFailure with
                  | some tag => s!"{scenario} -> expected {tag}"
                  | none => s!"{scenario} ({eventCount} events)"
                IO.println s!"  [PASS] {label}"
                processTraces specDir tlaJar? translateOnly expectFailure rest

def runTlaTrace (rawArgs : List String) : IO UInt32 := do
  match parseTlaTraceArgsGo false {} rawArgs with
  | .error err =>
    IO.eprintln s!"trace-validation-error: {err}"
    pure 2
  | .ok opts =>
    if opts.showHelp then
      IO.print usageText
      pure 0
    else if opts.traces.isEmpty then
      IO.eprintln "trace-validation-error: at least one NDJSON trace file is required"
      pure 2
    else
      match opts.expectFailure with
      | some tag =>
        if opts.translateOnly then
          IO.eprintln "trace-validation-error: --expect-failure cannot be combined with --translate-only"
          pure 2
        else if !validExpectedFailures.contains tag then
          IO.eprintln s!"trace-validation-error: Unsupported --expect-failure value {tag.quote}"
          pure 2
        else
          let specRaw := opts.specDir.getD "formal/replication-protocol"
          let specLabel := if opts.specDir.isSome then "--spec-dir" else "default spec directory"
          match Fs.validatePathArg true specRaw specLabel with
          | .error err =>
            IO.eprintln s!"trace-validation-error: {err}"
            pure 2
          | .ok specPath =>
            match ← Fs.assertNonSymlinkDir specPath specLabel with
            | .error err =>
              IO.eprintln s!"trace-validation-error: {err}"
              pure 2
            | .ok verifiedSpecDir =>
              match ← Fs.resolveAndVerifyTlaJar opts.tlaJar with
              | .error err =>
                IO.eprintln s!"trace-validation-error: {err}"
                pure 2
              | .ok jarAbs =>
                match validateTracePaths opts.traces with
                | .error err =>
                  IO.eprintln s!"trace-validation-error: {err}"
                  pure 2
                | .ok tracePaths =>
                  processTraces verifiedSpecDir (some jarAbs) false (some tag) tracePaths
      | none =>
        let specRaw := opts.specDir.getD "formal/replication-protocol"
        let specLabel := if opts.specDir.isSome then "--spec-dir" else "default spec directory"
        match Fs.validatePathArg true specRaw specLabel with
        | .error err =>
          IO.eprintln s!"trace-validation-error: {err}"
          pure 2
        | .ok specPath =>
          match ← Fs.assertNonSymlinkDir specPath specLabel with
          | .error err =>
            IO.eprintln s!"trace-validation-error: {err}"
            pure 2
          | .ok verifiedSpecDir =>
            let jarRes : Except String (Option System.FilePath) ←
              if opts.translateOnly then
                match opts.tlaJar with
                | some _ =>
                  match ← Fs.resolveAndVerifyTlaJar opts.tlaJar with
                  | Except.error e => pure (Except.error e)
                  | Except.ok p => pure (Except.ok (some p))
                | none => pure (Except.ok none)
              else
                match ← Fs.resolveAndVerifyTlaJar opts.tlaJar with
                | Except.error e => pure (Except.error e)
                | Except.ok p => pure (Except.ok (some p))
            match jarRes with
            | Except.error err =>
              IO.eprintln s!"trace-validation-error: {err}"
              pure 2
            | Except.ok jar? =>
              match validateTracePaths opts.traces with
              | .error err =>
                IO.eprintln s!"trace-validation-error: {err}"
                pure 2
              | .ok tracePaths =>
                processTraces verifiedSpecDir jar? opts.translateOnly none tracePaths

end RxDBVerifyCLI

def main (args : List String) : IO UInt32 :=
  match args with
  | [] | ["--help"] | ["-h"] | ["help"] => do
    IO.print RxDBVerifyCLI.usageText
    pure 0
  | ["--version"] => do
    IO.println s!"rxdb-verify {RxDBVerifyCLI.cliVersion}"
    pure 0
  | "tla-trace" :: rest =>
    RxDBVerifyCLI.runTlaTrace rest
  | cmd :: _ => do
    IO.eprintln s!"trace-validation-error: unknown subcommand {cmd.quote}"
    pure 2

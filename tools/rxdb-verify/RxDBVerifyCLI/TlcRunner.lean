module

import RxDBVerifyCore.TlcOutcome
import RxDBVerifyCLI.Fs

public section

namespace RxDBVerifyCLI.TlcRunner

open RxDBVerifyCLI

def tlcWorkers : String := "1"

def tlcFp : String := "0"

def tlcSeed : String := "1"

def requiredSpecFiles : List String :=
  [ "RxDBReplicationCore.tla"
  , "TraceValidation.tla"
  , "TraceValidation.cfg"
  ]

def readSpecFiles (specDir : System.FilePath) :
    List String → IO (Except String (List (String × ByteArray)))
  | [] => pure (.ok [])
  | name :: rest => do
    match ← Fs.readRegularNonSymlinkFile (specDir / name) s!"spec file {name}" Fs.maxSpecFileBytes with
    | .error e => pure (.error e)
    | .ok bytes =>
      match ← readSpecFiles specDir rest with
      | .error e => pure (.error e)
      | .ok tail => pure (.ok ((name, bytes) :: tail))

def writeSpecFiles (workDir : System.FilePath) :
    List (String × ByteArray) → IO (Except String Unit)
  | [] => pure (.ok ())
  | (name, bytes) :: rest => do
    let wRes : Except String Unit ← try
      IO.FS.writeBinFile (workDir / name) bytes
      pure (Except.ok ())
    catch e =>
      pure (Except.error s!"Failed to stage spec file {name}: {e}")
    match wRes with
    | Except.error e => pure (Except.error e)
    | Except.ok () => writeSpecFiles workDir rest

def cleanupDirQuiet (dir : System.FilePath) : IO Unit := do
  try
    IO.FS.removeDirAll dir
  catch _ =>
    pure ()

def hasJavaInDirs : List System.FilePath → IO Bool
  | [] => pure false
  | dir :: rest => do
    let candidate := dir / "java"
    let found ← try
      let st ← candidate.metadata
      pure (st.type == .file)
    catch _ =>
      pure false
    if found then pure true else hasJavaInDirs rest

def hasJavaOnPath : IO Bool := do
  match ← IO.getEnv "PATH" with
  | none => pure false
  | some raw =>
    if raw.isEmpty then pure false
    else hasJavaInDirs (System.SearchPath.parse raw)

def runTlcOnTrace (tlaModuleText : String) (specDir tlaJarAbs : System.FilePath)
    (expectFailure : Option String) : IO (Except String (Bool × String)) := do
  if !(← hasJavaOnPath) then
    pure (Except.error "java (JDK 17+) is required on PATH to run TLC trace validation")
  else
  match ← readSpecFiles specDir requiredSpecFiles with
  | .error e => pure (.error e)
  | .ok specContents =>
    match ← Fs.createTempWorkDir with
    | .error e => pure (.error e)
    | .ok workDir =>
      try
        match ← writeSpecFiles workDir specContents with
        | .error e => pure (.error e)
        | .ok () =>
          let writeTraceRes : Except String Unit ← try
            IO.FS.writeBinFile (workDir / "TraceData.tla") tlaModuleText.toUTF8
            pure (Except.ok ())
          catch e =>
            pure (Except.error s!"Failed to write TraceData.tla: {e}")
          match writeTraceRes with
          | Except.error e => pure (Except.error e)
          | Except.ok () =>
            let metaDir := workDir / "meta"
            let javaTmpDir := workDir / "tmp"
            let createTmpRes : Except String Unit ← try
              IO.FS.createDir javaTmpDir
              pure (Except.ok ())
            catch e =>
              pure (Except.error s!"Failed to create isolated Java temp directory {javaTmpDir}: {e}")
            match createTmpRes with
            | Except.error e => pure (Except.error e)
            | Except.ok () =>
              let procRes : Except String IO.Process.Output ← try
                let out ← IO.Process.output {
                  cmd := "java"
                  args := #[
                    "-XX:+UseParallelGC",
                    s!"-Djava.io.tmpdir={javaTmpDir}",
                    "-cp", tlaJarAbs.toString,
                    "tlc2.TLC",
                    "-workers", tlcWorkers,
                    "-fp", tlcFp,
                    "-seed", tlcSeed,
                    "-cleanup",
                    "-metadir", metaDir.toString,
                    "-config", (workDir / "TraceValidation.cfg").toString,
                    (workDir / "TraceValidation.tla").toString
                  ]
                  cwd := some workDir
                  env := #[("TMPDIR", some javaTmpDir.toString)]
                }
                pure (Except.ok out)
              catch e =>
                pure (Except.error s!"java (JDK 17+) is required on PATH to run TLC trace validation ({e})")
              match procRes with
              | Except.error e => pure (Except.error e)
              | Except.ok out =>
                if out.exitCode == 126 || out.exitCode == 127 ||
                    RxDBVerifyCore.TlcOutcome.containsSubstr "could not execute external process" out.stderr then
                  pure (Except.error s!"java (JDK 17+) is required on PATH to run TLC trace validation ({out.stderr.trimAscii.toString})")
                else
                  let combined := out.stdout ++ out.stderr
                  let rc : Int := Int.ofNat out.exitCode.toNat
                  let ok := RxDBVerifyCore.TlcOutcome.checkTlcOutcome expectFailure rc combined
                  pure (.ok (ok, combined))
      finally
        cleanupDirQuiet workDir

end RxDBVerifyCLI.TlcRunner

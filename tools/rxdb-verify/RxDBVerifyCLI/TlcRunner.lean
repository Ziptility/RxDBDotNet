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

def runTlcOnTrace (tlaModuleText : String) (specDir tlaJarAbs : System.FilePath)
    (expectFailure : Option String) : IO (Except String (Bool × String)) := do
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
            let procRes : Except String IO.Process.Output ← try
              let out ← IO.Process.output {
                cmd := "java"
                args := #[
                  "-XX:+UseParallelGC",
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
              }
              pure (Except.ok out)
            catch e =>
              pure (Except.error s!"java (JDK 17+) is required on PATH to run TLC trace validation ({e})")
            match procRes with
            | Except.error e => pure (Except.error e)
            | Except.ok out =>
              let combined := out.stdout ++ out.stderr
              let rc : Int := Int.ofNat out.exitCode.toNat
              let ok := RxDBVerifyCore.TlcOutcome.checkTlcOutcome expectFailure rc combined
              pure (.ok (ok, combined))
      finally
        cleanupDirQuiet workDir

end RxDBVerifyCLI.TlcRunner

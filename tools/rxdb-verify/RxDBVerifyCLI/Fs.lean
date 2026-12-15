module

import RxDBVerifyCore.CliPath
import RxDBVerifyCLI.Sha256

public section

namespace RxDBVerifyCLI.Fs

def tlaVersion : String := "v1.7.4"

def tlaSha256 : String := "936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"

def maxTraceFileBytes : Nat := 10 * 1024 * 1024

def maxSpecFileBytes : Nat := 10 * 1024 * 1024

def maxJarFileBytes : Nat := 64 * 1024 * 1024

def stripOneTrailingSlash (s : String) : String :=
  if s.length > 1 && s.endsWith "/" then
    (s.dropEnd 1).toString
  else
    s

def validatePathArg (allowTrailing : Bool) (raw : String) (label : String) :
    Except String System.FilePath :=
  if RxDBVerifyCore.CliPath.isValidCliPath allowTrailing raw then
    Except.ok (System.FilePath.mk raw)
  else
    Except.error s!"{label} must be a valid canonical path without control characters, whitespace padding, backslashes, or traversal segments: {raw.quote}"

def readChunks (h : IO.FS.Handle) (path : System.FilePath) (label : String)
    (maxBytes : Nat) (acc : ByteArray) : Nat → IO (Except String ByteArray)
  | 0 => pure (Except.error s!"{label} exceeded read chunk bound: {path}")
  | fuel + 1 => do
    let chunkRes : Except String ByteArray ← try
      pure (Except.ok (← h.read 65536))
    catch e =>
      pure (Except.error s!"Failed to read {label}: {path} ({e})")
    match chunkRes with
    | Except.error err => pure (Except.error err)
    | Except.ok chunk =>
      if chunk.isEmpty then
        pure (Except.ok acc)
      else
        let next := acc ++ chunk
        if next.size > maxBytes then
          pure (Except.error s!"{label} exceeds maximum size of {maxBytes} bytes: {path}")
        else
          readChunks h path label maxBytes next fuel

def readRegularNonSymlinkFile (path : System.FilePath) (label : String) (maxBytes : Nat) :
    IO (Except String ByteArray) := do
  let meta1 : Except String IO.FS.Metadata ← try
    pure (Except.ok (← path.symlinkMetadata))
  catch e =>
    pure (Except.error s!"{label} does not exist or cannot be stat'd: {path} ({e})")
  match meta1 with
  | Except.error err => pure (Except.error err)
  | Except.ok st1 =>
    if st1.type == .symlink then
      pure (Except.error s!"{label} must not be a symlink: {path}")
    else if st1.type != .file then
      pure (Except.error s!"{label} must be a regular file: {path}")
    else if st1.byteSize.toNat > maxBytes then
      pure (Except.error s!"{label} exceeds maximum size of {maxBytes} bytes: {path}")
    else
      let openRes : Except String IO.FS.Handle ← try
        pure (Except.ok (← IO.FS.Handle.mk path .read))
      catch e =>
        pure (Except.error s!"Failed to open {label}: {path} ({e})")
      match openRes with
      | Except.error err => pure (Except.error err)
      | Except.ok handle =>
        let readRes ← readChunks handle path label maxBytes ByteArray.empty (maxBytes + 4)
        match readRes with
        | Except.error err => pure (Except.error err)
        | Except.ok bytes =>
          let meta2 : Except String IO.FS.Metadata ← try
            pure (Except.ok (← path.symlinkMetadata))
          catch e =>
            pure (Except.error s!"Failed to verify {label} after read: {path} ({e})")
          match meta2 with
          | Except.error err => pure (Except.error err)
          | Except.ok st2 =>
            if st2.type == .symlink then
              pure (Except.error s!"{label} must not be a symlink: {path}")
            else if st2.type != .file then
              pure (Except.error s!"{label} must be a regular file: {path}")
            else
              pure (Except.ok bytes)

def assertNonSymlinkDir (path : System.FilePath) (label : String) :
    IO (Except String System.FilePath) := do
  let norm := System.FilePath.mk (stripOneTrailingSlash path.toString)
  let metaRes : Except String IO.FS.Metadata ← try
    pure (Except.ok (← norm.symlinkMetadata))
  catch e =>
    pure (Except.error s!"{label} does not exist or cannot be stat'd: {norm} ({e})")
  match metaRes with
  | Except.error err => pure (Except.error err)
  | Except.ok st =>
    if st.type == .symlink then
      pure (Except.error s!"{label} must not be a symlink: {norm}")
    else if st.type != .dir then
      pure (Except.error s!"{label} must be a directory: {norm}")
    else
      pure (Except.ok norm)

def nonEmptyEnv (name : String) : IO (Option String) := do
  match ← IO.getEnv name with
  | some v => pure (if v.isEmpty then none else some v)
  | none => pure none

def resolveTlaJarPath (explicitJar : Option String) : IO (Except String System.FilePath) := do
  match explicitJar with
  | some raw =>
    pure (validatePathArg false raw "--tla-jar")
  | none =>
    match ← nonEmptyEnv "TLA2TOOLS_CACHE" with
    | some v =>
      pure (validatePathArg false v "TLA2TOOLS_CACHE")
    | none =>
      match ← nonEmptyEnv "XDG_CACHE_HOME" with
      | some x =>
        match validatePathArg true x "XDG_CACHE_HOME" with
        | Except.error e => pure (Except.error e)
        | Except.ok base =>
          pure (Except.ok (System.FilePath.mk (stripOneTrailingSlash base.toString) / "rxdbdotnet" / s!"tla2tools-{tlaVersion}.jar"))
      | none =>
        match ← nonEmptyEnv "HOME" with
        | some h =>
          match validatePathArg true h "HOME" with
          | Except.error e => pure (Except.error e)
          | Except.ok base =>
            pure (Except.ok (System.FilePath.mk (stripOneTrailingSlash base.toString) / ".cache" / "rxdbdotnet" / s!"tla2tools-{tlaVersion}.jar"))
        | none =>
          pure (Except.error "Either --tla-jar, TLA2TOOLS_CACHE, XDG_CACHE_HOME, or HOME must be set")

def resolveAndVerifyTlaJar (explicitJar : Option String) : IO (Except String System.FilePath) := do
  match ← resolveTlaJarPath explicitJar with
  | Except.error e => pure (Except.error e)
  | Except.ok jarPath =>
    match ← readRegularNonSymlinkFile jarPath "tla2tools.jar" maxJarFileBytes with
    | Except.error e => pure (Except.error e)
    | Except.ok jarBytes =>
      let actualSha := RxDBVerifyCLI.Sha256.sha256Hex jarBytes
      if actualSha != tlaSha256 then
        pure (Except.error s!"SHA-256 mismatch for {jarPath}: expected {tlaSha256}, got {actualSha}")
      else
        try
          let absPath ← IO.FS.realPath jarPath
          pure (Except.ok absPath)
        catch e =>
          pure (Except.error s!"Failed to resolve canonical path for {jarPath}: {e}")

def createTempWorkDirLoop (baseDir : String) (pid : UInt32) (nanos : Nat) (attempt : Nat) :
    Nat → IO (Except String System.FilePath)
  | 0 => pure (Except.error "Failed to allocate unique temporary TLC work directory")
  | fuel + 1 => do
    let candidate := System.FilePath.mk s!"{baseDir}/rxdb_tla_trace_{pid}_{nanos}_{attempt}"
    let res : Except String (Option System.FilePath) ← try
      IO.FS.createDir candidate
      let st ← candidate.symlinkMetadata
      if st.type != .dir then
        pure (Except.error s!"Temporary directory is not a regular directory: {candidate}")
      else
        let real ← IO.FS.realPath candidate
        pure (Except.ok (some real))
    catch
      | .alreadyExists .. => pure (Except.ok none)
      | e => pure (Except.error s!"Failed to create temporary directory {candidate}: {e}")
    match res with
    | Except.error e => pure (Except.error e)
    | Except.ok (some dir) => pure (Except.ok dir)
    | Except.ok none => createTempWorkDirLoop baseDir pid nanos (attempt + 1) fuel

def createTempWorkDir : IO (Except String System.FilePath) := do
  let rawBase := (← nonEmptyEnv "TMPDIR").getD "/tmp"
  let baseDir := stripOneTrailingSlash rawBase
  let pid ← IO.Process.getPID
  let nanos ← IO.monoNanosNow
  createTempWorkDirLoop baseDir pid nanos 0 32

end RxDBVerifyCLI.Fs

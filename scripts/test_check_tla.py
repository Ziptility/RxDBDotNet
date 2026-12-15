#!/usr/bin/env python3
"""Self-tests for scripts/check_tla.sh."""

from __future__ import annotations

import json
import os
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPT_SRC = Path(__file__).with_name("check_tla.sh")
SPEC_SRC_DIR = REPO_ROOT / "formal" / "replication-protocol"
PINNED_SHA256 = "936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"
VALID_JAR_BYTES = b"VALID_FAKE_TLA2TOOLS_JAR\n"

EXPECTED_CONFIGS = [
    "Protocol.cfg",
    "FindingConflictLeak.cfg",
    "FindingPartialBatch.cfg",
    "FindingTOCTOU.cfg",
    "FindingCommitOrder.cfg",
    "FindingTruncatedCheckpoint.cfg",
]

DEFAULT_JAVA_PLAN: dict[str, dict[str, object]] = {
    "Protocol.cfg": {
        "rc": 0,
        "stdout": (
            "TLC2 Version 2.19\n"
            "Model checking completed. No error has been found.\n"
            "100 states generated, 50 distinct states found, 0 states left on queue.\n"
            "Finished in 01s at (2026-01-01 00:00:00)\n"
        ),
    },
    "FindingConflictLeak.cfg": {
        "rc": 12,
        "stdout": (
            "Error: Invariant NoUnauthorizedDisclosure is violated.\n"
            "10 states generated, 5 distinct states found, 0 states left on queue.\n"
            "Finished in 00s at (2026-01-01 00:00:00)\n"
        ),
    },
    "FindingPartialBatch.cfg": {
        "rc": 12,
        "stdout": (
            "Error: Invariant NoPartialBatchWrite is violated.\n"
            "12 states generated, 6 distinct states found, 0 states left on queue.\n"
            "Finished in 00s at (2026-01-01 00:00:00)\n"
        ),
    },
    "FindingTOCTOU.cfg": {
        "rc": 12,
        "stdout": (
            "Error: Invariant NoLostCommittedUpdate is violated.\n"
            "14 states generated, 7 distinct states found, 0 states left on queue.\n"
            "Finished in 00s at (2026-01-01 00:00:00)\n"
        ),
    },
    "FindingCommitOrder.cfg": {
        "rc": 12,
        "stdout": (
            "Error: Invariant NoSkippedDocumentAcrossTies is violated.\n"
            "16 states generated, 8 distinct states found, 0 states left on queue.\n"
            "Finished in 00s at (2026-01-01 00:00:00)\n"
        ),
    },
    "FindingTruncatedCheckpoint.cfg": {
        "rc": 13,
        "stdout": (
            "Error: Temporal properties were violated.\n"
            "Back to state 7: <ClientPull line 352, col 5 to line 385, col 73 of module RxDBReplicationProtocol>\n"
            "18 states generated, 9 distinct states found, 0 states left on queue.\n"
            "Finished in 00s at (2026-01-01 00:00:00)\n"
        ),
    },
}

POSIX_TOOLS = (
    "awk",
    "bash",
    "cat",
    "dirname",
    "grep",
    "mkdir",
    "mktemp",
    "mv",
    "rm",
    "tail",
)


def _write_python_shim(bin_dir: Path, name: str, script_body: str) -> Path:
    helper = bin_dir / f"_{name}_shim.py"
    helper.write_text(script_body, encoding="utf-8")
    wrapper = bin_dir / name
    wrapper.write_text(
        "#!/bin/sh\n"
        f"exec {shlex.quote(sys.executable)} -B {shlex.quote(str(helper))} \"$@\"\n",
        encoding="utf-8",
    )
    wrapper.chmod(0o755)
    return wrapper


class CheckTlaScriptTests(unittest.TestCase):
    def setUp(self) -> None:
        if os.name == "nt":
            self.skipTest("POSIX bash script tests")

        self._tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmpdir.cleanup)
        self.root = Path(self._tmpdir.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self.cache_dir = self.root / "cache"
        self.cache_dir.mkdir()
        self.tmp_work = self.root / "tmp"
        self.tmp_work.mkdir()

        self._seed_repo_fixture()

    def _seed_repo_fixture(self) -> None:
        for filename, content in (
            ("README.md", "# RxDBDotNet\n"),
            ("SECURITY.md", "# Security Policy\n"),
            ("CODE_OF_CONDUCT.md", "# Code of Conduct\n"),
            (".github/workflows/ci.yml", "name: CI\n"),
        ):
            target = self.repo / filename
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content, encoding="utf-8")

        scripts_dir = self.repo / "scripts"
        scripts_dir.mkdir(parents=True, exist_ok=True)
        self.script_path = scripts_dir / "check_tla.sh"
        shutil.copy2(SCRIPT_SRC, self.script_path)
        self.script_path.chmod(0o755)

        self.spec_dir = self.repo / "formal" / "replication-protocol"
        self.spec_dir.mkdir(parents=True, exist_ok=True)
        for src_file in SPEC_SRC_DIR.iterdir():
            if src_file.is_file():
                shutil.copy2(src_file, self.spec_dir / src_file.name)

    def _build_env(
        self,
        *,
        java_plan: dict[str, dict[str, object]] | None = None,
        include_java: bool = True,
        curl_plan: dict[str, object] | None = None,
        include_curl: bool = True,
        hash_mode: str = "fake_sha256sum",
        extra_env: dict[str, str] | None = None,
        include_home: bool = True,
    ) -> tuple[dict[str, str], Path, Path]:
        bin_dir = Path(tempfile.mkdtemp(dir=self.root, prefix="bin_"))
        for tool in POSIX_TOOLS:
            resolved = shutil.which(tool)
            self.assertIsNotNone(resolved, f"Required POSIX tool not found: {tool}")
            os.symlink(resolved, bin_dir / tool)

        if hash_mode == "fake_sha256sum":
            _write_python_shim(
                bin_dir,
                "sha256sum",
                "import hashlib, sys\n"
                f"PINNED = {PINNED_SHA256!r}\n"
                f"VALID = {VALID_JAR_BYTES!r}\n"
                "path = sys.argv[1]\n"
                "with open(path, 'rb') as fh:\n"
                "    data = fh.read()\n"
                "digest = PINNED if data == VALID else hashlib.sha256(data).hexdigest()\n"
                "print(f'{digest}  {path}')\n",
            )
        elif hash_mode == "real_sha256sum":
            real_tool = shutil.which("sha256sum")
            if real_tool is None:
                self.skipTest("sha256sum not installed on host")
            os.symlink(real_tool, bin_dir / "sha256sum")
        elif hash_mode == "real_shasum":
            real_tool = shutil.which("shasum")
            if real_tool is None:
                self.skipTest("shasum not installed on host")
            os.symlink(real_tool, bin_dir / "shasum")
        elif hash_mode == "none":
            pass
        else:
            raise ValueError(f"Unsupported hash_mode: {hash_mode}")

        java_log = bin_dir / "java_calls.jsonl"
        if include_java:
            plan = DEFAULT_JAVA_PLAN if java_plan is None else java_plan
            plan_path = bin_dir / "java_plan.json"
            plan_path.write_text(json.dumps(plan), encoding="utf-8")
            _write_python_shim(
                bin_dir,
                "java",
                "import json, os, sys\n"
                "from pathlib import Path\n"
                f"PLAN_PATH = Path({str(plan_path)!r})\n"
                f"LOG_PATH = Path({str(java_log)!r})\n"
                "args = sys.argv[1:]\n"
                "with LOG_PATH.open('a', encoding='utf-8') as fh:\n"
                "    java_tmp = ''\n"
                "    saw_main = False\n"
                "    tmp_before_main = False\n"
                "    for arg in args:\n"
                "        if arg.startswith('-Djava.io.tmpdir='):\n"
                "            java_tmp = arg[len('-Djava.io.tmpdir='):]\n"
                "            if not saw_main:\n"
                "                tmp_before_main = True\n"
                "        elif arg == 'tlc2.TLC':\n"
                "            saw_main = True\n"
                "    java_tmp_is_real_dir = bool(java_tmp) and os.path.isdir(java_tmp) and not os.path.islink(java_tmp)\n"
                "    fh.write(json.dumps({\n"
                "        'args': args,\n"
                "        'cwd': os.getcwd(),\n"
                "        'tmpdir_env': os.environ.get('TMPDIR', ''),\n"
                "        'java_tmp': java_tmp,\n"
                "        'java_tmp_before_main': tmp_before_main,\n"
                "        'java_tmp_is_real_dir': java_tmp_is_real_dir,\n"
                "    }) + '\\n')\n"
                "cfg_name = ''\n"
                "if '-config' in args:\n"
                "    idx = args.index('-config')\n"
                "    if idx + 1 < len(args):\n"
                "        cfg_name = Path(args[idx + 1]).name\n"
                "plan = json.loads(PLAN_PATH.read_text(encoding='utf-8'))\n"
                "entry = plan.get(cfg_name, {'rc': 1, 'stdout': f'Unexpected cfg: {cfg_name}\\n'})\n"
                "sys.stdout.write(str(entry['stdout']))\n"
                "raise SystemExit(int(entry['rc']))\n",
            )

        curl_log = bin_dir / "curl_calls.jsonl"
        if include_curl:
            c_plan = {"mode": "valid"} if curl_plan is None else curl_plan
            c_plan_path = bin_dir / "curl_plan.json"
            c_plan_path.write_text(json.dumps(c_plan), encoding="utf-8")
            _write_python_shim(
                bin_dir,
                "curl",
                "import json, sys, time\n"
                "from pathlib import Path\n"
                f"PLAN_PATH = Path({str(c_plan_path)!r})\n"
                f"LOG_PATH = Path({str(curl_log)!r})\n"
                f"VALID = {VALID_JAR_BYTES!r}\n"
                "args = sys.argv[1:]\n"
                "out_path = ''\n"
                "if '-o' in args:\n"
                "    idx = args.index('-o')\n"
                "    if idx + 1 < len(args):\n"
                "        out_path = args[idx + 1]\n"
                "with LOG_PATH.open('a', encoding='utf-8') as fh:\n"
                "    fh.write(json.dumps({'args': args, 'out_path': out_path}) + '\\n')\n"
                "plan = json.loads(PLAN_PATH.read_text(encoding='utf-8'))\n"
                "mode = plan['mode']\n"
                "if mode == 'valid':\n"
                "    Path(out_path).write_bytes(VALID)\n"
                "    raise SystemExit(0)\n"
                "if mode == 'tampered':\n"
                "    Path(out_path).write_bytes(b'TAMPERED_JAR_BYTES\\n')\n"
                "    raise SystemExit(0)\n"
                "if mode == 'fail':\n"
                "    Path(out_path).write_bytes(b'partial')\n"
                "    raise SystemExit(22)\n"
                "if mode == 'sleep':\n"
                "    Path(out_path).write_bytes(b'partial-in-progress')\n"
                "    Path(plan['ready_file']).write_text(out_path, encoding='utf-8')\n"
                "    time.sleep(30)\n"
                "    raise SystemExit(0)\n"
                "raise SystemExit(99)\n",
            )

        env: dict[str, str] = {
            "PATH": str(bin_dir),
            "TMPDIR": str(self.tmp_work),
        }
        if include_home:
            env["HOME"] = str(self.root / "home")
        if extra_env:
            env.update(extra_env)
        return env, java_log, curl_log

    def _run_script(
        self,
        env: dict[str, str],
        *args: str,
        cwd: Path | None = None,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [str(self.script_path), *args],
            cwd=cwd or self.repo,
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )

    @staticmethod
    def _read_jsonl(path: Path) -> list[dict[str, object]]:
        if not path.exists():
            return []
        return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]

    def _seed_valid_cache(self, name: str = "tla2tools-v1.7.4.jar") -> Path:
        jar = self.cache_dir / name
        jar.parent.mkdir(parents=True, exist_ok=True)
        jar.write_bytes(VALID_JAR_BYTES)
        return jar

    def test_valid_cached_run_enforces_deterministic_workers_and_clean_tree(self) -> None:
        cached_jar = self._seed_valid_cache()
        env, java_log, curl_log = self._build_env(
            extra_env={
                "TLA2TOOLS_CACHE": str(cached_jar),
                "TLC_WORKERS": "8",
                "TLA2TOOLS_JAR": str(self.root / "nonexistent-ignored.jar"),
            }
        )
        before_entries = sorted(p.relative_to(self.repo).as_posix() for p in self.repo.rglob("*"))

        result = self._run_script(env)
        self.assertEqual(result.returncode, 0, f"stdout={result.stdout}\nstderr={result.stderr}")
        self.assertIn("All TLA+ protocol verifications and contract-boundary counterexamples passed.", result.stdout)
        self.assertEqual(self._read_jsonl(curl_log), [])

        calls = self._read_jsonl(java_log)
        self.assertEqual(len(calls), len(EXPECTED_CONFIGS))
        seen_cfgs: list[str] = []
        meta_parents: set[Path] = set()
        seen_java_tmps: set[Path] = set()
        for call in calls:
            args = call["args"]
            assert isinstance(args, list)
            self.assertNotIn("-deadlock", args)
            self.assertIn("-cleanup", args)
            workers_idx = args.index("-workers")
            self.assertEqual(args[workers_idx + 1], "1")
            fp_idx = args.index("-fp")
            self.assertEqual(args[fp_idx + 1], "0")
            seed_idx = args.index("-seed")
            self.assertEqual(args[seed_idx + 1], "1")
            cp_idx = args.index("-cp")
            self.assertEqual(args[cp_idx + 1], str(cached_jar))
            cfg_idx = args.index("-config")
            seen_cfgs.append(Path(args[cfg_idx + 1]).name)
            meta_idx = args.index("-metadir")
            meta_dir = Path(args[meta_idx + 1])
            meta_parents.add(meta_dir.parent)
            java_tmp_str = str(call["java_tmp"])
            self.assertTrue(java_tmp_str, "java must be invoked with -Djava.io.tmpdir=<isolated-dir>")
            self.assertTrue(call["java_tmp_before_main"], "-Djava.io.tmpdir must precede tlc2.TLC")
            self.assertTrue(call["java_tmp_is_real_dir"], f"isolated java.io.tmpdir must exist before java runs: {java_tmp_str}")
            java_tmp = Path(java_tmp_str)
            self.assertEqual(str(call["tmpdir_env"]), java_tmp_str)
            self.assertEqual(java_tmp.parent, meta_dir.parent)
            self.assertEqual(meta_dir.parent.parent.resolve(), self.tmp_work.resolve())
            self.assertNotEqual(java_tmp.resolve(), self.tmp_work.resolve())
            self.assertNotIn(java_tmp, seen_java_tmps)
            seen_java_tmps.add(java_tmp)
            self.assertEqual(Path(args[-1]).resolve(), (self.spec_dir / "RxDBReplicationProtocol.tla").resolve())

        self.assertEqual(seen_cfgs, EXPECTED_CONFIGS)
        self.assertEqual(len(seen_java_tmps), len(EXPECTED_CONFIGS))
        for java_tmp in seen_java_tmps:
            self.assertFalse(java_tmp.exists(), f"isolated java.io.tmpdir was not cleaned up: {java_tmp}")
        for meta_parent in meta_parents:
            self.assertFalse(meta_parent.exists(), f"TMP_META_ROOT was not cleaned up: {meta_parent}")
        self.assertEqual(list(self.tmp_work.iterdir()), [])

        after_entries = sorted(p.relative_to(self.repo).as_posix() for p in self.repo.rglob("*"))
        self.assertEqual(before_entries, after_entries)
        self.assertFalse((self.repo / "states").exists())
        self.assertFalse((self.spec_dir / "states").exists())

    def test_cache_resolution_without_home_and_invalid_cache_paths(self) -> None:
        cached_jar = self._seed_valid_cache()
        env_no_home, java_log, _ = self._build_env(
            include_home=False,
            extra_env={"TLA2TOOLS_CACHE": str(cached_jar)},
        )
        ok_res = self._run_script(env_no_home)
        self.assertEqual(ok_res.returncode, 0, ok_res.stderr)
        self.assertEqual(len(self._read_jsonl(java_log)), len(EXPECTED_CONFIGS))

        env_no_vars, java_log_none, _ = self._build_env(include_home=False)
        missing_vars = self._run_script(env_no_vars)
        self.assertNotEqual(missing_vars.returncode, 0)
        self.assertIn("TLA2TOOLS_CACHE, XDG_CACHE_HOME, or HOME must be set", missing_vars.stderr)
        self.assertNotIn("unbound variable", missing_vars.stderr)
        self.assertEqual(self._read_jsonl(java_log_none), [])

        xdg_root = self.root / "xdg"
        xdg_jar = xdg_root / "rxdbdotnet" / "tla2tools-v1.7.4.jar"
        xdg_jar.parent.mkdir(parents=True, exist_ok=True)
        xdg_jar.write_bytes(VALID_JAR_BYTES)
        env_xdg, java_log_xdg, _ = self._build_env(
            include_home=False,
            extra_env={"XDG_CACHE_HOME": str(xdg_root)},
        )
        xdg_res = self._run_script(env_xdg)
        self.assertEqual(xdg_res.returncode, 0, xdg_res.stderr)
        self.assertEqual(len(self._read_jsonl(java_log_xdg)), len(EXPECTED_CONFIGS))

        home_root = self.root / "home-cache"
        home_jar = home_root / ".cache" / "rxdbdotnet" / "tla2tools-v1.7.4.jar"
        home_jar.parent.mkdir(parents=True, exist_ok=True)
        home_jar.write_bytes(VALID_JAR_BYTES)
        for home_value in (str(home_root), f"{home_root}/"):
            with self.subTest(home_value=home_value):
                env_home, java_log_home, curl_log_home = self._build_env(
                    include_home=False,
                    extra_env={"HOME": home_value},
                )
                home_res = self._run_script(env_home)
                self.assertEqual(home_res.returncode, 0, home_res.stderr)
                self.assertEqual(len(self._read_jsonl(java_log_home)), len(EXPECTED_CONFIGS))
                self.assertEqual(self._read_jsonl(curl_log_home), [])

        dir_cache = self.root / "cache_is_dir"
        dir_cache.mkdir()
        env_dir, java_log_dir, curl_log_dir = self._build_env(
            extra_env={"TLA2TOOLS_CACHE": str(dir_cache)},
        )
        dir_res = self._run_script(env_dir)
        self.assertNotEqual(dir_res.returncode, 0)
        self.assertIn("not a regular file", dir_res.stderr)
        self.assertEqual(self._read_jsonl(java_log_dir), [])
        self.assertEqual(self._read_jsonl(curl_log_dir), [])

        # Symlinked TLA2TOOLS_CACHE (valid or broken), whitespace-only, or trailing slash must fail closed.
        valid_symlink = self.root / "cache-link.jar"
        os.symlink(cached_jar, valid_symlink)
        broken_symlink = self.root / "broken-cache-link.jar"
        os.symlink(self.root / "missing-target.jar", broken_symlink)
        for label, bad_cache, expected_err in (
            ("valid_symlink", str(valid_symlink), "not a regular file"),
            ("broken_symlink", str(broken_symlink), "not a regular file"),
            ("whitespace_only", "   ", "non-empty regular file path"),
            ("trailing_slash", f"{self.root / 'new-cache-dir'}/", "non-empty regular file path"),
        ):
            with self.subTest(bad_cache=label):
                env_bad, java_log_bad, curl_log_bad = self._build_env(
                    extra_env={"TLA2TOOLS_CACHE": bad_cache},
                )
                bad_res = self._run_script(env_bad)
                self.assertNotEqual(bad_res.returncode, 0, f"{label}: expected failure")
                self.assertIn(expected_err, bad_res.stderr, label)
                self.assertEqual(self._read_jsonl(java_log_bad), [], label)
                self.assertEqual(self._read_jsonl(curl_log_bad), [], label)

        for label, include_home_flag, extra in (
            ("whitespace_xdg_no_home", False, {"XDG_CACHE_HOME": "   "}),
            ("whitespace_xdg_with_home", True, {"XDG_CACHE_HOME": "   "}),
            ("whitespace_home_single_space", False, {"HOME": " "}),
            ("whitespace_home_spaces", False, {"HOME": "   "}),
        ):
            with self.subTest(bad_cache_root=label):
                env_ws, java_log_ws, curl_log_ws = self._build_env(
                    include_home=include_home_flag,
                    extra_env=extra,
                )
                ws_res = self._run_script(env_ws)
                self.assertNotEqual(ws_res.returncode, 0, label)
                self.assertIn("cache directory must not be empty or whitespace", ws_res.stderr, label)
                self.assertEqual(self._read_jsonl(java_log_ws), [], label)
                self.assertEqual(self._read_jsonl(curl_log_ws), [], label)
                self.assertFalse((self.repo / " ").exists(), label)
                self.assertFalse((self.repo / "   ").exists(), label)

        # Unexpected CLI arguments must fail closed before invoking java or curl.
        for bad_arg in ("--help", "Protocol.cfg"):
            with self.subTest(bad_arg=bad_arg):
                env_arg, java_log_arg, curl_log_arg = self._build_env(
                    extra_env={"TLA2TOOLS_CACHE": str(cached_jar)},
                )
                arg_res = self._run_script(env_arg, bad_arg)
                self.assertEqual(arg_res.returncode, 2, arg_res.stderr)
                self.assertIn("does not accept", arg_res.stderr)
                self.assertEqual(self._read_jsonl(java_log_arg), [])
                self.assertEqual(self._read_jsonl(curl_log_arg), [])

    def test_download_uses_portable_trailing_x_mktemp_and_cleans_up_on_failure(self) -> None:
        download_dir = self.root / "nested-cache" / "sub"
        target_jar = download_dir / "tla2tools-v1.7.4.jar"
        env, java_log, curl_log = self._build_env(
            curl_plan={"mode": "valid"},
            extra_env={"TLA2TOOLS_CACHE": str(target_jar)},
        )
        ok_res = self._run_script(env)
        self.assertEqual(ok_res.returncode, 0, ok_res.stderr)
        self.assertTrue(target_jar.is_file())
        self.assertEqual(len(self._read_jsonl(java_log)), len(EXPECTED_CONFIGS))

        curl_calls = self._read_jsonl(curl_log)
        self.assertEqual(len(curl_calls), 1)
        out_path = Path(str(curl_calls[0]["out_path"]))
        self.assertEqual(out_path.parent.resolve(), download_dir.resolve())
        self.assertTrue(out_path.name.startswith("tla2tools.jar."), out_path.name)
        self.assertNotIn("XXXXXX", out_path.name)
        self.assertEqual([p.name for p in download_dir.iterdir()], [target_jar.name])

        fail_dir = self.root / "fail-cache"
        fail_target = fail_dir / "tla2tools-v1.7.4.jar"
        env_fail, java_log_fail, _ = self._build_env(
            curl_plan={"mode": "fail"},
            extra_env={"TLA2TOOLS_CACHE": str(fail_target)},
        )
        fail_res = self._run_script(env_fail)
        self.assertNotEqual(fail_res.returncode, 0)
        self.assertIn("failed to download", fail_res.stderr)
        self.assertEqual(list(fail_dir.iterdir()), [])
        self.assertEqual(self._read_jsonl(java_log_fail), [])

    def test_interrupted_download_cleans_up_temp_jar_on_sigterm(self) -> None:
        sig_dir = self.root / "sigterm-cache"
        target_jar = sig_dir / "tla2tools-v1.7.4.jar"
        ready_file = self.root / "curl_ready.txt"
        env, java_log, _ = self._build_env(
            curl_plan={"mode": "sleep", "ready_file": str(ready_file)},
            extra_env={"TLA2TOOLS_CACHE": str(target_jar)},
        )
        proc = subprocess.Popen(
            [str(self.script_path)],
            cwd=self.repo,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            deadline = time.monotonic() + 10.0
            while not ready_file.exists():
                if proc.poll() is not None:
                    out, err = proc.communicate(timeout=2)
                    self.fail(f"check_tla.sh exited prematurely: rc={proc.returncode} out={out} err={err}")
                if time.monotonic() > deadline:
                    self.fail("Timed out waiting for fake curl to start")
                time.sleep(0.05)

            tmp_jar = Path(ready_file.read_text(encoding="utf-8").strip())
            self.assertTrue(tmp_jar.exists())
            self.assertTrue(tmp_jar.name.startswith("tla2tools.jar."), tmp_jar.name)
            self.assertNotIn("XXXXXX", tmp_jar.name)

            proc.send_signal(signal.SIGTERM)
            proc.communicate(timeout=10)
            self.assertNotEqual(proc.returncode, 0)
            self.assertFalse(tmp_jar.exists(), f"Temp jar left behind after SIGTERM: {tmp_jar}")
            self.assertEqual(list(sig_dir.iterdir()), [])
            self.assertEqual(self._read_jsonl(java_log), [])
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)

    def test_sha256_mismatch_fails_closed_with_real_hash_tools(self) -> None:
        hash_modes: list[str] = []
        if shutil.which("sha256sum") is not None:
            hash_modes.append("real_sha256sum")
        if shutil.which("shasum") is not None:
            hash_modes.append("real_shasum")
        self.assertTrue(hash_modes, "Host must provide sha256sum or shasum")

        for mode in hash_modes:
            with self.subTest(hash_mode=mode, case="corrupted_cache"):
                bad_jar = self.root / f"bad-cache-{mode}.jar"
                bad_jar.write_bytes(b"corrupted cached jar bytes\n")
                env, java_log, curl_log = self._build_env(
                    hash_mode=mode,
                    extra_env={"TLA2TOOLS_CACHE": str(bad_jar)},
                )
                res = self._run_script(env)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn("SHA-256 mismatch", res.stderr)
                self.assertFalse(bad_jar.exists(), "Corrupted cached jar should be removed")
                self.assertEqual(self._read_jsonl(java_log), [])
                self.assertEqual(self._read_jsonl(curl_log), [])

            with self.subTest(hash_mode=mode, case="tampered_download"):
                dl_dir = self.root / f"tampered-dl-{mode}"
                dl_target = dl_dir / "tla2tools-v1.7.4.jar"
                env, java_log, _ = self._build_env(
                    hash_mode=mode,
                    curl_plan={"mode": "tampered"},
                    extra_env={"TLA2TOOLS_CACHE": str(dl_target)},
                )
                res = self._run_script(env)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn("SHA-256 mismatch", res.stderr)
                self.assertFalse(dl_target.exists())
                self.assertEqual(list(dl_dir.iterdir()), [])
                self.assertEqual(self._read_jsonl(java_log), [])

        # Missing both sha256sum and shasum must fail closed without deleting an existing cached jar.
        existing_jar = self._seed_valid_cache("preserve-me.jar")
        env_no_hash, java_log_no_hash, _ = self._build_env(
            hash_mode="none",
            extra_env={"TLA2TOOLS_CACHE": str(existing_jar)},
        )
        no_hash_res = self._run_script(env_no_hash)
        self.assertNotEqual(no_hash_res.returncode, 0)
        self.assertIn("neither sha256sum nor shasum is available", no_hash_res.stderr)
        self.assertTrue(existing_jar.exists(), "Missing hash tool must not delete cached jar")
        self.assertEqual(self._read_jsonl(java_log_no_hash), [])

    def test_missing_tools_and_missing_files_fail_closed(self) -> None:
        cached_jar = self._seed_valid_cache()

        env_no_java, _, _ = self._build_env(
            include_java=False,
            extra_env={"TLA2TOOLS_CACHE": str(cached_jar)},
        )
        no_java = self._run_script(env_no_java)
        self.assertNotEqual(no_java.returncode, 0)
        self.assertIn("java (JDK 17+) is required", no_java.stderr)

        env_no_curl, java_log_no_curl, _ = self._build_env(
            include_curl=False,
            extra_env={"TLA2TOOLS_CACHE": str(self.root / "missing-jar.jar")},
        )
        no_curl = self._run_script(env_no_curl)
        self.assertNotEqual(no_curl.returncode, 0)
        self.assertIn("curl is required", no_curl.stderr)
        self.assertEqual(self._read_jsonl(java_log_no_curl), [])

        spec_file = self.spec_dir / "RxDBReplicationProtocol.tla"
        spec_backup = spec_file.read_text(encoding="utf-8")
        spec_file.unlink()
        try:
            env, java_log, _ = self._build_env(extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
            res = self._run_script(env)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("TLA+ specification not found", res.stderr)
            self.assertEqual(self._read_jsonl(java_log), [])
        finally:
            spec_file.write_text(spec_backup, encoding="utf-8")

        for cfg_name in ("Protocol.cfg", "FindingConflictLeak.cfg", "FindingTruncatedCheckpoint.cfg"):
            cfg_file = self.spec_dir / cfg_name
            cfg_backup = cfg_file.read_text(encoding="utf-8")
            cfg_file.unlink()
            try:
                env, _, _ = self._build_env(extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                res = self._run_script(env)
                self.assertNotEqual(res.returncode, 0, cfg_name)
                self.assertIn("TLC configuration not found", res.stderr)
                self.assertIn(cfg_name, res.stderr)
            finally:
                cfg_file.write_text(cfg_backup, encoding="utf-8")

    def test_protocol_cfg_guards_fail_closed(self) -> None:
        cached_jar = self._seed_valid_cache()
        protocol_cfg = self.spec_dir / "Protocol.cfg"
        original_cfg = protocol_cfg.read_text(encoding="utf-8")

        # TLC output and exit code failures.
        for label, entry in (
            ("nonzero_deadlock_rc", {"rc": 11, "stdout": "Error: Deadlock reached.\n"}),
            ("nonzero_invariant_rc", {"rc": 12, "stdout": "Error: Invariant TypeOK is violated.\n"}),
            ("missing_success_line", {"rc": 0, "stdout": "TLC2 Version 2.19\nFinished in 00s\n"}),
            (
                "trailing_junk_on_success_line",
                {"rc": 0, "stdout": "Model checking completed. No error has been found. (ignored)\n"},
            ),
        ):
            with self.subTest(case=label):
                plan = dict(DEFAULT_JAVA_PLAN)
                plan["Protocol.cfg"] = entry
                env, _, _ = self._build_env(
                    java_plan=plan,
                    extra_env={"TLA2TOOLS_CACHE": str(cached_jar)},
                )
                res = self._run_script(env)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn("Protocol.cfg failed TLC verification", res.stderr)

        # Config-level deadlock mutations must all fail closed before invoking java.
        deadlock_mutations = [
            ("explicit_false", original_cfg.replace("CHECK_DEADLOCK TRUE", "CHECK_DEADLOCK FALSE")),
            ("second_directive_false", original_cfg + "\nCHECK_DEADLOCK FALSE\n"),
            ("multiline_false", original_cfg.replace("CHECK_DEADLOCK TRUE", "CHECK_DEADLOCK\n    FALSE")),
            (
                "block_comment_false",
                original_cfg.replace("CHECK_DEADLOCK TRUE", "CHECK_DEADLOCK (* comment *) FALSE"),
            ),
            ("omitted_directive", original_cfg.replace("CHECK_DEADLOCK TRUE", "")),
            ("line_commented_directive", original_cfg.replace("CHECK_DEADLOCK TRUE", "\\* CHECK_DEADLOCK TRUE")),
            (
                "block_commented_directive",
                original_cfg.replace("CHECK_DEADLOCK TRUE", "(* CHECK_DEADLOCK TRUE *)"),
            ),
            ("unterminated_block_comment", original_cfg + "\n(* unterminated\n"),
            (
                "delimiter_adjacent_false",
                original_cfg.replace("CHECK_DEADLOCK TRUE", "").replace(
                    "DocIds                      = {1, 2, 3}",
                    "DocIds                      = {1, 2, 3}CHECK_DEADLOCK FALSE",
                ),
            ),
            (
                "form_feed_false",
                original_cfg.replace("CHECK_DEADLOCK TRUE", "CHECK_DEADLOCK\fFALSE"),
            ),
        ]
        try:
            for label, mutated_cfg in deadlock_mutations:
                with self.subTest(deadlock_mutation=label):
                    protocol_cfg.write_text(mutated_cfg, encoding="utf-8")
                    env, java_log, _ = self._build_env(extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                    res = self._run_script(env)
                    self.assertNotEqual(res.returncode, 0, label)
                    self.assertEqual(self._read_jsonl(java_log), [], f"{label} should fail before invoking java")
        finally:
            protocol_cfg.write_text(original_cfg, encoding="utf-8")

    def test_invariant_finding_guards_fail_closed(self) -> None:
        cached_jar = self._seed_valid_cache()
        cases = [
            ("FindingConflictLeak.cfg", "NoUnauthorizedDisclosure"),
            ("FindingPartialBatch.cfg", "NoPartialBatchWrite"),
            ("FindingTOCTOU.cfg", "NoLostCommittedUpdate"),
            ("FindingCommitOrder.cfg", "NoSkippedDocumentAcrossTies"),
        ]

        for cfg_name, expected_inv in cases:
            with self.subTest(cfg=cfg_name, case="wrong_rc_zero"):
                plan = dict(DEFAULT_JAVA_PLAN)
                plan[cfg_name] = {
                    "rc": 0,
                    "stdout": f"Error: Invariant {expected_inv} is violated.\n",
                }
                env, _, _ = self._build_env(java_plan=plan, extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                res = self._run_script(env)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn("expected 12", res.stderr)

            with self.subTest(cfg=cfg_name, case="wrong_violated_invariant"):
                plan = dict(DEFAULT_JAVA_PLAN)
                plan[cfg_name] = {
                    "rc": 12,
                    "stdout": "Error: Invariant TypeOK is violated.\n",
                }
                env, _, _ = self._build_env(java_plan=plan, extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                res = self._run_script(env)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn(f"Error: Invariant {expected_inv} is violated.", res.stderr)

            with self.subTest(cfg=cfg_name, case="check_deadlock_false"):
                cfg_path = self.spec_dir / cfg_name
                original = cfg_path.read_text(encoding="utf-8")
                cfg_path.write_text(
                    original.replace("CHECK_DEADLOCK TRUE", "CHECK_DEADLOCK FALSE"),
                    encoding="utf-8",
                )
                try:
                    env, java_log, _ = self._build_env(extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                    res = self._run_script(env)
                    self.assertNotEqual(res.returncode, 0)
                    self.assertIn("CHECK_DEADLOCK FALSE", res.stderr)
                    called_cfgs = [
                        Path(call["args"][call["args"].index("-config") + 1]).name
                        for call in self._read_jsonl(java_log)
                    ]
                    self.assertNotIn(cfg_name, called_cfgs)
                finally:
                    cfg_path.write_text(original, encoding="utf-8")

    def test_liveness_finding_cfg_parser_and_output_guards(self) -> None:
        cached_jar = self._seed_valid_cache()
        cfg_path = self.spec_dir / "FindingTruncatedCheckpoint.cfg"
        original_cfg = cfg_path.read_text(encoding="utf-8")

        # Negative cfg mutations that must fail closed BEFORE TLC runs on FindingTruncatedCheckpoint.cfg.
        bad_cfgs = [
            (
                "singular_property_before_properties",
                original_cfg.replace("PROPERTIES\n", "PROPERTY OtherProp\nPROPERTIES\n"),
            ),
            (
                "singular_property_after_properties",
                original_cfg + "\nPROPERTY OtherProp\n",
            ),
            (
                "inline_extra_property",
                original_cfg.replace(
                    "PROPERTIES\n    EventualPullTermination",
                    "PROPERTIES EventualPullTermination OtherProp",
                ),
            ),
            (
                "multiline_extra_property",
                original_cfg + "\n    EventualClientConvergence\n",
            ),
            (
                "duplicate_property",
                original_cfg + "\nPROPERTY EventualPullTermination\n",
            ),
            (
                "wrong_single_property",
                original_cfg.replace("EventualPullTermination", "EventualClientConvergence"),
            ),
            (
                "no_properties_declared",
                original_cfg.replace("PROPERTIES\n    EventualPullTermination", ""),
            ),
            (
                "block_comment_separated_extra_property",
                original_cfg.replace(
                    "PROPERTIES\n    EventualPullTermination",
                    "PROPERTIES EventualPullTermination (* ok *) OtherProp",
                ),
            ),
            (
                "check_deadlock_false",
                original_cfg.replace("CHECK_DEADLOCK TRUE", "CHECK_DEADLOCK FALSE"),
            ),
            (
                "unterminated_string_literal",
                original_cfg.replace('"TruncatedMs"', '"TruncatedMs'),
            ),
            (
                "delimiter_adjacent_property",
                original_cfg.replace(
                    "DocIds                      = {1, 2, 3}",
                    "DocIds                      = {1, 2, 3}PROPERTY OtherProp",
                ),
            ),
            (
                "form_feed_extra_property",
                original_cfg.replace(
                    "PROPERTIES\n    EventualPullTermination",
                    "PROPERTIES\fEventualPullTermination\fOtherProp",
                ),
            ),
            (
                "non_v174_keyword_does_not_terminate_properties",
                original_cfg + "\n    ALIAS\n    OtherProp\n",
            ),
        ]

        try:
            for label, mutated in bad_cfgs:
                with self.subTest(bad_cfg=label):
                    cfg_path.write_text(mutated, encoding="utf-8")
                    env, java_log, _ = self._build_env(extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                    res = self._run_script(env)
                    self.assertNotEqual(res.returncode, 0, label)
                    called_cfgs = [
                        Path(call["args"][call["args"].index("-config") + 1]).name
                        for call in self._read_jsonl(java_log)
                    ]
                    self.assertNotIn("FindingTruncatedCheckpoint.cfg", called_cfgs)

            # Valid TLC cfg variations that must be accepted without false refusal.
            valid_cfgs = [
                (
                    "trailing_line_comments",
                    original_cfg.replace(
                        "PROPERTIES\n    EventualPullTermination",
                        "PROPERTIES \\* liveness target\n    EventualPullTermination \\* expected",
                    ),
                ),
                (
                    "singular_property_directive",
                    original_cfg.replace(
                        "PROPERTIES\n    EventualPullTermination",
                        "PROPERTY EventualPullTermination",
                    ),
                ),
                (
                    "inline_properties_directive",
                    original_cfg.replace(
                        "PROPERTIES\n    EventualPullTermination",
                        "PROPERTIES EventualPullTermination",
                    ),
                ),
                (
                    "commented_out_other_properties",
                    original_cfg.replace(
                        "PROPERTIES\n",
                        "\\* PROPERTY OtherProp\n(* outer (* PROPERTY NestedOther *) *)\nPROPERTIES\n",
                    ),
                ),
            ]
            for label, variant in valid_cfgs:
                with self.subTest(valid_cfg=label):
                    cfg_path.write_text(variant, encoding="utf-8")
                    env, _, _ = self._build_env(extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                    res = self._run_script(env)
                    self.assertEqual(res.returncode, 0, f"{label}: {res.stderr}")
        finally:
            cfg_path.write_text(original_cfg, encoding="utf-8")

        # Negative TLC output guards on FindingTruncatedCheckpoint.cfg (including any Stuttering trace).
        bad_outputs = [
            (
                "stuttering_after_client_pull",
                {
                    "rc": 13,
                    "stdout": (
                        "Error: Temporal properties were violated.\n"
                        "State 1: <Initial predicate>\n"
                        "State 17: <ClientPull line 365, col 5 to line 397, col 65 of module RxDBReplicationProtocol>\n"
                        "State 18: Stuttering\n"
                    ),
                },
                "did not produce expected ClientPull cycle",
            ),
            (
                "stuttering_after_deliver_subscription",
                {
                    "rc": 13,
                    "stdout": (
                        "Error: Temporal properties were violated.\n"
                        "State 1: <Initial predicate>\n"
                        "State 17: <DeliverSubscription line 603, col 5 to line 619, col 76 of module RxDBReplicationProtocol>\n"
                        "State 18: Stuttering\n"
                    ),
                },
                "did not produce expected ClientPull cycle",
            ),
            (
                "wrong_rc_invariant_12",
                {
                    "rc": 12,
                    "stdout": (
                        "Error: Temporal properties were violated.\n"
                        "Back to state 7: <ClientPull line 352>\n"
                    ),
                },
                "expected 13",
            ),
            (
                "missing_temporal_error_line",
                {
                    "rc": 13,
                    "stdout": "Back to state 7: <ClientPull line 352>\n",
                },
                "did not report a temporal property violation",
            ),
            (
                "wrong_action_cycle",
                {
                    "rc": 13,
                    "stdout": (
                        "Error: Temporal properties were violated.\n"
                        "Back to state 7: <WriterPushStart line 461>\n"
                    ),
                },
                "did not produce expected ClientPull cycle",
            ),
            (
                "wrong_action_before_stuttering",
                {
                    "rc": 13,
                    "stdout": (
                        "Error: Temporal properties were violated.\n"
                        "State 2: <ClientPull line 365>\n"
                        "State 3: <WriterPushStart line 474>\n"
                        "State 4: Stuttering\n"
                    ),
                },
                "did not produce expected ClientPull cycle",
            ),
            (
                "initial_predicate_stuttering",
                {
                    "rc": 13,
                    "stdout": (
                        "Error: Temporal properties were violated.\n"
                        "State 1: <Initial predicate>\n"
                        "State 2: Stuttering\n"
                    ),
                },
                "did not produce expected ClientPull cycle",
            ),
            (
                "stuttering_cycle",
                {
                    "rc": 13,
                    "stdout": (
                        "Error: Temporal properties were violated.\n"
                        "Back to state 7: <Stuttering>\n"
                    ),
                },
                "did not produce expected ClientPull cycle",
            ),
        ]
        for label, entry, expected_err in bad_outputs:
            with self.subTest(bad_output=label):
                plan = dict(DEFAULT_JAVA_PLAN)
                plan["FindingTruncatedCheckpoint.cfg"] = entry
                env, _, _ = self._build_env(java_plan=plan, extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
                res = self._run_script(env)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn(expected_err, res.stderr)

    def test_failed_java_tmpdir_creation_fails_closed_without_invoking_java(self) -> None:
        cached_jar = self._seed_valid_cache()
        env, java_log, _ = self._build_env(extra_env={"TLA2TOOLS_CACHE": str(cached_jar)})
        bin_dir = Path(env["PATH"])
        real_mkdir = shutil.which("mkdir")
        self.assertIsNotNone(real_mkdir)
        mkdir_path = bin_dir / "mkdir"
        mkdir_path.unlink()
        _write_python_shim(
            bin_dir,
            "mkdir",
            "import os, sys\n"
            f"REAL_MKDIR = {str(real_mkdir)!r}\n"
            "if any(arg.endswith('-tmp') for arg in sys.argv[1:]):\n"
            "    sys.stderr.write('simulated mkdir failure\\n')\n"
            "    raise SystemExit(1)\n"
            "os.execv(REAL_MKDIR, [REAL_MKDIR, *sys.argv[1:]])\n",
        )

        res = self._run_script(env)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn(f"failed to create isolated Java temp directory {self.tmp_work}/check_tla.", res.stderr)
        self.assertEqual(self._read_jsonl(java_log), [])
        self.assertEqual(list(self.tmp_work.iterdir()), [])


if __name__ == "__main__":
    unittest.main()

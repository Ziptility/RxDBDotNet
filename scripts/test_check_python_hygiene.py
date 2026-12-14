#!/usr/bin/env python3
"""Subprocess positive and deliberate-break negative tests for scripts/check-python-hygiene.py."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
CHECKER_PATH = Path(__file__).with_name("check-python-hygiene.py")
STRIPPED_GIT_ENV_VARS = frozenset(
    {
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_INDEX_FILE",
        "GIT_COMMON_DIR",
        "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES",
        "GIT_CONFIG",
        "GIT_CONFIG_PARAMETERS",
        "GIT_CONFIG_COUNT",
        "GIT_PREFIX",
        "GIT_NAMESPACE",
        "GIT_CEILING_DIRECTORIES",
    }
)


def _isolated_env() -> dict[str, str]:
    env = {
        key: value
        for key, value in os.environ.items()
        if key not in STRIPPED_GIT_ENV_VARS
        and not key.startswith(("GIT_CONFIG_KEY_", "GIT_CONFIG_VALUE_"))
    }
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    env["GIT_CONFIG_GLOBAL"] = os.devnull
    return env


class CheckPythonHygieneTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmpdir.cleanup)
        self.repo = Path(self._tmpdir.name)
        self._seed_realistic_clean_repo()

    def _seed_realistic_clean_repo(self) -> None:
        files = {
            "README.md": "# RxDBDotNet\n",
            "CODE_OF_CONDUCT.md": "# Code of Conduct\n",
            "SECURITY.md": "# Security Policy\n",
            ".github/workflows/ci.yml": "name: CI\n",
            "scripts/check_tla.sh": "#!/usr/bin/env bash\nset -euo pipefail\n",
            "scripts/clean_helper.py": textwrap.dedent(
                """\
                from __future__ import annotations

                import importlib.util
                import random
                import sys
                from pathlib import Path
                from random import Random


                def seeded_sample(seed: int) -> int:
                    rng = random.Random(seed)
                    alt = Random(seed + 1)
                    return rng.randint(1, 10) + alt.choice([1, 2])


                def load_module_safely(name: str, path: Path):
                    spec = importlib.util.spec_from_file_location(name, path)
                    assert spec is not None and spec.loader is not None
                    mod = importlib.util.module_from_spec(spec)
                    sys.modules[spec.name] = mod
                    try:
                        spec.loader.exec_module(mod)
                    except Exception:
                        sys.modules.pop(spec.name, None)
                        raise
                    return mod


                def load_module_chained(name: str, path: Path):
                    spec = importlib.util.spec_from_file_location(name, path)
                    assert spec is not None and spec.loader is not None
                    sys.modules[name] = mod = importlib.util.module_from_spec(spec)
                    spec.loader.exec_module(mod)
                    return mod


                def load_module_setdefault(name: str, path: Path):
                    spec = importlib.util.spec_from_file_location(name, path)
                    assert spec is not None and spec.loader is not None
                    mod = importlib.util.module_from_spec(spec)
                    sys.modules.setdefault(name, mod)
                    spec.loader.exec_module(mod)
                    return mod


                def load_module_update(name: str, path: Path):
                    spec = importlib.util.spec_from_file_location(name, path)
                    assert spec is not None and spec.loader is not None
                    mod = importlib.util.module_from_spec(spec)
                    sys.modules.update({name: mod})
                    spec.loader.exec_module(mod)
                    return mod


                def doc_strings_with_examples() -> str:
                    return "assert (a, b); self.assertEqual(x, x); random.randint(1, 2)"


                def unreachable_branch(flag: bool) -> int:
                    if flag:
                        return 1
                    assert False, "unreachable"
                """
            ),
            "scripts/test_clean_example.py": textwrap.dedent(
                """\
                import unittest


                def next_token() -> int:
                    return 42


                class CleanExampleTests(unittest.TestCase):
                    def test_valid_assertions(self) -> None:
                        actual = 1 + 1
                        expected = 2
                        self.assertEqual(actual, expected)
                        self.assertEqual(next_token(), next_token())
                        self.assertTrue(actual > 0)
                        self.assertFalse(actual < 0)
                        with self.assertRaises(AssertionError):
                            raise AssertionError("expected")

                    def test_reraising_assertion_error_before_broad_catch(self) -> None:
                        val = 3
                        try:
                            assert val == 3
                        except AssertionError:
                            raise
                        except Exception:
                            pass
                """
            ),
        }
        for rel_path, content in files.items():
            target = self.repo / rel_path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content, encoding="utf-8")

    def _write_script(self, relative_path: str, content: str | bytes) -> Path:
        target = self.repo / relative_path
        target.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(content, bytes):
            target.write_bytes(content)
        else:
            target.write_text(textwrap.dedent(content), encoding="utf-8")
        return target

    def _run_checker(
        self,
        *args: str,
        cwd: Path | None = None,
        use_repo_root: bool = True,
        timeout: float = 15.0,
    ) -> subprocess.CompletedProcess[str]:
        cmd = [sys.executable, "-B", str(CHECKER_PATH)]
        if use_repo_root:
            cmd.extend(["--repo-root", str(self.repo)])
        cmd.extend(args)
        return subprocess.run(
            cmd,
            cwd=cwd or self.repo,
            env=_isolated_env(),
            capture_output=True,
            text=True,
            check=False,
            timeout=timeout,
        )

    def test_live_repository_passes_from_root_and_subdirectory(self) -> None:
        root_res = subprocess.run(
            [sys.executable, "-B", str(CHECKER_PATH)],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(root_res.returncode, 0, root_res.stderr)
        self.assertEqual(root_res.stderr, "")
        self.assertIn("OK: checked ", root_res.stdout)
        self.assertIn("0 hygiene violations", root_res.stdout)

        sub_res = subprocess.run(
            [sys.executable, "-B", str(CHECKER_PATH)],
            cwd=REPO_ROOT / "scripts",
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(sub_res.returncode, 0, sub_res.stderr)
        self.assertIn("OK: checked ", sub_res.stdout)

    def test_clean_realistic_fixture_passes_without_writing_pycache(self) -> None:
        # Pre-existing real __pycache__ with .pyc must not break scanning.
        pycache = self.repo / "scripts" / "__pycache__"
        pycache.mkdir()
        (pycache / "clean_helper.cpython-312.pyc").write_bytes(b"\x00\x01")

        res = self._run_checker()
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("OK: checked 2 Python script(s) under scripts/ with 0 hygiene violations.", res.stdout)
        self.assertEqual(res.stderr, "")
        self.assertEqual(sorted(p.name for p in pycache.iterdir()), ["clean_helper.cpython-312.pyc"])

    def test_help_flag_exits_zero(self) -> None:
        for flag in ("-h", "--help"):
            with self.subTest(flag=flag):
                res = self._run_checker(flag, use_repo_root=False)
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertIn("Usage: check-python-hygiene.py", res.stdout)

    def test_syntax_errors_and_invalid_encoding_rejected_without_pycache_pollution(self) -> None:
        cases: tuple[tuple[str, str | bytes], ...] = (
            ("invalid python syntax", "def broken(:\n    pass\n"),
            ("invalid utf8 bytes", b"\xff\xfe\x00invalid"),
        )
        for label, payload in cases:
            with self.subTest(case=label):
                bad = self._write_script("scripts/bad_syntax.py", payload)
                try:
                    res = self._run_checker()
                    self.assertEqual(res.returncode, 1, f"stdout={res.stdout}\nstderr={res.stderr}")
                    self.assertIn("syntax-error scripts/bad_syntax.py:", res.stderr)
                    self.assertNotIn("Traceback", res.stderr)
                    self.assertFalse((self.repo / "scripts" / "__pycache__").exists())
                finally:
                    bad.unlink(missing_ok=True)

    def test_vacuous_tuple_assertions_rejected(self) -> None:
        snippets = (
            ("two-element tuple", "def f(a, b):\n    assert (a, b)\n"),
            ("tuple with message", "def f(a, b):\n    assert (a == b, 'msg')\n"),
            ("single-element tuple", "def f(a):\n    assert (a,)\n"),
        )
        for label, code in snippets:
            with self.subTest(case=label):
                bad = self._write_script("scripts/bad_tuple_assert.py", code)
                try:
                    res = self._run_checker()
                    self.assertEqual(res.returncode, 1, res.stderr)
                    self.assertIn("vacuous-assert-tuple scripts/bad_tuple_assert.py:2", res.stderr)
                finally:
                    bad.unlink(missing_ok=True)

    def test_vacuous_constant_and_self_comparing_asserts_rejected(self) -> None:
        snippets = (
            ("assert True", "assert True\n"),
            ("assert 1", "assert 1\n"),
            ("assert non-empty string", "assert 'ok'\n"),
            ("assert non-empty list", "def f(x):\n    assert [x]\n"),
            ("assert non-empty dict", "def f(x):\n    assert {'k': x}\n"),
            ("assert non-empty f-string", "def f(x):\n    assert f'val={x}'\n"),
            ("assert not False", "assert not False\n"),
            ("assert x or True", "def f(x):\n    assert x or True\n"),
            ("assert lambda", "assert lambda: False\n"),
            ("assert x == x", "def f(x):\n    assert x == x\n"),
            ("assert obj.attr is obj.attr", "def f(obj):\n    assert obj.attr is obj.attr\n"),
        )
        for label, code in snippets:
            with self.subTest(case=label):
                bad = self._write_script("scripts/bad_const_assert.py", code)
                try:
                    res = self._run_checker()
                    self.assertEqual(res.returncode, 1, res.stderr)
                    self.assertIn("vacuous-assert-const scripts/bad_const_assert.py:", res.stderr)
                finally:
                    bad.unlink(missing_ok=True)

    def test_vacuous_unittest_assertions_rejected(self) -> None:
        snippets = (
            ("assertEqual(x, x)", "self.assertEqual(x, x)"),
            ("assertEqual keyword self-compare", "self.assertEqual(first=obj.val, second=obj.val)"),
            ("assertNotEqual(x, x)", "self.assertNotEqual(x, x)"),
            ("assertIs(x, x)", "self.assertIs(x, x)"),
            ("assertIsNot(x, x)", "self.assertIsNot(x, x)"),
            ("assertLess(x, x)", "self.assertLess(x, x)"),
            ("assertGreaterEqual(x, x)", "self.assertGreaterEqual(x, x)"),
            ("assertDictEqual(d, d)", "self.assertDictEqual(d, d)"),
            ("assertCountEqual(items, items)", "self.assertCountEqual(items, items)"),
            ("assertTrue(True)", "self.assertTrue(True)"),
            ("assertTrue non-empty string", "self.assertTrue('always')"),
            ("assertTrue(x == x)", "self.assertTrue(x == x)"),
            ("assertFalse(False)", "self.assertFalse(False)"),
            ("assertFalse(0)", "self.assertFalse(0)"),
            ("assertFalse('')", "self.assertFalse('')"),
            ("assertFalse(x != x)", "self.assertFalse(x != x)"),
            ("assertIsNone(None)", "self.assertIsNone(None)"),
            ("assertIsNotNone literal", "self.assertIsNotNone('literal')"),
            ("assertIn(x, [x])", "self.assertIn(x, [x])"),
            ("assertIn(x, x)", "self.assertIn(x, x)"),
            ("assertNotIn(x, [])", "self.assertNotIn(x, [])"),
        )
        for label, stmt in snippets:
            with self.subTest(case=label):
                code = f"def test_case(self, x, obj, d, items):\n    {stmt}\n"
                bad = self._write_script("scripts/bad_unittest.py", code)
                try:
                    res = self._run_checker()
                    self.assertEqual(res.returncode, 1, res.stderr)
                    self.assertIn("vacuous-unittest-assert scripts/bad_unittest.py:2", res.stderr)
                finally:
                    bad.unlink(missing_ok=True)

    def test_swallowed_assertion_errors_rejected(self) -> None:
        snippets = (
            (
                "direct except AssertionError pass",
                """\
                def f(check):
                    try:
                        check()
                    except AssertionError:
                        pass
                """,
            ),
            (
                "tuple except with AssertionError return",
                """\
                def f(check):
                    try:
                        check()
                    except (ValueError, AssertionError):
                        return False
                """,
            ),
            (
                "qualified builtins.AssertionError",
                """\
                import builtins
                def f(check):
                    try:
                        check()
                    except builtins.AssertionError:
                        print("ignored")
                """,
            ),
            (
                "conditional reraise still swallows on false branch",
                """\
                def f(check, flag):
                    try:
                        check()
                    except AssertionError:
                        if flag:
                            raise
                """,
            ),
            (
                "broad except Exception around assert",
                """\
                def f(x):
                    try:
                        assert x == 1
                    except Exception:
                        pass
                """,
            ),
            (
                "bare except around unittest assertEqual",
                """\
                def f(self, a, b):
                    try:
                        self.assertEqual(a, b)
                    except:
                        pass
                """,
            ),
            (
                "broad except BaseException around assert",
                """\
                def f(self, a, b):
                    try:
                        self.assertTrue(a)
                    except BaseException:
                        return None
                """,
            ),
            (
                "broad except Exception ordered before except AssertionError",
                """\
                def f(x):
                    try:
                        assert x == 1
                    except Exception:
                        pass
                    except AssertionError:
                        raise
                """,
            ),
        )
        for label, code in snippets:
            with self.subTest(case=label):
                bad = self._write_script("scripts/bad_swallow.py", code)
                try:
                    res = self._run_checker()
                    self.assertEqual(res.returncode, 1, res.stderr)
                    self.assertIn("swallowed-assertion-error scripts/bad_swallow.py:", res.stderr)
                finally:
                    bad.unlink(missing_ok=True)

    def test_unseeded_random_calls_rejected(self) -> None:
        snippets = (
            ("global random.randint", "import random\nx = random.randint(1, 10)\n"),
            ("aliased module random.choice", "import random as rng\nx = rng.choice([1, 2])\n"),
            ("from random import shuffle", "from random import shuffle\nshuffle([1, 2])\n"),
            ("aliased from-import", "from random import randint as ri\nx = ri(1, 5)\n"),
            ("random.Random() no seed", "import random\nrng = random.Random()\n"),
            ("random.Random(None)", "import random\nrng = random.Random(None)\n"),
            ("from random import Random unseeded", "from random import Random\nrng = Random(x=None)\n"),
            ("random.SystemRandom()", "import random\nrng = random.SystemRandom()\n"),
            ("random.seed() no arg", "import random\nrandom.seed()\n"),
            ("random.seed(None)", "import random\nrandom.seed(None)\n"),
            ("wildcard import", "from random import *\n"),
            ("rebound module alias", "import random\nr = random\nx = r.random()\n"),
            ("rebound function alias", "import random\npick = random.choice\nx = pick([1, 2])\n"),
        )
        for label, code in snippets:
            with self.subTest(case=label):
                bad = self._write_script("scripts/bad_random.py", code)
                try:
                    res = self._run_checker()
                    self.assertEqual(res.returncode, 1, res.stderr)
                    self.assertIn("unseeded-random scripts/bad_random.py:", res.stderr)
                finally:
                    bad.unlink(missing_ok=True)

    def test_importlib_missing_sys_modules_registration_rejected(self) -> None:
        snippets = (
            (
                "missing sys.modules registration",
                """\
                import importlib.util

                def load(path):
                    spec = importlib.util.spec_from_file_location("m", path)
                    mod = importlib.util.module_from_spec(spec)
                    spec.loader.exec_module(mod)
                    return mod
                """,
            ),
            (
                "sys.modules registered after exec_module",
                """\
                import importlib.util
                import sys

                def load(path):
                    spec = importlib.util.spec_from_file_location("m", path)
                    mod = importlib.util.module_from_spec(spec)
                    spec.loader.exec_module(mod)
                    sys.modules["m"] = mod
                    return mod
                """,
            ),
            (
                "aliased importlib.util import",
                """\
                import importlib.util as iu

                def load(path):
                    spec = iu.spec_from_file_location("m", path)
                    mod = iu.module_from_spec(spec)
                    spec.loader.exec_module(mod)
                """,
            ),
            (
                "from importlib.util import module_from_spec alias",
                """\
                from importlib.util import module_from_spec as mfs, spec_from_file_location

                def load(path):
                    spec = spec_from_file_location("m", path)
                    mod = mfs(spec)
                    spec.loader.exec_module(mod)
                """,
            ),
            (
                "inline module_from_spec passed directly to exec_module",
                """\
                import importlib.util

                def load(path):
                    spec = importlib.util.spec_from_file_location("m", path)
                    spec.loader.exec_module(importlib.util.module_from_spec(spec))
                """,
            ),
            (
                "conditional-only sys.modules registration before exec_module",
                """\
                import importlib.util
                import sys

                def load(path, flag):
                    spec = importlib.util.spec_from_file_location("m", path)
                    mod = importlib.util.module_from_spec(spec)
                    if flag:
                        sys.modules["m"] = mod
                    spec.loader.exec_module(mod)
                """,
            ),
            (
                "wrong variable registered in sys.modules",
                """\
                import importlib.util
                import sys

                def load(path, other):
                    spec = importlib.util.spec_from_file_location("m", path)
                    mod = importlib.util.module_from_spec(spec)
                    sys.modules["m"] = other
                    spec.loader.exec_module(mod)
                """,
            ),
            (
                "attribute target self.mod unregistered",
                """\
                import importlib.util

                class Loader:
                    def load(self, path):
                        spec = importlib.util.spec_from_file_location("m", path)
                        self.mod = importlib.util.module_from_spec(spec)
                        spec.loader.exec_module(self.mod)
                """,
            ),
            (
                "reassigned variable with second unregistered module_from_spec",
                """\
                import importlib.util
                import sys

                def load_two(p1, p2):
                    s1 = importlib.util.spec_from_file_location("m1", p1)
                    mod = importlib.util.module_from_spec(s1)
                    sys.modules["m1"] = mod
                    s1.loader.exec_module(mod)
                    s2 = importlib.util.spec_from_file_location("m2", p2)
                    mod = importlib.util.module_from_spec(s2)
                    s2.loader.exec_module(mod)
                """,
            ),
        )
        for label, code in snippets:
            with self.subTest(case=label):
                bad = self._write_script("scripts/bad_importlib.py", code)
                try:
                    res = self._run_checker()
                    self.assertEqual(res.returncode, 1, res.stderr)
                    self.assertIn("importlib-missing-sys-modules scripts/bad_importlib.py:", res.stderr)
                finally:
                    bad.unlink(missing_ok=True)

    def test_scope_boundary_negative_probe_catches_nested_unused_helper(self) -> None:
        nested = self._write_script(
            "scripts/nested/unused_helper.py",
            "def unused(a, b):\n    assert (a, b)\n",
        )
        try:
            res = self._run_checker()
            self.assertEqual(res.returncode, 1, res.stderr)
            self.assertIn("vacuous-assert-tuple scripts/nested/unused_helper.py:2", res.stderr)
        finally:
            nested.unlink(missing_ok=True)

    def test_cli_argument_boundary_rejections_fail_closed_exit_2(self) -> None:
        bad_argvs: tuple[tuple[str, list[str]], ...] = (
            ("unexpected positional arg", ["extra"]),
            ("unknown flag", ["--unknown"]),
            ("missing --repo-root value", ["--repo-root"]),
            ("duplicate --repo-root", ["--repo-root", str(self.repo), "--repo-root", str(self.repo)]),
            ("--help combined with extra arg", ["--help", "--repo-root", str(self.repo)]),
            ("empty --repo-root", ["--repo-root", ""]),
            ("whitespace --repo-root", ["--repo-root", "   "]),
            ("padded --repo-root", ["--repo-root", f" {self.repo} "]),
            ("traversal --repo-root", ["--repo-root", "../escape"]),
            ("empty path segment", ["--repo-root", f"{self.repo}//scripts"]),
            ("non-canonical dot segment", ["--repo-root", f"{self.repo}/./scripts"]),
            ("control char in arg", ["--repo-root", f"{self.repo}\n"]),
        )
        for label, argv in bad_argvs:
            with self.subTest(case=label):
                res = self._run_checker(*argv, use_repo_root=False)
                self.assertEqual(res.returncode, 2, f"stdout={res.stdout}\nstderr={res.stderr}")
                self.assertIn("python-hygiene-error:", res.stderr)
                self.assertNotIn("Traceback", res.stderr)

    def test_filesystem_boundary_rejections_fail_closed_exit_2(self) -> None:
        # 1. Nonexistent root
        res = self._run_checker("--repo-root", str(self.repo / "does-not-exist"), use_repo_root=False)
        self.assertEqual(res.returncode, 2, res.stderr)
        self.assertIn("python-hygiene-error:", res.stderr)

        # 2. Regular file as --repo-root
        plain_file = self.repo / "not_a_dir.txt"
        plain_file.write_text("hi\n", encoding="utf-8")
        res = self._run_checker("--repo-root", str(plain_file), use_repo_root=False)
        self.assertEqual(res.returncode, 2, res.stderr)

        # 3. Symlink directory as --repo-root
        root_link = Path(self._tmpdir.name) / "root_symlink"
        root_link.symlink_to(self.repo)
        res = self._run_checker("--repo-root", str(root_link), use_repo_root=False)
        self.assertEqual(res.returncode, 2, res.stderr)
        self.assertIn("symlink", res.stderr)

        # 4. Missing scripts/ directory
        with tempfile.TemporaryDirectory() as empty_repo:
            res = self._run_checker("--repo-root", empty_repo, use_repo_root=False)
            self.assertEqual(res.returncode, 2, res.stderr)

        # 5. Symlink scripts/ directory
        with tempfile.TemporaryDirectory() as sym_repo:
            sym_root = Path(sym_repo)
            (sym_root / "scripts").symlink_to(self.repo / "scripts")
            res = self._run_checker("--repo-root", sym_repo, use_repo_root=False)
            self.assertEqual(res.returncode, 2, res.stderr)
            self.assertIn("symlink", res.stderr)

        # 6. Empty scripts/ directory (0 .py files -> fail closed)
        with tempfile.TemporaryDirectory() as no_py_repo:
            scripts_dir = Path(no_py_repo) / "scripts"
            scripts_dir.mkdir()
            (scripts_dir / "README.txt").write_text("no python here\n", encoding="utf-8")
            res = self._run_checker("--repo-root", no_py_repo, use_repo_root=False)
            self.assertEqual(res.returncode, 2, res.stderr)
            self.assertIn("no Python scripts found", res.stderr)

        # 7. Symlink .py file inside scripts/
        link_py = self.repo / "scripts" / "linked.py"
        link_py.symlink_to(self.repo / "scripts" / "clean_helper.py")
        try:
            res = self._run_checker()
            self.assertEqual(res.returncode, 2, res.stderr)
            self.assertIn("symlink", res.stderr)
        finally:
            link_py.unlink(missing_ok=True)

        # 8. Broken symlink inside scripts/
        broken_link = self.repo / "scripts" / "broken.py"
        broken_link.symlink_to(self.repo / "scripts" / "missing_target.py")
        try:
            res = self._run_checker()
            self.assertEqual(res.returncode, 2, res.stderr)
            self.assertIn("symlink", res.stderr)
        finally:
            broken_link.unlink(missing_ok=True)

        # 9. Directory named *.py inside scripts/
        dir_py = self.repo / "scripts" / "dir_as_file.py"
        dir_py.mkdir()
        try:
            res = self._run_checker()
            self.assertEqual(res.returncode, 2, res.stderr)
            self.assertIn("non-regular file", res.stderr)
        finally:
            dir_py.rmdir()

        # 10. Non-regular FIFO named *.py inside scripts/
        if hasattr(os, "mkfifo"):
            fifo_py = self.repo / "scripts" / "pipe.py"
            os.mkfifo(fifo_py)
            try:
                res = self._run_checker()
                self.assertEqual(res.returncode, 2, res.stderr)
                self.assertIn("non-regular file", res.stderr)
            finally:
                fifo_py.unlink(missing_ok=True)

        # 11. Non-git directory without --repo-root fails closed with exit 2
        with tempfile.TemporaryDirectory() as non_git_dir:
            res = self._run_checker(cwd=Path(non_git_dir), use_repo_root=False)
            self.assertEqual(res.returncode, 2, res.stderr)
            self.assertIn("python-hygiene-error:", res.stderr)
            self.assertNotIn("Traceback", res.stderr)


if __name__ == "__main__":
    unittest.main()

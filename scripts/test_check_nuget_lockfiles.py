#!/usr/bin/env python3
"""Self-tests for scripts/check-nuget-lockfiles.py."""

from __future__ import annotations

import os
import shlex
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

GUARD_PATH = Path(__file__).with_name("check-nuget-lockfiles.py")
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


def _isolated_git_env(overrides: dict[str, str] | None = None) -> dict[str, str]:
    env = {
        key: value
        for key, value in os.environ.items()
        if key not in STRIPPED_GIT_ENV_VARS
        and not key.startswith(("GIT_CONFIG_KEY_", "GIT_CONFIG_VALUE_"))
    }
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    env["GIT_CONFIG_GLOBAL"] = os.devnull
    if overrides:
        env.update(overrides)
    return env


class NuGetLockfileBijectionGuardTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmpdir.cleanup)
        self.repo = Path(self._tmpdir.name)
        self._git_env = _isolated_git_env()

        self._git("init", "--quiet")
        self._git("config", "user.email", "lockfile-guard-test@example.invalid")
        self._git("config", "user.name", "Lockfile Guard Test")
        self._git("config", "commit.gpgsign", "false")

    def _git(
        self,
        *args: str,
        cwd: Path | None = None,
        env: dict[str, str] | None = None,
        check: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["git", *args],
            cwd=cwd or self.repo,
            env=self._git_env if env is None else env,
            capture_output=True,
            text=True,
            check=check,
        )

    def _run_guard(
        self,
        *args: str,
        cwd: Path | None = None,
        env: dict[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, "-B", str(GUARD_PATH), *args],
            cwd=cwd or self.repo,
            env=self._git_env if env is None else env,
            capture_output=True,
            text=True,
            check=False,
        )

    def _add_file(self, relative_path: str, content: str = "") -> Path:
        target = self.repo / relative_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        self._git("add", "--", relative_path)
        return target

    def _seed_realistic_layout(self) -> None:
        self._add_file("Directory.Build.props", "<Project />\n")
        self._add_file("RxDBDotNet.sln", "Microsoft Visual Studio Solution File\n")
        self._add_file("CODE_OF_CONDUCT.md", "# Code of Conduct\n")
        self._add_file("SECURITY.md", "# Security Policy\n")
        self._add_file("README.md", "# RxDBDotNet\n")
        self._add_file(".github/dependabot.yml", "version: 2\n")
        self._add_file(".github/workflows/ci.yml", "name: CI\n")
        self._add_file(".github/workflows/release.yml", "name: Release\n")
        self._add_file("example/livedocs-client/package.json", '{"name": "livedocs-client"}\n')
        self._add_file("example/livedocs-client/package-lock.json", '{"lockfileVersion": 3}\n')
        self._add_file("src/RxDBDotNet/RxDBDotNet.csproj", "<Project />\n")
        self._add_file("src/RxDBDotNet/packages.lock.json", '{"version": 1}\n')
        self._add_file("src/RxDBDotNet/RxDBDotNet.csproj.user", "<Project />\n")
        self._add_file("example/LiveDocs.GraphQLApi/LiveDocs.GraphQLApi.csproj", "<Project />\n")
        self._add_file("example/LiveDocs.GraphQLApi/packages.lock.json", '{"version": 1}\n')
        self._add_file("tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj", "<Project />\n")
        self._add_file("tests/RxDBDotNet.Tests/packages.lock.json", '{"version": 1}\n')

    def test_valid_realistic_layout_and_subdirectory_invocation_pass(self) -> None:
        self._seed_realistic_layout()

        root_result = self._run_guard()
        self.assertEqual(root_result.returncode, 0, root_result.stdout)
        self.assertEqual(
            root_result.stdout.strip(),
            "OK: 3 tracked .csproj file(s) match 3 tracked packages.lock.json file(s).",
        )
        self.assertEqual(root_result.stderr, "")

        subdir_result = self._run_guard(cwd=self.repo / "src")
        self.assertEqual(subdir_result.returncode, 0, subdir_result.stdout)
        self.assertEqual(
            subdir_result.stdout.strip(),
            "OK: 3 tracked .csproj file(s) match 3 tracked packages.lock.json file(s).",
        )
        self.assertEqual(subdir_result.stderr, "")

        # Running from src/ must still inspect the whole repository (including tests/ and other/).
        self._add_file("other/packages.lock.json", '{"version": 1}\n')
        full_repo_check = self._run_guard(cwd=self.repo / "src")
        self.assertEqual(full_repo_check.returncode, 1)
        self.assertEqual(
            full_repo_check.stdout.strip(),
            "orphan-lockfile other/packages.lock.json",
        )
        self.assertEqual(full_repo_check.stderr, "")

    def test_valid_root_level_project_passes(self) -> None:
        self._add_file("RootApp.csproj", "<Project />\n")
        self._add_file("packages.lock.json", '{"version": 1}\n')

        result = self._run_guard()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(
            result.stdout.strip(),
            "OK: 1 tracked .csproj file(s) match 1 tracked packages.lock.json file(s).",
        )
        self.assertEqual(result.stderr, "")

    def test_rejects_missing_sibling_lockfile(self) -> None:
        self._seed_realistic_layout()
        self._git("rm", "--quiet", "--force", "tests/RxDBDotNet.Tests/packages.lock.json")

        result = self._run_guard()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(
            result.stdout.strip(),
            "missing-lockfile tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj",
        )
        self.assertEqual(result.stderr, "")

        # An untracked packages.lock.json on disk must not satisfy the tracked bijection check.
        untracked_lock = self.repo / "tests/RxDBDotNet.Tests/packages.lock.json"
        untracked_lock.write_text('{"version": 1}\n', encoding="utf-8")
        untracked_result = self._run_guard()
        self.assertEqual(untracked_result.returncode, 1)
        self.assertEqual(
            untracked_result.stdout.strip(),
            "missing-lockfile tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj",
        )
        self.assertEqual(untracked_result.stderr, "")
        untracked_lock.unlink()

        # Uppercase .CSPROJ extension must also be enforced.
        self._add_file("tests/RxDBDotNet.Tests/packages.lock.json", '{"version": 1}\n')
        self._add_file("tools/Uppercase/Tool.CSPROJ", "<Project />\n")
        upper_result = self._run_guard()
        self.assertEqual(upper_result.returncode, 1)
        self.assertEqual(
            upper_result.stdout.strip(),
            "missing-lockfile tools/Uppercase/Tool.CSPROJ",
        )
        self.assertEqual(upper_result.stderr, "")

    def test_rejects_orphan_and_misplaced_lockfiles(self) -> None:
        self._seed_realistic_layout()
        self._add_file("packages.lock.json", '{"version": 1}\n')

        root_orphan = self._run_guard()
        self.assertEqual(root_orphan.returncode, 1)
        self.assertEqual(root_orphan.stdout.strip(), "orphan-lockfile packages.lock.json")
        self.assertEqual(root_orphan.stderr, "")
        self._git("rm", "--quiet", "--force", "packages.lock.json")

        # Parent directory lockfile does not satisfy child directory .csproj.
        self._add_file("tools/packages.lock.json", '{"version": 1}\n')
        self._add_file("tools/Child/Child.csproj", "<Project />\n")
        misplaced = self._run_guard()
        self.assertEqual(misplaced.returncode, 1)
        self.assertEqual(
            misplaced.stdout.splitlines(),
            [
                "missing-lockfile tools/Child/Child.csproj",
                "orphan-lockfile tools/packages.lock.json",
            ],
        )
        self.assertEqual(misplaced.stderr, "")

        # Deleting a tracked .csproj while leaving its packages.lock.json behind is an orphan.
        self._git("rm", "--quiet", "--force", "tools/packages.lock.json", "tools/Child/Child.csproj")
        self._git("rm", "--quiet", "--force", "tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj")
        deleted_proj = self._run_guard()
        self.assertEqual(deleted_proj.returncode, 1)
        self.assertEqual(
            deleted_proj.stdout.strip(),
            "orphan-lockfile tests/RxDBDotNet.Tests/packages.lock.json",
        )
        self.assertEqual(deleted_proj.stderr, "")

    def test_rejects_multiple_csproj_in_same_directory(self) -> None:
        self._add_file("src/Shared/First.csproj", "<Project />\n")
        self._add_file("src/Shared/Second.csproj", "<Project />\n")
        self._add_file("src/Shared/packages.lock.json", '{"version": 1}\n')

        result = self._run_guard()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(
            result.stdout.splitlines(),
            [
                "multiple-csproj-in-dir src/Shared/First.csproj",
                "multiple-csproj-in-dir src/Shared/Second.csproj",
            ],
        )
        self.assertEqual(result.stderr, "")

    def test_rejects_non_canonical_and_case_variant_lockfiles(self) -> None:
        self._add_file("src/CaseBad/CaseBad.csproj", "<Project />\n")
        self._add_file("src/CaseBad/Packages.lock.json", '{"version": 1}\n')

        wrong_case = self._run_guard()
        self.assertEqual(wrong_case.returncode, 1)
        self.assertEqual(
            wrong_case.stdout.splitlines(),
            [
                "missing-lockfile src/CaseBad/CaseBad.csproj",
                "non-canonical-lockfile src/CaseBad/Packages.lock.json",
            ],
        )
        self.assertEqual(wrong_case.stderr, "")

        self._git("rm", "--quiet", "--force", "src/CaseBad/Packages.lock.json")
        self._add_file("src/CaseBad/packages.lock.json", '{"version": 1}\n')
        self._add_file("src/CaseBad/packages.CaseBad.lock.json", '{"version": 1}\n')

        project_named = self._run_guard()
        self.assertEqual(project_named.returncode, 1)
        self.assertEqual(
            project_named.stdout.splitlines(),
            ["non-canonical-lockfile src/CaseBad/packages.CaseBad.lock.json"],
        )
        self.assertEqual(project_named.stderr, "")

    def test_handles_nul_delimited_special_filenames(self) -> None:
        self._add_file("src/Dir With Spaces/My App.csproj", "<Project />\n")
        self._add_file("src/Dir With Spaces/packages.lock.json", '{"version": 1}\n')
        self._add_file('src/Tab\tQuote"Dir/Quoted.csproj', "<Project />\n")
        self._add_file('src/Tab\tQuote"Dir/packages.lock.json', '{"version": 1}\n')
        self._add_file("src/Café/Cafe.csproj", "<Project />\n")
        self._add_file("src/Café/packages.lock.json", '{"version": 1}\n')

        valid_special = self._run_guard()
        self.assertEqual(valid_special.returncode, 0, valid_special.stdout)
        self.assertEqual(
            valid_special.stdout.strip(),
            "OK: 3 tracked .csproj file(s) match 3 tracked packages.lock.json file(s).",
        )
        self.assertEqual(valid_special.stderr, "")

        # Newline and backslash in filename must be parsed via NUL delimiting and escaped onto one output line.
        self._add_file("src/Line\nBreak\\Dir/Break.csproj", "<Project />\n")
        newline_missing = self._run_guard()
        self.assertEqual(newline_missing.returncode, 1)
        self.assertEqual(
            newline_missing.stdout.splitlines(),
            [r"missing-lockfile src/Line\x0aBreak\\Dir/Break.csproj"],
        )
        self.assertEqual(newline_missing.stderr, "")

    def test_ignores_untracked_and_non_nuget_lockfiles(self) -> None:
        self._seed_realistic_layout()

        untracked_proj = self.repo / "scratch/Scratch.csproj"
        untracked_proj.parent.mkdir(parents=True, exist_ok=True)
        untracked_proj.write_text("<Project />\n", encoding="utf-8")

        untracked_lock = self.repo / "scratch-orphan/packages.lock.json"
        untracked_lock.parent.mkdir(parents=True, exist_ok=True)
        untracked_lock.write_text('{"version": 1}\n', encoding="utf-8")

        result = self._run_guard()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(
            result.stdout.strip(),
            "OK: 3 tracked .csproj file(s) match 3 tracked packages.lock.json file(s).",
        )
        self.assertEqual(result.stderr, "")

    def test_rejects_symlinks_and_zero_csproj_repo(self) -> None:
        self._add_file("README.md", "# No projects\n")
        empty_projects = self._run_guard()
        self.assertEqual(empty_projects.returncode, 1)
        self.assertEqual(empty_projects.stdout.strip(), "no-csproj-files .")
        self.assertEqual(empty_projects.stderr, "")

        self._add_file("src/Real/Real.csproj", "<Project />\n")
        self._add_file("src/Real/packages.lock.json", '{"version": 1}\n')
        self._add_file("src/SymLock/SymLock.csproj", "<Project />\n")
        os.symlink("../Real/packages.lock.json", self.repo / "src/SymLock/packages.lock.json")
        self._git("add", "--", "src/SymLock/packages.lock.json")

        symlink_lock = self._run_guard()
        self.assertEqual(symlink_lock.returncode, 1)
        self.assertEqual(
            symlink_lock.stdout.strip(),
            "non-regular-file src/SymLock/packages.lock.json",
        )
        self.assertEqual(symlink_lock.stderr, "")

        # Broken symlinks must also be classified as non-regular-file via lstat, not guard-error.
        self._git("rm", "--quiet", "--force", "src/SymLock/packages.lock.json")
        os.symlink("does-not-exist.lock.json", self.repo / "src/SymLock/packages.lock.json")
        self._git("add", "--", "src/SymLock/packages.lock.json")
        broken_symlink_lock = self._run_guard()
        self.assertEqual(broken_symlink_lock.returncode, 1)
        self.assertEqual(
            broken_symlink_lock.stdout.strip(),
            "non-regular-file src/SymLock/packages.lock.json",
        )
        self.assertEqual(broken_symlink_lock.stderr, "")

        self._git("rm", "--quiet", "--force", "src/SymLock/packages.lock.json")
        self._add_file("src/SymLock/packages.lock.json", '{"version": 1}\n')
        self._add_file("src/SymProj/packages.lock.json", '{"version": 1}\n')
        os.symlink("../Real/Real.csproj", self.repo / "src/SymProj/SymProj.csproj")
        self._git("add", "--", "src/SymProj/SymProj.csproj")

        symlink_proj = self._run_guard()
        self.assertEqual(symlink_proj.returncode, 1)
        self.assertEqual(
            symlink_proj.stdout.strip(),
            "non-regular-file src/SymProj/SymProj.csproj",
        )
        self.assertEqual(symlink_proj.stderr, "")

    def test_fails_closed_on_runtime_and_git_errors(self) -> None:
        # Empty git index (zero tracked files) fails closed.
        empty_index = self._run_guard()
        self.assertEqual(empty_index.returncode, 2)
        self.assertEqual(empty_index.stdout.strip(), "guard-error .")
        self.assertEqual(empty_index.stderr, "")

        self._seed_realistic_layout()

        # Tracked lockfile deleted from working tree without git rm fails closed.
        lock_file = self.repo / "src/RxDBDotNet/packages.lock.json"
        lock_file.unlink()
        try:
            missing_on_disk = self._run_guard()
            self.assertEqual(missing_on_disk.returncode, 2)
            self.assertEqual(
                missing_on_disk.stdout.strip(),
                "guard-error src/RxDBDotNet/packages.lock.json",
            )
            self.assertEqual(missing_on_disk.stderr, "")
        finally:
            lock_file.write_text('{"version": 1}\n', encoding="utf-8")

        # Tracked .csproj deleted from working tree without git rm fails closed.
        proj_file = self.repo / "src/RxDBDotNet/RxDBDotNet.csproj"
        proj_file.unlink()
        try:
            missing_proj_on_disk = self._run_guard()
            self.assertEqual(missing_proj_on_disk.returncode, 2)
            self.assertEqual(
                missing_proj_on_disk.stdout.strip(),
                "guard-error src/RxDBDotNet/RxDBDotNet.csproj",
            )
            self.assertEqual(missing_proj_on_disk.stderr, "")
        finally:
            proj_file.write_text("<Project />\n", encoding="utf-8")

        # Unexpected CLI arguments fail closed.
        for extra_arg in ("--help", "--ignore-orphans", "src"):
            bad_arg = self._run_guard(extra_arg)
            self.assertEqual(bad_arg.returncode, 2)
            self.assertEqual(bad_arg.stdout.strip(), "guard-error .")
            self.assertEqual(bad_arg.stderr, "")

        # Running outside a Git repository fails closed.
        with tempfile.TemporaryDirectory() as non_repo:
            outside = self._run_guard(cwd=Path(non_repo))
            self.assertEqual(outside.returncode, 2)
            self.assertEqual(outside.stdout.strip(), "guard-error .")
            self.assertEqual(outside.stderr, "")

        # Missing git binary fails closed.
        with tempfile.TemporaryDirectory() as empty_path:
            no_git = self._run_guard(env=_isolated_git_env({"PATH": empty_path}))
            self.assertEqual(no_git.returncode, 2)
            self.assertEqual(no_git.stdout.strip(), "guard-error .")
            self.assertEqual(no_git.stderr, "")

        # Unmerged Git index (merge conflict producing duplicate git ls-files entries) fails closed.
        self._git("commit", "--quiet", "-m", "base")
        self._git("checkout", "--quiet", "-b", "side")
        self._add_file("README.md", "side change\n")
        self._git("commit", "--quiet", "-m", "side")
        self._git("checkout", "--quiet", "-")
        self._add_file("README.md", "main change\n")
        self._git("commit", "--quiet", "-m", "main")
        merge_result = self._git("merge", "--no-commit", "side", check=False)
        self.assertNotEqual(merge_result.returncode, 0)
        unmerged = self._run_guard()
        self.assertEqual(unmerged.returncode, 2)
        self.assertEqual(unmerged.stdout.strip(), "guard-error README.md")
        self.assertEqual(unmerged.stderr, "")

    def test_deterministic_sorted_output_for_multiple_violations(self) -> None:
        self._add_file("z/Orphan/packages.lock.json", '{"version": 1}\n')
        self._add_file("a/Missing/Missing.csproj", "<Project />\n")
        self._add_file("m/Multi/B.csproj", "<Project />\n")
        self._add_file("m/Multi/A.csproj", "<Project />\n")
        self._add_file("m/Multi/packages.lock.json", '{"version": 1}\n')
        self._add_file("c/BadName/BadName.csproj", "<Project />\n")
        self._add_file("c/BadName/packages.BadName.lock.json", '{"version": 1}\n')

        result = self._run_guard()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(
            result.stdout.splitlines(),
            [
                "missing-lockfile a/Missing/Missing.csproj",
                "missing-lockfile c/BadName/BadName.csproj",
                "multiple-csproj-in-dir m/Multi/A.csproj",
                "multiple-csproj-in-dir m/Multi/B.csproj",
                "non-canonical-lockfile c/BadName/packages.BadName.lock.json",
                "orphan-lockfile z/Orphan/packages.lock.json",
            ],
        )
        self.assertEqual(result.stderr, "")

    def test_accepts_executable_regular_files_and_unrelated_symlinks(self) -> None:
        self._seed_realistic_layout()
        exec_proj = self._add_file("src/Exec/Exec.csproj", "<Project />\n")
        exec_lock = self._add_file("src/Exec/packages.lock.json", '{"version": 1}\n')
        os.chmod(exec_proj, 0o755)
        os.chmod(exec_lock, 0o755)
        self._git("update-index", "--chmod=+x", "src/Exec/Exec.csproj", "src/Exec/packages.lock.json")

        docs_dir = self.repo / "docs"
        docs_dir.mkdir(parents=True, exist_ok=True)
        os.symlink("../README.md", docs_dir / "README-link.md")
        self._git("add", "--", "docs/README-link.md")

        stage_output = self._git("ls-files", "--stage").stdout
        self.assertIn("100755 ", stage_output)
        self.assertIn("\tsrc/Exec/Exec.csproj", stage_output)
        self.assertIn("\tsrc/Exec/packages.lock.json", stage_output)
        self.assertIn("120000 ", stage_output)

        result = self._run_guard()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(
            result.stdout.strip(),
            "OK: 4 tracked .csproj file(s) match 4 tracked packages.lock.json file(s).",
        )
        self.assertEqual(result.stderr, "")

    def test_rejects_non_regular_index_modes_and_index_worktree_skew(self) -> None:
        self._seed_realistic_layout()
        self._add_file("src/SymLock/SymLock.csproj", "<Project />\n")
        os.symlink("../RxDBDotNet/packages.lock.json", self.repo / "src/SymLock/packages.lock.json")
        self._git("add", "--", "src/SymLock/packages.lock.json")
        self._git("commit", "--quiet", "-m", "symlink lockfile")

        with tempfile.TemporaryDirectory() as clone_parent:
            clone_dir = Path(clone_parent) / "clone"
            self._git("clone", "--quiet", "-c", "core.symlinks=false", str(self.repo), str(clone_dir))
            checked_out_lock = clone_dir / "src/SymLock/packages.lock.json"
            self.assertTrue(stat.S_ISREG(os.lstat(checked_out_lock).st_mode))

            clone_result = self._run_guard(cwd=clone_dir)
            self.assertEqual(clone_result.returncode, 1)
            self.assertEqual(
                clone_result.stdout.strip(),
                "non-regular-file src/SymLock/packages.lock.json",
            )
            self.assertEqual(clone_result.stderr, "")

        # Replacing a staged 120000 symlink on disk with a regular file without re-staging must still fail.
        staged_symlink_lock = self.repo / "src/SymLock/packages.lock.json"
        staged_symlink_lock.unlink()
        staged_symlink_lock.write_text('{"version": 1}\n', encoding="utf-8")
        self.assertTrue(stat.S_ISREG(os.lstat(staged_symlink_lock).st_mode))
        skew_lock = self._run_guard()
        self.assertEqual(skew_lock.returncode, 1)
        self.assertEqual(
            skew_lock.stdout.strip(),
            "non-regular-file src/SymLock/packages.lock.json",
        )
        self.assertEqual(skew_lock.stderr, "")

        self._git("rm", "--quiet", "--force", "src/SymLock/packages.lock.json")
        self._add_file("src/SymLock/packages.lock.json", '{"version": 1}\n')
        self._add_file("src/SymProj/packages.lock.json", '{"version": 1}\n')
        os.symlink(
            "../RxDBDotNet/RxDBDotNet.csproj",
            self.repo / "src/SymProj/SymProj.csproj",
        )
        self._git("add", "--", "src/SymProj/SymProj.csproj")
        self._git("commit", "--quiet", "-m", "symlink csproj")

        with tempfile.TemporaryDirectory() as clone_parent:
            clone_dir = Path(clone_parent) / "clone"
            self._git("clone", "--quiet", "-c", "core.symlinks=false", str(self.repo), str(clone_dir))
            checked_out_proj = clone_dir / "src/SymProj/SymProj.csproj"
            self.assertTrue(stat.S_ISREG(os.lstat(checked_out_proj).st_mode))

            clone_proj_result = self._run_guard(cwd=clone_dir)
            self.assertEqual(clone_proj_result.returncode, 1)
            self.assertEqual(
                clone_proj_result.stdout.strip(),
                "non-regular-file src/SymProj/SymProj.csproj",
            )
            self.assertEqual(clone_proj_result.stderr, "")

        self._git("rm", "--quiet", "--force", "src/SymProj/SymProj.csproj")
        self._add_file("src/SymProj/SymProj.csproj", "<Project />\n")
        self._git("commit", "--quiet", "-m", "regular csproj")

        # Replacing a staged 100644 regular file on disk with an unstaged symlink must fail.
        staged_regular_lock = self.repo / "src/SymProj/packages.lock.json"
        staged_regular_lock.unlink()
        os.symlink("../RxDBDotNet/packages.lock.json", staged_regular_lock)
        self.assertTrue(stat.S_ISLNK(os.lstat(staged_regular_lock).st_mode))
        unstaged_symlink = self._run_guard()
        self.assertEqual(unstaged_symlink.returncode, 1)
        self.assertEqual(
            unstaged_symlink.stdout.strip(),
            "non-regular-file src/SymProj/packages.lock.json",
        )
        self.assertEqual(unstaged_symlink.stderr, "")
        staged_regular_lock.unlink()
        staged_regular_lock.write_text('{"version": 1}\n', encoding="utf-8")

        # Tracked 160000 gitlink entries at matched paths must fail even if a regular file sits on disk.
        head_oid = self._git("rev-parse", "HEAD").stdout.strip()
        self._add_file("src/GitlinkLock/GitlinkLock.csproj", "<Project />\n")
        gitlink_lock = self.repo / "src/GitlinkLock/packages.lock.json"
        gitlink_lock.write_text('{"version": 1}\n', encoding="utf-8")
        self._git(
            "update-index",
            "--add",
            "--cacheinfo",
            f"160000,{head_oid},src/GitlinkLock/packages.lock.json",
        )
        self.assertTrue(stat.S_ISREG(os.lstat(gitlink_lock).st_mode))
        gitlink_lock_result = self._run_guard()
        self.assertEqual(gitlink_lock_result.returncode, 1)
        self.assertEqual(
            gitlink_lock_result.stdout.strip(),
            "non-regular-file src/GitlinkLock/packages.lock.json",
        )
        self.assertEqual(gitlink_lock_result.stderr, "")

        self._git("rm", "--quiet", "--force", "--cached", "src/GitlinkLock/packages.lock.json")
        self._add_file("src/GitlinkLock/packages.lock.json", '{"version": 1}\n')
        self._add_file("src/GitlinkProj/packages.lock.json", '{"version": 1}\n')
        gitlink_proj = self.repo / "src/GitlinkProj/GitlinkProj.csproj"
        gitlink_proj.write_text("<Project />\n", encoding="utf-8")
        self._git(
            "update-index",
            "--add",
            "--cacheinfo",
            f"160000,{head_oid},src/GitlinkProj/GitlinkProj.csproj",
        )
        self.assertTrue(stat.S_ISREG(os.lstat(gitlink_proj).st_mode))
        gitlink_proj_result = self._run_guard()
        self.assertEqual(gitlink_proj_result.returncode, 1)
        self.assertEqual(
            gitlink_proj_result.stdout.strip(),
            "non-regular-file src/GitlinkProj/GitlinkProj.csproj",
        )
        self.assertEqual(gitlink_proj_result.stderr, "")

    def test_fails_closed_on_single_stage_rename_rename_merge_conflict(self) -> None:
        self._seed_realistic_layout()
        self._git("commit", "--quiet", "-m", "base")
        self._git("checkout", "--quiet", "-b", "side")
        self._git("mv", "README.md", "README-side.md")
        self._git("commit", "--quiet", "-m", "rename side")
        self._git("checkout", "--quiet", "-")
        self._git("mv", "README.md", "README-main.md")
        self._git("commit", "--quiet", "-m", "rename main")

        merge_result = self._git("merge", "--no-commit", "side", check=False)
        self.assertNotEqual(merge_result.returncode, 0)

        ls_files_paths = [
            path
            for path in subprocess.run(
                ["git", "ls-files", "-z"],
                cwd=self.repo,
                env=self._git_env,
                capture_output=True,
                check=True,
            ).stdout.split(b"\0")
            if path
        ]
        self.assertEqual(len(ls_files_paths), len(set(ls_files_paths)))

        result = self._run_guard()
        self.assertEqual(result.returncode, 2)
        self.assertEqual(result.stdout.strip(), "guard-error README-main.md")
        self.assertEqual(result.stderr, "")

    def test_fails_closed_on_malformed_git_stage_records(self) -> None:
        if os.name == "nt":
            self.skipTest("POSIX fake-git shim test")

        self._seed_realistic_layout()
        valid_oid = "0" * 40
        valid_sha256_oid = "a" * 64
        cases = [
            (b"README.md\0", "guard-error ."),
            (f"100644 {valid_oid}\tREADME.md\0".encode("ascii"), "guard-error ."),
            (f"100648 {valid_oid} 0\tREADME.md\0".encode("ascii"), "guard-error ."),
            (b"100644 deadbeef 0\tREADME.md\0", "guard-error ."),
            (f"100644 {'g' * 40} 0\tREADME.md\0".encode("ascii"), "guard-error ."),
            (f"100644 {valid_oid} 4\tREADME.md\0".encode("ascii"), "guard-error ."),
            (f"100644 {valid_oid} 0\t\0".encode("ascii"), "guard-error ."),
            (f"100644 {valid_oid} 0\tREADME.md".encode("ascii"), "guard-error ."),
            (
                (
                    f"100644 {valid_oid} 0\tsrc/RxDBDotNet/RxDBDotNet.csproj\0"
                    f"100644 {valid_oid} 0\tsrc/RxDBDotNet/RxDBDotNet.csproj\0"
                ).encode("ascii"),
                "guard-error src/RxDBDotNet/RxDBDotNet.csproj",
            ),
            (
                f"100644 {valid_oid} 0\t../escape.csproj\0".encode("ascii"),
                "guard-error ../escape.csproj",
            ),
            (
                f"100644 {valid_oid} 0\tsrc//RxDBDotNet/RxDBDotNet.csproj\0".encode("ascii"),
                "guard-error src//RxDBDotNet/RxDBDotNet.csproj",
            ),
            (
                f"100644 {valid_oid} 0\t./RxDBDotNet.csproj\0".encode("ascii"),
                "guard-error ./RxDBDotNet.csproj",
            ),
            (
                f"100644 {valid_oid} 0\t/abs/RxDBDotNet.csproj\0".encode("ascii"),
                "guard-error /abs/RxDBDotNet.csproj",
            ),
            (
                f"100644 {valid_oid} 0\tsrc/RxDBDotNet.csproj/\0".encode("ascii"),
                "guard-error src/RxDBDotNet.csproj/",
            ),
        ]

        with tempfile.TemporaryDirectory() as shim_dir:
            shim_root = Path(shim_dir)
            payload_path = shim_root / "ls_files_payload.bin"
            toplevel_path = shim_root / "toplevel.txt"
            toplevel_path.write_text(f"{self.repo}\n", encoding="utf-8")
            helper_script = shim_root / "fake_git.py"
            helper_script.write_text(
                "import sys\n"
                "from pathlib import Path\n"
                "args = sys.argv[1:]\n"
                "if args == ['rev-parse', '--show-toplevel']:\n"
                f"    sys.stdout.buffer.write(Path({str(toplevel_path)!r}).read_bytes())\n"
                "    raise SystemExit(0)\n"
                "if args == ['ls-files', '--stage', '-z']:\n"
                f"    raw = Path({str(payload_path)!r}).read_bytes()\n"
                "    if raw == b'__FAIL_LS_FILES__':\n"
                "        raise SystemExit(1)\n"
                "    sys.stdout.buffer.write(raw)\n"
                "    raise SystemExit(0)\n"
                "raise SystemExit(1)\n",
                encoding="utf-8",
            )
            fake_git = shim_root / "git"
            fake_git.write_text(
                "#!/bin/sh\n"
                f"exec {shlex.quote(sys.executable)} -B {shlex.quote(str(helper_script))} \"$@\"\n",
                encoding="utf-8",
            )
            os.chmod(fake_git, 0o755)

            env = _isolated_git_env({"PATH": str(shim_root)})

            for payload, expected_stdout in cases:
                payload_path.write_bytes(payload)
                result = self._run_guard(env=env)
                self.assertEqual(result.returncode, 2, f"payload={payload!r} stdout={result.stdout!r}")
                self.assertEqual(result.stdout.strip(), expected_stdout, f"payload={payload!r}")
                self.assertEqual(result.stderr, "")

            # Valid 64-hex SHA-256 Git object IDs must be accepted.
            payload_path.write_bytes(
                (
                    f"100644 {valid_sha256_oid} 0\tsrc/RxDBDotNet/RxDBDotNet.csproj\0"
                    f"100644 {valid_sha256_oid} 0\tsrc/RxDBDotNet/packages.lock.json\0"
                ).encode("ascii")
            )
            sha256_ok = self._run_guard(env=env)
            self.assertEqual(sha256_ok.returncode, 0, sha256_ok.stdout)
            self.assertEqual(
                sha256_ok.stdout.strip(),
                "OK: 1 tracked .csproj file(s) match 1 tracked packages.lock.json file(s).",
            )
            self.assertEqual(sha256_ok.stderr, "")

            # Non-zero exit from git ls-files must fail closed.
            payload_path.write_bytes(b"__FAIL_LS_FILES__")
            failed_ls = self._run_guard(env=env)
            self.assertEqual(failed_ls.returncode, 2)
            self.assertEqual(failed_ls.stdout.strip(), "guard-error .")
            self.assertEqual(failed_ls.stderr, "")

            # Empty, nonexistent, double-newline, or NUL-containing rev-parse --show-toplevel output must fail closed.
            for bad_root in (
                b"",
                b"\n",
                f"{self.repo / 'does-not-exist'}\n".encode("utf-8"),
                f"{self.repo}\n\n".encode("utf-8"),
                f"{self.repo}\r\n\r\n".encode("utf-8"),
                f"{self.repo}\0extra\n".encode("utf-8"),
            ):
                toplevel_path.write_bytes(bad_root)
                bad_root_res = self._run_guard(env=env)
                self.assertEqual(bad_root_res.returncode, 2, f"bad_root={bad_root!r} stderr={bad_root_res.stderr!r}")
                self.assertEqual(bad_root_res.stdout.strip(), "guard-error .")
                self.assertEqual(bad_root_res.stderr, "")


if __name__ == "__main__":
    unittest.main()

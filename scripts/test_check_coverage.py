#!/usr/bin/env python3
"""Unit tests for scripts/check_coverage.py."""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT_PATH = Path(__file__).with_name("check_coverage.py")


class CheckCoverageScriptTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmpdir.cleanup)
        self.repo = Path(self._tmpdir.name)
        self._seed_clean_src()

    def _seed_clean_src(self, repo: Path | None = None) -> None:
        target_repo = self.repo if repo is None else repo
        (target_repo / "src/RxDBDotNet").mkdir(parents=True, exist_ok=True)
        (target_repo / "src/RxDBDotNet/Sample.cs").write_text(
            "namespace RxDBDotNet;\npublic sealed class Sample {}\n",
            encoding="utf-8",
        )
        (target_repo / "src/RxDBDotNet/RxDBDotNet.csproj").write_text(
            "<Project Sdk=\"Microsoft.NET.Sdk\" />\n",
            encoding="utf-8",
        )
        (target_repo / "src/RxDBDotNet.SqlServer").mkdir(parents=True, exist_ok=True)
        (target_repo / "src/RxDBDotNet.SqlServer/SqlSample.cs").write_text(
            "namespace RxDBDotNet.SqlServer;\npublic sealed class SqlSample {}\n",
            encoding="utf-8",
        )
        (target_repo / "src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj").write_text(
            "<Project Sdk=\"Microsoft.NET.Sdk\" />\n",
            encoding="utf-8",
        )

    def _seed_realistic_non_src_files(self, repo: Path | None = None) -> None:
        target_repo = self.repo if repo is None else repo
        non_src_docs = {
            "AGENTS.md": "Reject InternalsVisibleTo and ExcludeFromCodeCoverage in src/.\n",
            "CONTRIBUTING.md": "Zero InternalsVisibleTo and zero ExcludeFromCodeCoverage in src/.\n",
            "SECURITY.md": "Security policy noting InternalsVisibleTo and ExcludeFromCodeCoverage bans.\n",
            "CODE_OF_CONDUCT.md": "Community policy referencing InternalsVisibleTo and ExcludeFromCodeCoverage.\n",
            ".github/workflows/ci.yml": "name: CI # enforces zero InternalsVisibleTo or ExcludeFromCodeCoverage\n",
            "tests/RxDBDotNet.Tests/Helper.cs": "[System.Diagnostics.CodeAnalysis.ExcludeFromCodeCoverage]\nclass Helper {}\n",
            "scripts/note.py": "# InternalsVisibleTo ExcludeFromCodeCoverage\n",
        }
        for rel_path, content in non_src_docs.items():
            file_path = target_repo / rel_path
            file_path.parent.mkdir(parents=True, exist_ok=True)
            file_path.write_text(content, encoding="utf-8")

    def _write_lcov(
        self,
        content: str,
        relative_path: str = "tests/RxDBDotNet.Tests/TestResults/run1/coverage.info",
        repo: Path | None = None,
    ) -> Path:
        target_repo = self.repo if repo is None else repo
        target = target_repo / relative_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        return target

    def _run_gate(self, *extra_args: str, repo: Path | None = None) -> subprocess.CompletedProcess[str]:
        target_repo = self.repo if repo is None else repo
        return subprocess.run(
            [sys.executable, "-B", str(SCRIPT_PATH), "--repo-root", str(target_repo), *extra_args],
            capture_output=True,
            text=True,
            check=False,
        )

    @staticmethod
    def _perfect_lcov(use_sourcelink: bool = True) -> str:
        prefix = (
            "https://raw.githubusercontent.com/Ziptility/RxDBDotNet/deadbeef/"
            if use_sourcelink
            else "/abs/workspace/"
        )
        return (
            f"SF:{prefix}src/RxDBDotNet/Sample.cs\n"
            "DA:10,3\n"
            "DA:11,2\n"
            "BRDA:10,0,0,1\n"
            "BRDA:10,0,1,2\n"
            "LF:2\nLH:2\nBRF:2\nBRH:2\n"
            "end_of_record\n"
            f"SF:{prefix}src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "DA:20,4\n"
            "BRDA:20,1,0,3\n"
            "BRDA:20,1,1,1\n"
            "LF:1\nLH:1\nBRF:2\nBRH:2\n"
            "end_of_record\n"
        )

    def test_passes_with_100_percent_lines_and_branches_for_sourcelink_and_local_paths(self) -> None:
        self._seed_realistic_non_src_files()
        for use_sourcelink in (True, False):
            self._write_lcov(self._perfect_lcov(use_sourcelink=use_sourcelink))
            result = self._run_gate()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("OK: 100.00% line coverage (3/3) and 100.00% branch coverage (4/4)", result.stdout)
            self.assertIn("src/RxDBDotNet/", result.stdout)
            self.assertIn("src/RxDBDotNet.SqlServer/", result.stdout)

    def test_normalizes_ancestor_src_paths_windows_paths_and_sourcelink_urls_with_src_segment(self) -> None:
        with tempfile.TemporaryDirectory() as nested_parent:
            for nested_name in ("rxdb-dotnet", "RxDBDotNet"):
                nested_repo = Path(nested_parent) / "src" / nested_name
                self._seed_clean_src(repo=nested_repo)
                self._seed_realistic_non_src_files(repo=nested_repo)
                self._write_lcov(
                    f"SF:{nested_repo}/src/RxDBDotNet/Sample.cs\n"
                    "DA:10,1\n"
                    "end_of_record\n"
                    f"SF:{nested_repo}/src/RxDBDotNet/src/NestedHelper.cs\n"
                    "DA:12,1\n"
                    "end_of_record\n"
                    f"SF:{nested_repo}/src/RxDBDotNet.SqlServer/SqlSample.cs\n"
                    "DA:20,1\n"
                    "end_of_record\n",
                    repo=nested_repo,
                )
                result = self._run_gate(repo=nested_repo)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("src/RxDBDotNet/ (2 files, 2/2 lines, 0/0 branches)", result.stdout)
                self.assertIn("src/RxDBDotNet.SqlServer/ (1 files, 1/1 lines, 0/0 branches)", result.stdout)

        for variant_lcov in (
            (
                "SF:C:\\Users\\dev\\src\\RxDBDotNet\\src\\RxDBDotNet\\Sample.cs\n"
                "DA:10,1\n"
                "end_of_record\n"
                "SF:C:\\Users\\dev\\src\\RxDBDotNet\\src\\RxDBDotNet.SqlServer\\SqlSample.cs\n"
                "DA:20,1\n"
                "end_of_record\n"
            ),
            (
                "SF:https://raw.githubusercontent.com/src/RxDBDotNet/deadbeef/src/RxDBDotNet/Sample.cs\n"
                "DA:10,1\n"
                "end_of_record\n"
                "SF:https://raw.githubusercontent.com/org/src/deadbeef/src/RxDBDotNet.SqlServer/SqlSample.cs\n"
                "DA:20,1\n"
                "end_of_record\n"
            ),
            (
                "SF:./src/RxDBDotNet/Sample.cs\n"
                "DA:10,1\n"
                "end_of_record\n"
                "SF:.\\src\\RxDBDotNet.SqlServer\\SqlSample.cs\n"
                "DA:20,1\n"
                "end_of_record\n"
            ),
        ):
            self._write_lcov(variant_lcov)
            result = self._run_gate()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("src/RxDBDotNet/ (1 files, 1/1 lines, 0/0 branches)", result.stdout)
            self.assertIn("src/RxDBDotNet.SqlServer/ (1 files, 1/1 lines, 0/0 branches)", result.stdout)

    def test_fails_on_single_missed_line(self) -> None:
        self._write_lcov(
            "SF:src/RxDBDotNet/Sample.cs\n"
            "DA:10,1\n"
            "DA:11,0\n"
            "end_of_record\n"
            "SF:src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "DA:20,1\n"
            "end_of_record\n"
        )
        result = self._run_gate()
        self.assertEqual(result.returncode, 1)
        self.assertIn("uncovered-line src/RxDBDotNet/Sample.cs:11", result.stderr)

    def test_fails_on_missed_branch_zero_and_dash(self) -> None:
        self._write_lcov(
            "SF:src/RxDBDotNet/Sample.cs\n"
            "DA:10,1\n"
            "BRDA:10,0,0,1\n"
            "BRDA:10,0,1,0\n"
            "end_of_record\n"
            "SF:src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "DA:20,1\n"
            "BRDA:20,1,0,1\n"
            "BRDA:20,1,1,-\n"
            "end_of_record\n"
        )
        result = self._run_gate()
        self.assertEqual(result.returncode, 1)
        self.assertIn("uncovered-branch src/RxDBDotNet/Sample.cs:10 (block=0/branch=1)", result.stderr)
        self.assertIn("uncovered-branch src/RxDBDotNet.SqlServer/SqlSample.cs:20 (block=1/branch=1)", result.stderr)

    def test_fails_when_each_required_package_root_is_missing_or_empty(self) -> None:
        self._write_lcov(
            "SF:src/RxDBDotNet/Sample.cs\n"
            "DA:10,1\n"
            "end_of_record\n"
        )
        missing_sql = self._run_gate()
        self.assertEqual(missing_sql.returncode, 1)
        self.assertIn("missing-required-root src/RxDBDotNet.SqlServer/", missing_sql.stderr)
        self.assertNotIn("missing-required-root src/RxDBDotNet/", missing_sql.stderr)

        self._write_lcov(
            "SF:src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "DA:20,1\n"
            "end_of_record\n"
        )
        missing_core = self._run_gate()
        self.assertEqual(missing_core.returncode, 1)
        self.assertIn("missing-required-root src/RxDBDotNet/", missing_core.stderr)
        self.assertNotIn("missing-required-root src/RxDBDotNet.SqlServer/", missing_core.stderr)

        self._write_lcov(
            "SF:src/RxDBDotNet/Sample.cs\n"
            "end_of_record\n"
            "SF:src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "end_of_record\n"
        )
        zero_lines = self._run_gate()
        self.assertEqual(zero_lines.returncode, 1)
        self.assertIn("missing-required-root src/RxDBDotNet/ (files=1, lines=0)", zero_lines.stderr)
        self.assertIn("missing-required-root src/RxDBDotNet.SqlServer/ (files=1, lines=0)", zero_lines.stderr)
        self.assertIn("empty-coverage-report (0 instrumented lines)", zero_lines.stderr)

    def test_fails_when_zero_or_multiple_lcov_files_exist(self) -> None:
        missing_result = self._run_gate()
        self.assertEqual(missing_result.returncode, 2)
        self.assertIn("found 0", missing_result.stderr)

        self._write_lcov(self._perfect_lcov(), "tests/RxDBDotNet.Tests/TestResults/run1/coverage.info")
        self._write_lcov(self._perfect_lcov(), "tests/RxDBDotNet.Tests/TestResults/run2/coverage.info")
        multi_result = self._run_gate()
        self.assertEqual(multi_result.returncode, 2)
        self.assertIn("found 2", multi_result.stderr)

        # Explicit --lcov disambiguates cleanly.
        explicit = self._run_gate("--lcov", "tests/RxDBDotNet.Tests/TestResults/run1/coverage.info")
        self.assertEqual(explicit.returncode, 0, explicit.stderr)

        # Explicit --lcov pointing to a nonexistent file fails closed.
        missing_explicit = self._run_gate("--lcov", "tests/RxDBDotNet.Tests/TestResults/missing/coverage.info")
        self.assertEqual(missing_explicit.returncode, 2)
        self.assertIn("does not exist", missing_explicit.stderr)

    def test_fails_on_each_forbidden_attribute_across_src_and_root_msbuild_files(self) -> None:
        self._write_lcov(self._perfect_lcov())
        self._seed_realistic_non_src_files()

        cases = [
            (
                "src/RxDBDotNet/RxDBDotNet.csproj",
                "<Project><ItemGroup><InternalsVisibleTo Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
                "InternalsVisibleTo",
            ),
            (
                "src/RxDBDotNet/RxDBDotNet.csproj",
                "<Project><ItemGroup><AssemblyAttribute Include=\"ExcludeFromCodeCoverage\" /></ItemGroup></Project>\n",
                "ExcludeFromCodeCoverage",
            ),
            (
                "src/RxDBDotNet/Sample.cs",
                "[assembly: System.Runtime.CompilerServices.InternalsVisibleTo(\"RxDBDotNet.Tests\")]\n",
                "InternalsVisibleTo",
            ),
            (
                "src/RxDBDotNet.SqlServer/SqlSample.cs",
                "[System.Diagnostics.CodeAnalysis.ExcludeFromCodeCoverage]\npublic sealed class SqlSample {}\n",
                "ExcludeFromCodeCoverage",
            ),
            (
                "src/RxDBDotNet/Build/Nested.props",
                "<Project><ItemGroup><InternalsVisibleTo Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
                "InternalsVisibleTo",
            ),
            (
                "src/RxDBDotNet/Build/Nested.props",
                "<Project><PropertyGroup><Note>excludefromcodecoverage</Note></PropertyGroup></Project>\n",
                "ExcludeFromCodeCoverage",
            ),
            (
                "src/RxDBDotNet.SqlServer/Build/Nested.targets",
                "<Project><ItemGroup><internalsvisibleto Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
                "InternalsVisibleTo",
            ),
            (
                "src/RxDBDotNet.SqlServer/Build/Nested.targets",
                "<Project><ItemGroup><AssemblyAttribute Include=\"ExcludeFromCodeCoverage\" /></ItemGroup></Project>\n",
                "ExcludeFromCodeCoverage",
            ),
            (
                "Directory.Build.props",
                "<Project><ItemGroup><InternalsVisibleTo Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
                "InternalsVisibleTo",
            ),
            (
                "Directory.Build.targets",
                "<Project><ItemGroup><InternalsVisibleTo Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
                "InternalsVisibleTo",
            ),
            (
                "Directory.Build.targets",
                "<Project><ItemGroup><AssemblyAttribute Include=\"ExcludeFromCodeCoverage\" /></ItemGroup></Project>\n",
                "ExcludeFromCodeCoverage",
            ),
            (
                "Shared.props",
                "<Project><ItemGroup><InternalsVisibleTo Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
                "InternalsVisibleTo",
            ),
            (
                "Shared.targets",
                "<Project><ItemGroup><AssemblyAttribute Include=\"ExcludeFromCodeCoverage\" /></ItemGroup></Project>\n",
                "ExcludeFromCodeCoverage",
            ),
        ]

        for rel_path, content, expected_label in cases:
            with self.subTest(rel_path=rel_path, expected_label=expected_label):
                target = self.repo / rel_path
                existed = target.exists()
                original = target.read_text(encoding="utf-8") if existed else None
                try:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_text(content, encoding="utf-8")
                    res = self._run_gate()
                    self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
                    self.assertIn(f"forbidden-attribute {expected_label} {rel_path}:1", res.stderr)
                finally:
                    if existed and original is not None:
                        target.write_text(original, encoding="utf-8")
                    elif target.exists():
                        target.unlink()

        shutil.rmtree(self.repo / "src")
        missing_src = self._run_gate()
        self.assertEqual(missing_src.returncode, 2)
        self.assertIn("Source directory does not exist", missing_src.stderr)

    def test_ignores_obj_and_bin_build_outputs_under_src(self) -> None:
        self._write_lcov(self._perfect_lcov())

        for build_dir in ("obj", "bin"):
            with self.subTest(build_dir=build_dir):
                generated = self.repo / "src/RxDBDotNet" / build_dir / "Release/Generated.cs"
                generated.parent.mkdir(parents=True, exist_ok=True)
                generated.write_text(
                    "[assembly: InternalsVisibleTo(\"Tests\")]\n[ExcludeFromCodeCoverage]\n",
                    encoding="utf-8",
                )
                try:
                    result = self._run_gate()
                    self.assertEqual(result.returncode, 0, result.stderr)
                finally:
                    shutil.rmtree(self.repo / "src/RxDBDotNet" / build_dir)

    def test_accepts_tn_header_and_merges_duplicate_sf_records(self) -> None:
        self._write_lcov(
            "TN:RxDBDotNetTests\n"
            "SF:/abs/workspace/src/RxDBDotNet/Sample.cs\n"
            "DA:10,1\n"
            "DA:11,0\n"
            "BRDA:10,0,0,1\n"
            "BRDA:10,0,1,-\n"
            "end_of_record\n"
            "SF:https://raw.githubusercontent.com/Ziptility/RxDBDotNet/deadbeef/src/RxDBDotNet/Sample.cs\n"
            "DA:10,0\n"
            "DA:11,2\n"
            "BRDA:10,0,0,0\n"
            "BRDA:10,0,1,3\n"
            "end_of_record\n"
            "SF:src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "DA:20,1\n"
            "BRDA:20,1,0,1\n"
            "BRDA:20,1,1,1\n"
            "end_of_record\n"
        )
        merged_pass = self._run_gate()
        self.assertEqual(merged_pass.returncode, 0, merged_pass.stderr)
        self.assertIn("OK: 100.00% line coverage (3/3) and 100.00% branch coverage (4/4)", merged_pass.stdout)
        self.assertIn("src/RxDBDotNet/ (1 files, 2/2 lines, 2/2 branches)", merged_pass.stdout)

        self._write_lcov(
            "TN:RxDBDotNetTests\n"
            "SF:src/RxDBDotNet/Sample.cs\n"
            "DA:10,1\n"
            "BRDA:10,0,0,1\n"
            "BRDA:10,0,1,0\n"
            "end_of_record\n"
            "SF:./src/RxDBDotNet/Sample.cs\n"
            "DA:10,1\n"
            "BRDA:10,0,0,1\n"
            "BRDA:10,0,1,-\n"
            "end_of_record\n"
            "SF:src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "DA:20,1\n"
            "end_of_record\n"
        )
        merged_fail = self._run_gate()
        self.assertEqual(merged_fail.returncode, 1)
        self.assertIn("uncovered-branch src/RxDBDotNet/Sample.cs:10 (block=0/branch=1)", merged_fail.stderr)

    def test_fails_closed_on_malformed_or_empty_lcov(self) -> None:
        cases = [
            ("", "Coverage report is empty"),
            ("   \n\n", "Coverage report is empty"),
            ("TN:OnlyHeader\n", "zero SF records"),
            ("SF:src/RxDBDotNet/Sample.cs\nSF:src/RxDBDotNet/Other.cs\nend_of_record\n", "nested SF:"),
            ("SF:\nend_of_record\n", "empty SF:"),
            ("SF:   \nend_of_record\n", "empty SF:"),
            ("end_of_record\n", "end_of_record without active SF:"),
            ("DA:10,1\nend_of_record\n", "unexpected directive outside SF record"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,1\n", "missing final end_of_record"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10\nend_of_record\n", "Malformed DA record"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,1,abc,extra\nend_of_record\n", "Malformed DA record"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:bad,1\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:1_0,1\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:+10,1\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:١٠,1\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,bad\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,1_0\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,+1\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,١\nend_of_record\n", "Malformed DA numbers"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,2,\nend_of_record\n", "Malformed DA checksum"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,2, deadbeef\nend_of_record\n", "Malformed DA checksum"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,2,dead beef\nend_of_record\n", "Malformed DA checksum"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:0,1\nend_of_record\n", "Invalid DA values"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:-1,1\nend_of_record\n", "Invalid DA values"),
            ("SF:src/RxDBDotNet/Sample.cs\nDA:10,-1\nend_of_record\n", "Invalid DA values"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0\nend_of_record\n", "Malformed BRDA record"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0,1,extra\nend_of_record\n", "Malformed BRDA record"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,,0,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10, ,0,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10, 0,0,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0 ,0,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0 1,0,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0, ,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0, 0,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0 ,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0 1,1\nend_of_record\n", "Malformed BRDA identifiers"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:bad,0,0,1\nend_of_record\n", "Malformed BRDA line number"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:1_0,0,0,1\nend_of_record\n", "Malformed BRDA line number"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:+10,0,0,1\nend_of_record\n", "Malformed BRDA line number"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:١٠,0,0,1\nend_of_record\n", "Malformed BRDA line number"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0,nan\nend_of_record\n", "Malformed BRDA taken count"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0,1_0\nend_of_record\n", "Malformed BRDA taken count"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0,+1\nend_of_record\n", "Malformed BRDA taken count"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0,١\nend_of_record\n", "Malformed BRDA taken count"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0,-1\nend_of_record\n", "Invalid BRDA taken count"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:0,0,0,1\nend_of_record\n", "Invalid BRDA line number"),
            ("SF:src/RxDBDotNet/Sample.cs\nBRDA:-2,0,0,-\nend_of_record\n", "Invalid BRDA line number"),
            ("SF:src/RxDBDotNet/../Outside.cs\nDA:10,1\nend_of_record\n", "Invalid SF path"),
            ("SF:../src/RxDBDotNet/Sample.cs\nDA:10,1\nend_of_record\n", "Invalid SF path"),
        ]
        for bad_lcov, expected_error in cases:
            with self.subTest(bad_lcov=bad_lcov, expected_error=expected_error):
                self._write_lcov(bad_lcov)
                result = self._run_gate()
                self.assertEqual(result.returncode, 2, f"Expected exit 2 for bad LCOV: {bad_lcov!r}")
                self.assertIn(expected_error, result.stderr)

        # Valid 3-field DA record with checksum must still be accepted.
        self._write_lcov(
            "SF:src/RxDBDotNet/Sample.cs\n"
            "DA:10,2,deadbeef\n"
            "end_of_record\n"
            "SF:src/RxDBDotNet.SqlServer/SqlSample.cs\n"
            "DA:20,1,cafebabe\n"
            "end_of_record\n"
        )
        checksum_ok = self._run_gate()
        self.assertEqual(checksum_ok.returncode, 0, checksum_ok.stderr)

    def test_fails_closed_on_invalid_cli_paths_and_symlinks(self) -> None:
        lcov_file = self._write_lcov(self._perfect_lcov())

        # Empty or whitespace --repo-root must fail closed instead of falling back to git root.
        for bad_root in ("", "   "):
            with self.subTest(bad_root=bad_root):
                res = subprocess.run(
                    [sys.executable, "-B", str(SCRIPT_PATH), "--repo-root", bad_root, "--lcov", str(lcov_file)],
                    cwd=self.repo,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(res.returncode, 2, res.stdout + res.stderr)
                self.assertIn("--repo-root must not be empty", res.stderr)

        # Nonexistent or non-directory --repo-root must fail closed cleanly.
        not_a_dir = self.repo / "not-a-dir.txt"
        not_a_dir.write_text("file\n", encoding="utf-8")
        for bad_root_path in (self.repo / "does-not-exist", not_a_dir):
            with self.subTest(bad_root_path=bad_root_path):
                res = subprocess.run(
                    [sys.executable, "-B", str(SCRIPT_PATH), "--repo-root", str(bad_root_path)],
                    cwd=self.repo,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(res.returncode, 2, res.stdout + res.stderr)
                self.assertIn("Repository root does not exist or is not a directory", res.stderr)

        # Empty or whitespace --lcov must fail closed.
        for bad_lcov_arg in ("", "   "):
            with self.subTest(bad_lcov_arg=bad_lcov_arg):
                res = self._run_gate("--lcov", bad_lcov_arg)
                self.assertEqual(res.returncode, 2, res.stdout + res.stderr)
                self.assertIn("--lcov path must not be empty", res.stderr)

        # Unexpected positional CLI argument must fail closed.
        extra_arg = self._run_gate("unexpected-positional")
        self.assertEqual(extra_arg.returncode, 2)

        if os.name == "nt":
            return

        # Symlinked --lcov (valid or broken) must fail closed.
        lcov_link = self.repo / "lcov-link.info"
        os.symlink(lcov_file, lcov_link)
        try:
            res_link = self._run_gate("--lcov", str(lcov_link))
            self.assertEqual(res_link.returncode, 2, res_link.stdout + res_link.stderr)
            self.assertIn("symlink", res_link.stderr.lower())
        finally:
            lcov_link.unlink()

        broken_lcov_link = self.repo / "broken-lcov-link.info"
        os.symlink(self.repo / "missing.info", broken_lcov_link)
        try:
            res_broken = self._run_gate("--lcov", str(broken_lcov_link))
            self.assertEqual(res_broken.returncode, 2, res_broken.stdout + res_broken.stderr)
            self.assertIn("symlink", res_broken.stderr.lower())
        finally:
            broken_lcov_link.unlink()

        # Symlinks inside src/ (file, broken file, or directory) and root .props must fail closed.
        with tempfile.TemporaryDirectory() as outside_dir_name:
            outside_dir = Path(outside_dir_name)
            outside_file = outside_dir / "Outside.cs"
            outside_file.write_text("[assembly: InternalsVisibleTo(\"Tests\")]\n", encoding="utf-8")
            clean_targets = outside_dir / "Clean.targets"
            clean_targets.write_text("<Project />\n", encoding="utf-8")

            symlink_cases = [
                ("src_file_symlink", self.repo / "src/RxDBDotNet/Link.cs", outside_file),
                ("src_broken_symlink", self.repo / "src/RxDBDotNet/Broken.cs", outside_dir / "missing.cs"),
                ("src_dir_symlink", self.repo / "src/RxDBDotNet/LinkedDir", outside_dir),
                ("root_props_symlink", self.repo / "Directory.Build.props", outside_file),
                ("root_targets_symlink", self.repo / "Directory.Build.targets", clean_targets),
            ]
            for label, link_path, target_path in symlink_cases:
                with self.subTest(symlink_case=label):
                    os.symlink(target_path, link_path)
                    try:
                        res = self._run_gate()
                        self.assertEqual(res.returncode, 2, f"{label}: {res.stdout}\n{res.stderr}")
                        self.assertIn("Symlink is not permitted", res.stderr)
                    finally:
                        link_path.unlink()

            clean_outside_repo = outside_dir / "clean-outside-repo"
            self._seed_clean_src(repo=clean_outside_repo)
            symlink_src_repo = outside_dir / "symlink-src-repo"
            symlink_src_repo.mkdir()
            os.symlink(clean_outside_repo / "src", symlink_src_repo / "src")
            self._write_lcov(self._perfect_lcov(), repo=symlink_src_repo)
            res_src_link = self._run_gate(repo=symlink_src_repo)
            self.assertEqual(res_src_link.returncode, 2, res_src_link.stdout + res_src_link.stderr)
            self.assertIn("Symlink is not permitted in scanned source tree: src", res_src_link.stderr)

            # Symlinks inside ignored build output dirs (obj/bin) remain ignored.
            ignored_link = self.repo / "src/RxDBDotNet/obj/Release/Link.cs"
            ignored_link.parent.mkdir(parents=True, exist_ok=True)
            os.symlink(outside_file, ignored_link)
            try:
                res_ignored = self._run_gate()
                self.assertEqual(res_ignored.returncode, 0, res_ignored.stderr)
            finally:
                shutil.rmtree(self.repo / "src/RxDBDotNet/obj")


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Unit tests for scripts/check_coverage.py."""

from __future__ import annotations

from pathlib import Path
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

    def _seed_clean_src(self) -> None:
        (self.repo / "src/RxDBDotNet").mkdir(parents=True, exist_ok=True)
        (self.repo / "src/RxDBDotNet/Sample.cs").write_text(
            "namespace RxDBDotNet;\npublic sealed class Sample {}\n",
            encoding="utf-8",
        )
        (self.repo / "src/RxDBDotNet/RxDBDotNet.csproj").write_text(
            "<Project Sdk=\"Microsoft.NET.Sdk\" />\n",
            encoding="utf-8",
        )
        (self.repo / "src/RxDBDotNet.SqlServer").mkdir(parents=True, exist_ok=True)
        (self.repo / "src/RxDBDotNet.SqlServer/SqlSample.cs").write_text(
            "namespace RxDBDotNet.SqlServer;\npublic sealed class SqlSample {}\n",
            encoding="utf-8",
        )
        (self.repo / "src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj").write_text(
            "<Project Sdk=\"Microsoft.NET.Sdk\" />\n",
            encoding="utf-8",
        )

    def _write_lcov(self, content: str, relative_path: str = "tests/RxDBDotNet.Tests/TestResults/run1/coverage.info") -> Path:
        target = self.repo / relative_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        return target

    def _run_gate(self, *extra_args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, "-B", str(SCRIPT_PATH), "--repo-root", str(self.repo), *extra_args],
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
        for use_sourcelink in (True, False):
            self._write_lcov(self._perfect_lcov(use_sourcelink=use_sourcelink))
            result = self._run_gate()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("OK: 100.00% line coverage (3/3) and 100.00% branch coverage (4/4)", result.stdout)
            self.assertIn("src/RxDBDotNet/", result.stdout)
            self.assertIn("src/RxDBDotNet.SqlServer/", result.stdout)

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

    def test_fails_when_required_package_root_missing(self) -> None:
        self._write_lcov(
            "SF:src/RxDBDotNet/Sample.cs\n"
            "DA:10,1\n"
            "end_of_record\n"
        )
        result = self._run_gate()
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing-required-root src/RxDBDotNet.SqlServer/", result.stderr)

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

    def test_fails_on_internals_visible_to_or_exclude_from_code_coverage_in_src(self) -> None:
        self._write_lcov(self._perfect_lcov())

        # Csproj InternalsVisibleTo fails closed.
        csproj = self.repo / "src/RxDBDotNet/RxDBDotNet.csproj"
        csproj.write_text(
            "<Project><ItemGroup><InternalsVisibleTo Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
            encoding="utf-8",
        )
        res_ivt = self._run_gate()
        self.assertEqual(res_ivt.returncode, 1)
        self.assertIn("forbidden-attribute InternalsVisibleTo src/RxDBDotNet/RxDBDotNet.csproj:1", res_ivt.stderr)
        csproj.write_text("<Project Sdk=\"Microsoft.NET.Sdk\" />\n", encoding="utf-8")

        # C# ExcludeFromCodeCoverage fails closed.
        cs_file = self.repo / "src/RxDBDotNet.SqlServer/SqlSample.cs"
        cs_file.write_text(
            "[System.Diagnostics.CodeAnalysis.ExcludeFromCodeCoverage]\npublic sealed class SqlSample {}\n",
            encoding="utf-8",
        )
        res_exc = self._run_gate()
        self.assertEqual(res_exc.returncode, 1)
        self.assertIn(
            "forbidden-attribute ExcludeFromCodeCoverage src/RxDBDotNet.SqlServer/SqlSample.cs:1",
            res_exc.stderr,
        )
        cs_file.write_text("namespace RxDBDotNet.SqlServer;\npublic sealed class SqlSample {}\n", encoding="utf-8")

        # Root Directory.Build.props InternalsVisibleTo also fails closed.
        props_file = self.repo / "Directory.Build.props"
        props_file.write_text(
            "<Project><ItemGroup><InternalsVisibleTo Include=\"RxDBDotNet.Tests\" /></ItemGroup></Project>\n",
            encoding="utf-8",
        )
        res_props = self._run_gate()
        self.assertEqual(res_props.returncode, 1)
        self.assertIn("forbidden-attribute InternalsVisibleTo Directory.Build.props:1", res_props.stderr)

    def test_ignores_obj_and_bin_build_outputs_under_src(self) -> None:
        self._write_lcov(self._perfect_lcov())
        obj_file = self.repo / "src/RxDBDotNet/obj/Release/Generated.cs"
        obj_file.parent.mkdir(parents=True, exist_ok=True)
        obj_file.write_text("[ExcludeFromCodeCoverage]\n", encoding="utf-8")

        result = self._run_gate()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_fails_closed_on_malformed_or_empty_lcov(self) -> None:
        for bad_lcov in (
            "",
            "SF:src/RxDBDotNet/Sample.cs\nDA:10,1\n",  # missing end_of_record
            "SF:src/RxDBDotNet/Sample.cs\nDA:bad,1\nend_of_record\n",
            "SF:src/RxDBDotNet/Sample.cs\nBRDA:10,0,0,nan\nend_of_record\n",
            "DA:10,1\nend_of_record\n",
        ):
            self._write_lcov(bad_lcov)
            result = self._run_gate()
            self.assertEqual(result.returncode, 2, f"Expected exit 2 for bad LCOV: {bad_lcov!r}")


if __name__ == "__main__":
    unittest.main()

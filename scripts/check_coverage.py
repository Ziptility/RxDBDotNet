#!/usr/bin/env python3
"""Fail-closed 100.00% line & branch coverage and src/ attribute gate for RxDBDotNet."""

from __future__ import annotations

import argparse
from collections import defaultdict
from dataclasses import dataclass, field
import os
from pathlib import Path
import re
import subprocess
import sys

DEFAULT_LCOV_GLOB = "tests/RxDBDotNet.Tests/TestResults/*/coverage.info"
REQUIRED_SOURCE_ROOTS = (
    "src/RxDBDotNet/",
    "src/RxDBDotNet.SqlServer/",
)
FORBIDDEN_SRC_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("InternalsVisibleTo", re.compile(r"InternalsVisibleTo", re.IGNORECASE)),
    ("ExcludeFromCodeCoverage", re.compile(r"ExcludeFromCodeCoverage", re.IGNORECASE)),
)
IGNORED_SRC_DIRS = frozenset({"bin", "obj"})
_ASCII_UINT_RE = re.compile(r"^[0-9]+$")
_ASCII_NEG_INT_RE = re.compile(r"^-[0-9]+$")


def _parse_ascii_uint(raw: str) -> int | None:
    if not _ASCII_UINT_RE.fullmatch(raw):
        return None
    return int(raw)


def _is_valid_lcov_token(raw: str) -> bool:
    return bool(raw) and not any(ch.isspace() for ch in raw)


@dataclass
class FileCoverage:
    raw_sf: str
    normalized_path: str
    lines: dict[int, int] = field(default_factory=dict)
    branches: list[tuple[int, str, str, int]] = field(default_factory=list)


def _find_repo_root() -> Path:
    completed = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    if completed.returncode != 0:
        raise RuntimeError(
            f"Unable to determine repository root via git: {completed.stderr.strip() or 'git failed'}"
        )
    root = Path(completed.stdout.strip())
    if not root.is_dir():
        raise RuntimeError(f"Repository root does not exist: {root}")
    return root


def normalize_source_path(raw_sf: str, repo_root: Path | None = None) -> str:
    """Normalize SourceLink URLs, OS paths, or relative paths to canonical 'src/...' POSIX form."""
    path = raw_sf.strip().replace("\\", "/")
    if ".." in path.split("/"):
        raise ValueError(f"Invalid SF path (path traversal is not permitted): {raw_sf!r}")
    while path.startswith("./"):
        path = path[2:]

    if repo_root is not None:
        candidates: list[str] = []
        for candidate_root in (Path(os.path.abspath(repo_root)), repo_root.resolve()):
            root_posix = candidate_root.as_posix().rstrip("/")
            if root_posix and root_posix not in candidates:
                candidates.append(root_posix)
        for root_posix in candidates:
            prefix = f"{root_posix}/"
            if path.startswith(prefix):
                return path[len(prefix) :]

    marker = "/src/"
    idx = path.rfind(marker)
    if idx >= 0:
        return path[idx + 1 :]
    return path


def parse_lcov(lcov_path: Path, repo_root: Path | None = None) -> list[FileCoverage]:
    if lcov_path.is_symlink():
        raise ValueError(f"Coverage report must not be a symlink: {lcov_path}")
    if not lcov_path.is_file():
        raise ValueError(f"Coverage report does not exist or is not a regular file: {lcov_path}")

    raw_text = lcov_path.read_text(encoding="utf-8")
    if not raw_text.strip():
        raise ValueError(f"Coverage report is empty: {lcov_path}")

    records: list[FileCoverage] = []
    current: FileCoverage | None = None

    for line_no, raw_line in enumerate(raw_text.splitlines(), start=1):
        line = raw_line.strip()
        if not line:
            continue

        if line.startswith("SF:"):
            if current is not None:
                raise ValueError(
                    f"Malformed LCOV at {lcov_path}:{line_no}: nested SF: before end_of_record"
                )
            sf_value = line[3:].strip()
            if not sf_value:
                raise ValueError(f"Malformed LCOV at {lcov_path}:{line_no}: empty SF: record")
            current = FileCoverage(
                raw_sf=sf_value,
                normalized_path=normalize_source_path(sf_value, repo_root=repo_root),
            )
            continue

        if line == "end_of_record":
            if current is None:
                raise ValueError(
                    f"Malformed LCOV at {lcov_path}:{line_no}: end_of_record without active SF:"
                )
            records.append(current)
            current = None
            continue

        if current is None:
            if line.startswith("TN:"):
                continue
            raise ValueError(
                f"Malformed LCOV at {lcov_path}:{line_no}: unexpected directive outside SF record: {line!r}"
            )

        if line.startswith("DA:"):
            parts = line[3:].split(",")
            if len(parts) not in (2, 3):
                raise ValueError(f"Malformed DA record at {lcov_path}:{line_no}: {line!r}")
            src_line = _parse_ascii_uint(parts[0])
            hits = _parse_ascii_uint(parts[1])
            if src_line is None or hits is None:
                if _ASCII_NEG_INT_RE.fullmatch(parts[0]) or _ASCII_NEG_INT_RE.fullmatch(parts[1]):
                    raise ValueError(f"Invalid DA values at {lcov_path}:{line_no}: {line!r}")
                raise ValueError(f"Malformed DA numbers at {lcov_path}:{line_no}: {line!r}")
            if src_line <= 0:
                raise ValueError(f"Invalid DA values at {lcov_path}:{line_no}: {line!r}")
            if len(parts) == 3 and not _is_valid_lcov_token(parts[2]):
                raise ValueError(f"Malformed DA checksum at {lcov_path}:{line_no}: {line!r}")
            current.lines[src_line] = current.lines.get(src_line, 0) + hits
            continue

        if line.startswith("BRDA:"):
            parts = line[5:].split(",")
            if len(parts) != 4:
                raise ValueError(f"Malformed BRDA record at {lcov_path}:{line_no}: {line!r}")
            src_line = _parse_ascii_uint(parts[0])
            if src_line is None:
                if _ASCII_NEG_INT_RE.fullmatch(parts[0]):
                    raise ValueError(f"Invalid BRDA line number at {lcov_path}:{line_no}: {line!r}")
                raise ValueError(f"Malformed BRDA line number at {lcov_path}:{line_no}: {line!r}")
            block_id, branch_id, taken_raw = parts[1], parts[2], parts[3]
            if not _is_valid_lcov_token(block_id) or not _is_valid_lcov_token(branch_id):
                raise ValueError(f"Malformed BRDA identifiers at {lcov_path}:{line_no}: {line!r}")
            if taken_raw == "-":
                taken = 0
            else:
                parsed_taken = _parse_ascii_uint(taken_raw)
                if parsed_taken is None:
                    if _ASCII_NEG_INT_RE.fullmatch(taken_raw):
                        raise ValueError(f"Invalid BRDA taken count at {lcov_path}:{line_no}: {line!r}")
                    raise ValueError(
                        f"Malformed BRDA taken count at {lcov_path}:{line_no}: {line!r}"
                    )
                taken = parsed_taken
            if src_line <= 0:
                raise ValueError(f"Invalid BRDA line number at {lcov_path}:{line_no}: {line!r}")
            current.branches.append((src_line, block_id, branch_id, taken))
            continue

    if current is not None:
        raise ValueError(f"Malformed LCOV in {lcov_path}: missing final end_of_record")
    if not records:
        raise ValueError(f"Coverage report contains zero SF records: {lcov_path}")

    # Merge any duplicate SF records pointing to the same normalized file path.
    merged: dict[str, FileCoverage] = {}
    for rec in records:
        if rec.normalized_path not in merged:
            merged[rec.normalized_path] = rec
            continue
        existing = merged[rec.normalized_path]
        for ln, hits in rec.lines.items():
            existing.lines[ln] = existing.lines.get(ln, 0) + hits
        branch_totals: dict[tuple[int, str, str], int] = {}
        for ln, blk, br, taken in existing.branches:
            key = (ln, blk, br)
            branch_totals[key] = branch_totals.get(key, 0) + taken
        for ln, blk, br, taken in rec.branches:
            key = (ln, blk, br)
            branch_totals[key] = branch_totals.get(key, 0) + taken
        existing.branches = [(ln, blk, br, taken) for (ln, blk, br), taken in branch_totals.items()]

    return [merged[key] for key in sorted(merged)]


def scan_forbidden_src_attributes(repo_root: Path) -> list[str]:
    src_dir = repo_root / "src"
    if src_dir.is_symlink():
        raise ValueError("Symlink is not permitted in scanned source tree: src")
    if not src_dir.is_dir():
        raise ValueError(f"Source directory does not exist: {src_dir}")

    candidate_files: list[tuple[Path, str]] = []
    for root_file in sorted(repo_root.iterdir()):
        if root_file.suffix.lower() not in {".props", ".targets"}:
            continue
        if root_file.is_symlink():
            raise ValueError(f"Symlink is not permitted in scanned source tree: {root_file.name}")
        if root_file.is_file():
            candidate_files.append((root_file, root_file.name))

    for path in sorted(src_dir.rglob("*")):
        rel_parts = path.relative_to(src_dir).parts
        if any(part in IGNORED_SRC_DIRS for part in rel_parts):
            continue
        rel_posix = Path("src", *rel_parts).as_posix()
        if path.is_symlink():
            raise ValueError(f"Symlink is not permitted in scanned source tree: {rel_posix}")
        if not path.is_file():
            continue
        if path.suffix.lower() not in {".cs", ".csproj", ".props", ".targets"}:
            continue
        candidate_files.append((path, rel_posix))

    violations: list[str] = []
    for path, rel_posix in candidate_files:
        content = path.read_text(encoding="utf-8", errors="replace")
        for line_no, text in enumerate(content.splitlines(), start=1):
            for label, pattern in FORBIDDEN_SRC_PATTERNS:
                if pattern.search(text):
                    violations.append(f"forbidden-attribute {label} {rel_posix}:{line_no}")
    return violations


def resolve_lcov_path(repo_root: Path, explicit_lcov: str | None) -> Path:
    if explicit_lcov is not None:
        if not explicit_lcov.strip():
            raise ValueError("--lcov path must not be empty")
        candidate = Path(explicit_lcov)
        if not candidate.is_absolute():
            candidate = repo_root / candidate
        return candidate

    matches = sorted(repo_root.glob(DEFAULT_LCOV_GLOB))
    if len(matches) != 1:
        raise ValueError(
            f"Expected exactly 1 coverage.info matching '{DEFAULT_LCOV_GLOB}', found {len(matches)}. "
            "Clean tests/RxDBDotNet.Tests/TestResults and re-run dotnet test with --collect:\"XPlat Code Coverage\"."
        )
    return matches[0]


def evaluate_coverage(
    records: list[FileCoverage],
    repo_root: Path,
    required_roots: tuple[str, ...] = REQUIRED_SOURCE_ROOTS,
) -> tuple[list[str], str]:
    violations: list[str] = []

    violations.extend(scan_forbidden_src_attributes(repo_root))

    root_stats: dict[str, list[int]] = {root: [0, 0, 0, 0, 0] for root in required_roots}
    # [file_count, lines_hit, lines_total, branches_hit, branches_total]
    total_lines = 0
    hit_lines = 0
    total_branches = 0
    hit_branches = 0

    for rec in records:
        file_lines_total = len(rec.lines)
        file_lines_hit = sum(1 for hits in rec.lines.values() if hits > 0)
        file_branches_total = len(rec.branches)
        file_branches_hit = sum(1 for _, _, _, taken in rec.branches if taken > 0)

        total_lines += file_lines_total
        hit_lines += file_lines_hit
        total_branches += file_branches_total
        hit_branches += file_branches_hit

        for root in required_roots:
            if rec.normalized_path.startswith(root):
                stats = root_stats[root]
                stats[0] += 1
                stats[1] += file_lines_hit
                stats[2] += file_lines_total
                stats[3] += file_branches_hit
                stats[4] += file_branches_total

        missed_lines = sorted(ln for ln, hits in rec.lines.items() if hits == 0)
        for ln in missed_lines:
            violations.append(f"uncovered-line {rec.normalized_path}:{ln}")

        missed_by_line: dict[int, list[tuple[str, str]]] = defaultdict(list)
        for ln, blk, br, taken in rec.branches:
            if taken == 0:
                missed_by_line[ln].append((blk, br))
        for ln in sorted(missed_by_line):
            details = ", ".join(f"block={blk}/branch={br}" for blk, br in missed_by_line[ln])
            violations.append(f"uncovered-branch {rec.normalized_path}:{ln} ({details})")

    for root in required_roots:
        files_count, _, lines_total, _, _ = root_stats[root]
        if files_count == 0 or lines_total == 0:
            violations.append(f"missing-required-root {root} (files={files_count}, lines={lines_total})")

    if total_lines == 0:
        violations.append("empty-coverage-report (0 instrumented lines)")

    per_root_summary = ", ".join(
        f"{root} ({stats[0]} files, {stats[1]}/{stats[2]} lines, {stats[3]}/{stats[4]} branches)"
        for root, stats in root_stats.items()
    )
    summary = (
        f"OK: 100.00% line coverage ({hit_lines}/{total_lines}) and "
        f"100.00% branch coverage ({hit_branches}/{total_branches}) across {per_root_summary}; "
        "0 InternalsVisibleTo/ExcludeFromCodeCoverage in src/."
    )
    return violations, summary


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Enforce 100.00% line & branch coverage across RxDBDotNet and RxDBDotNet.SqlServer."
    )
    parser.add_argument(
        "--lcov",
        default=None,
        help=f"Path to LCOV coverage.info (default: unique match for {DEFAULT_LCOV_GLOB}).",
    )
    parser.add_argument(
        "--repo-root",
        default=None,
        help="Repository root directory (default: git rev-parse --show-toplevel).",
    )
    args = parser.parse_args(argv)

    try:
        if args.repo_root is not None:
            if not args.repo_root.strip():
                raise ValueError("--repo-root must not be empty")
            repo_root_arg = Path(args.repo_root)
        else:
            repo_root_arg = _find_repo_root()
        if not repo_root_arg.is_dir():
            raise ValueError(f"Repository root does not exist or is not a directory: {repo_root_arg}")
        repo_root = repo_root_arg.resolve()
        lcov_path = resolve_lcov_path(repo_root, args.lcov)
        records = parse_lcov(lcov_path, repo_root=repo_root_arg)
        violations, summary = evaluate_coverage(records, repo_root)
    except (OSError, RuntimeError, ValueError) as exc:
        print(f"coverage-gate-error: {exc}", file=sys.stderr)
        return 2

    if violations:
        print(
            f"FAIL: 100% coverage & public-API hygiene gate failed with {len(violations)} violation(s):",
            file=sys.stderr,
        )
        for item in violations:
            print(f"  - {item}", file=sys.stderr)
        return 1

    print(summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

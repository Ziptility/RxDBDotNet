#!/usr/bin/env python3
"""Fail closed unless tracked .csproj and packages.lock.json files form a 1-to-1 bijection."""

from __future__ import annotations

import os
import stat
import subprocess
import sys

CANONICAL_LOCKFILE_NAME = b"packages.lock.json"
REGULAR_GIT_FILE_MODES = frozenset((b"100644", b"100755"))
OCTAL_DIGITS = frozenset(b"01234567")
HEX_DIGITS = frozenset(b"0123456789abcdef")


def run_git(*arguments: str) -> bytes | None:
    try:
        completed = subprocess.run(
            ["git", *arguments],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    except OSError:
        return None
    return completed.stdout if completed.returncode == 0 else None


def format_path(raw_path: bytes) -> str:
    parts: list[str] = []
    for byte in raw_path:
        if byte == 0x5C:  # backslash
            parts.append("\\\\")
        elif 0x20 <= byte <= 0x7E:
            parts.append(chr(byte))
        else:
            parts.append(f"\\x{byte:02x}")
    return "".join(parts)


def report_error(raw_path: bytes = b".") -> int:
    print(f"guard-error {format_path(raw_path)}")
    return 2


def strip_single_line_ending(raw: bytes) -> bytes:
    if raw.endswith(b"\r\n"):
        return raw[:-2]
    if raw.endswith(b"\n"):
        return raw[:-1]
    return raw


def split_git_path(raw_path: bytes) -> tuple[bytes, bytes]:
    if b"/" in raw_path:
        directory, filename = raw_path.rsplit(b"/", 1)
        return directory, filename
    return b"", raw_path


def is_csproj_name(filename: bytes) -> bool:
    return filename.lower().endswith(b".csproj")


def is_non_canonical_lockfile_name(filename: bytes) -> bool:
    if filename == CANONICAL_LOCKFILE_NAME:
        return False
    lowered = filename.lower()
    return lowered == CANONICAL_LOCKFILE_NAME or (
        lowered.startswith(b"packages.") and lowered.endswith(b".lock.json")
    )


def parse_stage_record(record: bytes) -> tuple[bytes, bytes, bytes] | None:
    if b"\t" not in record:
        return None
    metadata, raw_path = record.split(b"\t", 1)
    fields = metadata.split(b" ")
    if len(fields) != 3:
        return None
    mode, oid, stage = fields
    if len(mode) != 6 or any(byte not in OCTAL_DIGITS for byte in mode):
        return None
    if len(oid) not in (40, 64) or any(byte not in HEX_DIGITS for byte in oid):
        return None
    if stage not in (b"0", b"1", b"2", b"3"):
        return None
    if not raw_path:
        return None
    return mode, stage, raw_path


def tracked_entries() -> tuple[list[tuple[bytes, bytes]] | None, bytes]:
    raw = run_git("ls-files", "--stage", "-z")
    if raw is None or not raw or not raw.endswith(b"\0"):
        return None, b"."

    seen: set[bytes] = set()
    entries: list[tuple[bytes, bytes]] = []
    for record in raw[:-1].split(b"\0"):
        parsed = parse_stage_record(record)
        if parsed is None:
            return None, b"."
        mode, stage, raw_path = parsed
        if any(segment in (b"", b".", b"..") for segment in raw_path.split(b"/")):
            return None, raw_path
        if stage != b"0":
            return None, raw_path
        if raw_path in seen:
            return None, raw_path
        seen.add(raw_path)
        entries.append((raw_path, mode))
    entries.sort(key=lambda entry: entry[0])
    return entries, b"."


def main(argv: list[str] | None = None) -> int:
    arguments = sys.argv[1:] if argv is None else argv
    if arguments:
        return report_error()

    repository_root = run_git("rev-parse", "--show-toplevel")
    if repository_root is None:
        return report_error()

    normalized_root = strip_single_line_ending(repository_root)
    if not normalized_root or b"\0" in normalized_root:
        return report_error()

    try:
        os.chdir(os.fsdecode(normalized_root))
    except (OSError, ValueError):
        return report_error()

    entries, error_path = tracked_entries()
    if entries is None:
        return report_error(error_path)

    csproj_by_dir: dict[bytes, list[bytes]] = {}
    lockfiles_by_dir: dict[bytes, bytes] = {}
    non_canonical_lockfiles: list[bytes] = []
    matched_entries: list[tuple[bytes, bytes]] = []

    for raw_path, mode in entries:
        directory, filename = split_git_path(raw_path)
        if is_csproj_name(filename):
            csproj_by_dir.setdefault(directory, []).append(raw_path)
            matched_entries.append((raw_path, mode))
        elif filename == CANONICAL_LOCKFILE_NAME:
            if directory in lockfiles_by_dir:
                return report_error(raw_path)
            lockfiles_by_dir[directory] = raw_path
            matched_entries.append((raw_path, mode))
        elif is_non_canonical_lockfile_name(filename):
            non_canonical_lockfiles.append(raw_path)
            matched_entries.append((raw_path, mode))

    findings: set[tuple[str, str]] = set()

    for raw_path, mode in matched_entries:
        try:
            metadata = os.lstat(os.fsdecode(raw_path))
        except (OSError, ValueError):
            return report_error(raw_path)
        if mode not in REGULAR_GIT_FILE_MODES or not stat.S_ISREG(metadata.st_mode):
            findings.add(("non-regular-file", format_path(raw_path)))

    for raw_path in non_canonical_lockfiles:
        findings.add(("non-canonical-lockfile", format_path(raw_path)))

    if not csproj_by_dir:
        findings.add(("no-csproj-files", "."))

    for directory, csproj_paths in csproj_by_dir.items():
        if len(csproj_paths) > 1:
            for csproj_path in csproj_paths:
                findings.add(("multiple-csproj-in-dir", format_path(csproj_path)))
        if directory not in lockfiles_by_dir:
            for csproj_path in csproj_paths:
                findings.add(("missing-lockfile", format_path(csproj_path)))

    for directory, lockfile_path in lockfiles_by_dir.items():
        if directory not in csproj_by_dir:
            findings.add(("orphan-lockfile", format_path(lockfile_path)))

    if findings:
        for code, safe_path in sorted(findings):
            print(f"{code} {safe_path}")
        return 1

    project_count = sum(len(project_list) for project_list in csproj_by_dir.values())
    lockfile_count = len(lockfiles_by_dir)
    if project_count != lockfile_count or project_count == 0:
        return report_error()

    print(
        f"OK: {project_count} tracked .csproj file(s) match "
        f"{lockfile_count} tracked packages.lock.json file(s)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Fail closed when tracked Git repository files contain secret-shaped data."""

from __future__ import annotations

import base64
import binascii
import os
import re
import stat
import subprocess
import sys
from collections.abc import Callable, Iterator
from dataclasses import dataclass


@dataclass(frozen=True)
class Rule:
    rule_id: str
    pattern: re.Pattern[bytes]
    match_validator: Callable[[re.Match[bytes]], bool] | None = None


MAX_SELECTED_FILE_BYTES = 25 * 1024 * 1024

OPTIONAL_SOURCE_QUOTE = rb"(?:\\?[\"'])?"
SAFE_PLACEHOLDER_RE = re.compile(
    rb"(?:%[A-Za-z_][A-Za-z0-9_]*%|\$\{[A-Za-z_][A-Za-z0-9_]*\}|"
    rb"<redacted>|\[redacted\]|redacted)",
    flags=re.IGNORECASE,
)
XML_ATTR_NAME = rb"[A-Za-z_:][A-Za-z0-9_.:-]*"
XML_ATTR_VALUE = (
    rb'"[^"]*"'
    rb"|'[^']*'"
    rb'|\\"(?:\\[^"]|[^"\\])*\\"'
    rb"|\\'(?:\\[^']|[^'\\])*\\'"
)
XML_ATTR = XML_ATTR_NAME + rb"\s*=\s*(?:" + XML_ATTR_VALUE + rb")"
XML_ATTR_RE = re.compile(
    rb"(?P<name>" + XML_ATTR_NAME + rb")\s*=\s*(?P<value>" + XML_ATTR_VALUE + rb")"
)


def _unquote_xml_attr_value(raw_value: bytes) -> bytes:
    if raw_value.startswith((b'\\"', b"\\'")):
        return raw_value[2:-2]
    return raw_value[1:-1]


def _is_nuget_cleartext_password(match: re.Match[bytes]) -> bool:
    has_cleartext_key = False
    has_secret_value = False
    for attr in XML_ATTR_RE.finditer(match.group("attrs")):
        name = attr.group("name").lower()
        value = _unquote_xml_attr_value(attr.group("value"))
        if name == b"key":
            if value.lower() == b"cleartextpassword":
                has_cleartext_key = True
        elif name == b"value":
            trimmed = value.strip()
            if trimmed and not SAFE_PLACEHOLDER_RE.fullmatch(trimmed):
                has_secret_value = True
    return has_cleartext_key and has_secret_value


def _is_basic_auth_credential(match: re.Match[bytes]) -> bool:
    token = match.group("token")
    if len(token) % 4 != 0 or SAFE_PLACEHOLDER_RE.fullmatch(token):
        return False
    try:
        decoded = base64.b64decode(token, validate=True)
    except (ValueError, binascii.Error):
        return False
    if base64.b64encode(decoded) != token:
        return False
    try:
        credential = decoded.decode("utf-8")
    except UnicodeDecodeError:
        return False
    if not all(character.isprintable() for character in credential):
        return False
    user, separator, password = credential.partition(":")
    if not separator:
        return False
    return bool(user and password) or len(user) >= 4 or len(password) >= 4


def create_rule(
    rule_id: str,
    pattern: bytes,
    *,
    flags: int = 0,
    match_validator: Callable[[re.Match[bytes]], bool] | None = None,
) -> Rule:
    return Rule(rule_id, re.compile(pattern, flags), match_validator)


RULES = (
    create_rule("google-api-key", rb"(?<![A-Za-z0-9])AIza[0-9A-Za-z_-]{35,}"),
    create_rule(
        "aws-access-key-id",
        rb"(?<![A-Za-z0-9])(?:AKIA|ASIA)[0-9A-Z]{16}(?![A-Za-z0-9])",
    ),
    create_rule(
        "aws-secret-key-assignment",
        rb"(?:(?<![A-Za-z0-9])(?:aws|amazon)[A-Za-z0-9_. -]{0,32}(?:secret|private)"
        rb"[A-Za-z0-9_. -]{0,32}|(?<![A-Za-z0-9])SecretAccessKey"
        rb"(?:[_.-][A-Za-z0-9_.-]{0,31})?(?![A-Za-z0-9]))"
        + OPTIONAL_SOURCE_QUOTE
        + rb"\s*[:=]\s*"
        + OPTIONAL_SOURCE_QUOTE
        + rb"[A-Za-z0-9/+=]{40}"
        rb"(?![A-Za-z0-9/+=])",
        flags=re.IGNORECASE,
    ),
    create_rule(
        "github-token",
        rb"(?<![A-Za-z0-9])(?:gh[pousr]_[A-Za-z0-9]{36,}(?![A-Za-z0-9])"
        rb"|github_pat_[A-Za-z0-9_]{40,}(?![A-Za-z0-9_]))",
    ),
    create_rule(
        "slack-token",
        rb"(?<![A-Za-z0-9])(?:xox[abceprs](?:\.xox[abceprs])?-[0-9A-Za-z-]{10,}"
        rb"|xapp-[0-9A-Za-z-]{10,})(?![A-Za-z0-9-])",
    ),
    create_rule(
        "slack-webhook-url",
        rb"https://hooks\.slack\.com/services/T[A-Z0-9]{8,}/B[A-Z0-9]{8,}/[A-Za-z0-9]{20,}(?![A-Za-z0-9])",
    ),
    create_rule(
        "basic-auth-credential",
        rb"(?<![A-Za-z0-9])Authorization(?:[_.-][A-Za-z0-9_.-]{0,31})?(?![A-Za-z0-9])"
        + OPTIONAL_SOURCE_QUOTE
        + rb"\s*[=:]\s*"
        + OPTIONAL_SOURCE_QUOTE
        + rb"Basic\s+(?P<token>[A-Za-z0-9+/=]{4,})"
        rb"(?![A-Za-z0-9+/=])",
        flags=re.IGNORECASE,
        match_validator=_is_basic_auth_credential,
    ),
    create_rule(
        "nuget-cleartext-password",
        rb"<add(?P<attrs>\s+"
        + XML_ATTR
        + rb"(?:\s*"
        + XML_ATTR
        + rb")*)\s*(?:\\?/)?>",
        flags=re.IGNORECASE,
        match_validator=_is_nuget_cleartext_password,
    ),
    create_rule(
        "private-key-block",
        rb"-----BEGIN (?:[A-Z0-9]+ )?PRIVATE KEY(?: BLOCK)?-----",
    ),
)


def iter_rule_matches(rule: Rule, data: bytes) -> Iterator[re.Match[bytes]]:
    if rule.match_validator is None:
        yield from rule.pattern.finditer(data)
        return

    pos = 0
    data_len = len(data)
    while pos <= data_len:
        match = rule.pattern.search(data, pos)
        if match is None:
            return
        if rule.match_validator(match):
            yield match
            pos = max(match.end(), match.start() + 1)
        else:
            pos = match.start() + 1


def iter_path_views(raw_path: bytes) -> Iterator[tuple[int, bytes]]:
    yield 0, raw_path
    if b"/" not in raw_path:
        return
    seen: set[tuple[int, int]] = {(0, len(raw_path))}
    offset = 0
    for segment in raw_path.split(b"/"):
        end = offset + len(segment)
        if segment:
            if (offset, end) not in seen:
                seen.add((offset, end))
                yield offset, segment
            if offset > 0 and (0, end) not in seen:
                seen.add((0, end))
                yield 0, raw_path[:end]
        offset = end + 1


def rule_matches(rule: Rule, data: bytes) -> bool:
    return any(iter_rule_matches(rule, data))


def path_rule_matches(rule: Rule, raw_path: bytes) -> bool:
    return any(rule_matches(rule, view) for _, view in iter_path_views(raw_path))


def merge_spans(spans: list[tuple[int, int]]) -> list[tuple[int, int]]:
    if not spans:
        return []
    merged: list[tuple[int, int]] = []
    for start, end in sorted(spans):
        if merged and start <= merged[-1][1]:
            merged[-1] = (merged[-1][0], max(merged[-1][1], end))
        else:
            merged.append((start, end))
    return merged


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


def sanitize_path(raw_path: bytes) -> str:
    spans: list[tuple[int, int]] = []
    for offset, view in iter_path_views(raw_path):
        for rule in RULES:
            for match in iter_rule_matches(rule, view):
                spans.append((offset + match.start(), offset + match.end()))

    if spans:
        parts: list[bytes] = []
        cursor = 0
        for start, end in merge_spans(spans):
            parts.append(raw_path[cursor:start])
            parts.append(b"[redacted]")
            cursor = end
        parts.append(raw_path[cursor:])
        redacted = b"".join(parts)
    else:
        redacted = raw_path

    decoded = os.fsdecode(redacted)
    return "".join(
        character
        if character.isascii() and (character.isalnum() or character in "._/-[]")
        else "?"
        for character in decoded
    )


def report_error(raw_path: bytes = b".") -> int:
    print(f"scanner-error {sanitize_path(raw_path)}")
    return 2


def strip_single_line_ending(raw: bytes) -> bytes:
    if raw.endswith(b"\r\n"):
        return raw[:-2]
    if raw.endswith(b"\n"):
        return raw[:-1]
    return raw


def selected_paths() -> list[bytes] | None:
    tracked = run_git("ls-files", "-z")
    if tracked is None or not tracked or not tracked.endswith(b"\0"):
        return None
    records = tracked[:-1].split(b"\0")
    if any(not record for record in records):
        return None
    return sorted(set(records))


def read_selected_file(raw_path: bytes) -> tuple[bytes, bool] | None:
    try:
        metadata = os.lstat(raw_path)
        if stat.S_ISLNK(metadata.st_mode):
            target = os.readlink(raw_path)
            raw_target = target if isinstance(target, bytes) else os.fsencode(target)
            return raw_target, False
        if not stat.S_ISREG(metadata.st_mode):
            return None
        if metadata.st_size > MAX_SELECTED_FILE_BYTES:
            return None
        with open(raw_path, "rb") as selected_file:
            data = selected_file.read(MAX_SELECTED_FILE_BYTES + 1)
        if len(data) > MAX_SELECTED_FILE_BYTES:
            return None
        return data, True
    except (OSError, ValueError):
        return None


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

    paths = selected_paths()
    if not paths:
        return report_error()

    findings: set[tuple[str, str]] = set()
    for raw_path in paths:
        if any(segment in (b"", b".", b"..") for segment in raw_path.split(b"/")):
            return report_error(raw_path)

        selected = read_selected_file(raw_path)
        if selected is None:
            return report_error(raw_path)
        content, is_regular_file = selected

        safe_path: str | None = None
        for rule in RULES:
            content_matches = (
                rule_matches(rule, content)
                if is_regular_file
                else path_rule_matches(rule, content)
            )
            if path_rule_matches(rule, raw_path) or content_matches:
                if safe_path is None:
                    safe_path = sanitize_path(raw_path)
                findings.add((rule.rule_id, safe_path))

    if findings:
        for rule_id, safe_path in sorted(findings):
            print(f"{rule_id} {safe_path}")
        return 1

    print("No tracked secret patterns found.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

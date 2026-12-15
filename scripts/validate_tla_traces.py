#!/usr/bin/env python3
"""Translate RxDBDotNet NDJSON traces to TLA+ and validate them fail-closed with TLC."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

TLA_VERSION = "v1.7.4"
TLA_SHA256 = "936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"
TLC_WORKERS = "1"
TLC_FP = "0"
TLC_SEED = "1"

SCHEMA_VERSION = 1
MAX_TRACE_FILE_BYTES = 10 * 1024 * 1024
MAX_TRACE_EVENTS = 5000

VALID_PERMS = frozenset({"Read", "Create", "Update", "Delete"})
VALID_ACTIONS = frozenset(
    {
        "Pull",
        "PushReadDenied",
        "PushCategorize",
        "PushWriteDenied",
        "PushApply",
        "PushCommit",
        "SubscriptionBroadcast",
        "DeliverSubscription",
        "UncommittedTxBegin",
        "UncommittedTxCommit",
    }
)
VALID_COMMIT_OUTCOMES = frozenset({"Committed", "OccConflict"})
VALID_EXPECTED_FAILURES = frozenset(
    {
        "Deadlock",
        "TraceTypeOK",
        "NoUnauthorizedDisclosure",
        "NoPartialBatchWrite",
        "NoLostCommittedUpdate",
        "CheckpointMonotonicity",
        "NoSkippedDocumentAcrossTies",
        "TraceReachedEnd",
    }
)

_ISO_TIMESTAMP_RE = re.compile(
    r"^(?P<year>\d{4})-(?P<month>\d{2})-(?P<day>\d{2})[Tt]"
    r"(?P<hour>\d{2}):(?P<minute>\d{2}):(?P<second>\d{2})"
    r"(?:\.(?P<fraction>\d{1,7}))?"
    r"(?P<offset>[Zz]|[+-]\d{2}:\d{2})$"
)
_EPOCH_NAIVE = datetime(1, 1, 1)
_MAX_UTC_DELTA = datetime(9999, 12, 31, 23, 59, 59) - _EPOCH_NAIVE
_MAX_UTC_SECONDS = _MAX_UTC_DELTA.days * 86_400 + _MAX_UTC_DELTA.seconds
_SAFE_TLA_STRING_RE = re.compile(r"^[A-Za-z0-9_.:/@-]{0,128}$")
_REQUIRED_SPEC_FILES = (
    "RxDBReplicationCore.tla",
    "TraceValidation.tla",
    "TraceValidation.cfg",
)


class TraceValidationError(ValueError):
    """Fail-closed validation or boundary error for trace translation/execution."""


@dataclass(frozen=True)
class TraceClientConfig:
    name: str
    perms: frozenset[str]
    pull: bool
    subscriber: bool
    sub_topics: frozenset[str]
    sub_unfiltered: bool


@dataclass(frozen=True)
class ParsedTrace:
    scenario: str
    clients: dict[str, TraceClientConfig]
    initial_documents: list[dict[str, object]]
    initial_checkpoints: dict[str, dict[str, object] | None]
    events: list[dict[str, object]]


def _has_control_chars(value: str) -> bool:
    return any(ord(ch) < 0x20 or ord(ch) == 0x7F for ch in value)


def _require_field(mapping: dict[str, object], key: str, label: str) -> object:
    if key not in mapping:
        raise TraceValidationError(f"Missing required field '{label}'")
    return mapping[key]


def _require_non_empty_str(value: object, field_name: str) -> str:
    if not isinstance(value, str) or not value.strip() or _has_control_chars(value):
        raise TraceValidationError(f"Field '{field_name}' must be a non-empty string without ASCII control characters")
    return value


def _require_tla_identifier_str(value: object, field_name: str, *, allow_empty: bool = False) -> str:
    if not isinstance(value, str) or "\x00" in value:
        raise TraceValidationError(f"Field '{field_name}' must be a string without NUL bytes")
    if not allow_empty and not value:
        raise TraceValidationError(f"Field '{field_name}' must not be empty")
    if not _SAFE_TLA_STRING_RE.fullmatch(value):
        raise TraceValidationError(f"Field '{field_name}' contains unsupported characters for TLA+ string: {value!r}")
    return value


def _require_bool(value: object, field_name: str) -> bool:
    if not isinstance(value, bool):
        raise TraceValidationError(f"Field '{field_name}' must be a boolean")
    return value


def _require_int(value: object, field_name: str, *, minimum: int = 0) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < minimum:
        raise TraceValidationError(f"Field '{field_name}' must be an integer >= {minimum}")
    return value


def _require_dict(value: object, field_name: str) -> dict[str, object]:
    if not isinstance(value, dict):
        raise TraceValidationError(f"Field '{field_name}' must be a JSON object")
    return value


def _require_list(value: object, field_name: str) -> list[object]:
    if not isinstance(value, list):
        raise TraceValidationError(f"Field '{field_name}' must be a JSON array")
    return value


def parse_iso8601_to_utc_ticks(raw: object, field_name: str) -> int:
    """Parse an ISO-8601 DateTimeOffset string into exact .NET 100ns UTC ticks."""
    text = _require_non_empty_str(raw, field_name)
    match = _ISO_TIMESTAMP_RE.fullmatch(text)
    if match is None:
        raise TraceValidationError(f"Invalid ISO-8601 timestamp for '{field_name}': {text!r}")

    year = int(match.group("year"))
    month = int(match.group("month"))
    day = int(match.group("day"))
    hour = int(match.group("hour"))
    minute = int(match.group("minute"))
    second = int(match.group("second"))
    fraction_raw = match.group("fraction") or ""
    subsecond_ticks = int(fraction_raw.ljust(7, "0"))

    offset_raw = match.group("offset")
    if offset_raw in ("Z", "z"):
        offset_seconds = 0
    else:
        sign = 1 if offset_raw[0] == "+" else -1
        off_hours = int(offset_raw[1:3])
        off_minutes = int(offset_raw[4:6])
        if off_hours > 14 or off_minutes >= 60 or (off_hours == 14 and off_minutes > 0):
            raise TraceValidationError(f"Invalid timezone offset for '{field_name}': {text!r}")
        offset_seconds = sign * (off_hours * 3600 + off_minutes * 60)

    try:
        naive_dt = datetime(year, month, day, hour, minute, second)
    except ValueError as exc:
        raise TraceValidationError(f"Invalid calendar timestamp for '{field_name}': {text!r}") from exc

    delta = naive_dt - _EPOCH_NAIVE
    whole_seconds = delta.days * 86_400 + delta.seconds - offset_seconds
    if whole_seconds < 0 or whole_seconds > _MAX_UTC_SECONDS:
        raise TraceValidationError(
            f"Timestamp is outside [0001-01-01T00:00:00Z, 9999-12-31T23:59:59Z] for '{field_name}': {text!r}"
        )
    return whole_seconds * 10_000_000 + subsecond_ticks


def _validate_path_arg(raw_path: str, label: str, *, allow_trailing_slash: bool = False) -> Path:
    if not raw_path or not raw_path.strip() or _has_control_chars(raw_path):
        raise TraceValidationError(f"{label} must be a non-empty path without ASCII control characters")
    if raw_path != raw_path.strip():
        raise TraceValidationError(f"{label} must not contain leading or trailing whitespace")
    if os.sep != "\\" and "\\" in raw_path:
        raise TraceValidationError(f"{label} must not contain backslash path separators on POSIX: {raw_path!r}")
    normalized = raw_path.replace("\\", "/")
    if not allow_trailing_slash and normalized.endswith("/"):
        raise TraceValidationError(f"{label} must not end with a trailing path separator: {raw_path!r}")
    trimmed = normalized[:-1] if allow_trailing_slash and normalized.endswith("/") else normalized
    parts = trimmed.split("/")
    # Allow a single leading empty segment for absolute POSIX paths ("/a/b"),
    # and reject all interior empty segments ("a//b"), ".", and "..".
    interior = parts[1:] if trimmed.startswith("/") else parts
    if not interior or any(seg in ("", ".", "..") for seg in interior):
        raise TraceValidationError(f"{label} contains non-canonical or traversal segments: {raw_path!r}")
    return Path(raw_path)


def _assert_regular_non_symlink_file(path: Path, label: str, *, max_bytes: int | None = None) -> bytes:
    try:
        st = os.lstat(path)
    except OSError as exc:
        raise TraceValidationError(f"{label} does not exist or cannot be stat'd: {path}") from exc
    if stat.S_ISLNK(st.st_mode):
        raise TraceValidationError(f"{label} must not be a symlink: {path}")
    if not stat.S_ISREG(st.st_mode):
        raise TraceValidationError(f"{label} must be a regular file: {path}")
    if max_bytes is not None and st.st_size > max_bytes:
        raise TraceValidationError(f"{label} exceeds maximum size of {max_bytes} bytes: {path}")
    flags = (
        os.O_RDONLY
        | getattr(os, "O_NOFOLLOW", 0)
        | getattr(os, "O_NONBLOCK", 0)
        | getattr(os, "O_BINARY", 0)
    )
    try:
        fd = os.open(path, flags)
    except OSError as exc:
        raise TraceValidationError(f"Failed to open {label}: {path}") from exc
    try:
        fmeta = os.fstat(fd)
        if not stat.S_ISREG(fmeta.st_mode):
            raise TraceValidationError(f"{label} must be a regular file: {path}")
        if max_bytes is not None and fmeta.st_size > max_bytes:
            raise TraceValidationError(f"{label} exceeds maximum size of {max_bytes} bytes: {path}")
        with os.fdopen(fd, "rb", closefd=False) as handle:
            data = handle.read() if max_bytes is None else handle.read(max_bytes + 1)
    except TraceValidationError:
        raise
    except OSError as exc:
        raise TraceValidationError(f"Failed to read {label}: {path}") from exc
    finally:
        os.close(fd)
    if max_bytes is not None and len(data) > max_bytes:
        raise TraceValidationError(f"{label} exceeds maximum size of {max_bytes} bytes: {path}")
    return data


def _assert_non_symlink_dir(path: Path, label: str) -> Path:
    try:
        st = os.lstat(path)
    except OSError as exc:
        raise TraceValidationError(f"{label} does not exist or cannot be stat'd: {path}") from exc
    if stat.S_ISLNK(st.st_mode):
        raise TraceValidationError(f"{label} must not be a symlink: {path}")
    if not stat.S_ISDIR(st.st_mode):
        raise TraceValidationError(f"{label} must be a directory: {path}")
    if hasattr(os, "O_DIRECTORY"):
        flags = os.O_RDONLY | os.O_DIRECTORY | getattr(os, "O_NOFOLLOW", 0)
        try:
            fd = os.open(path, flags)
        except OSError as exc:
            raise TraceValidationError(f"Failed to open {label}: {path}") from exc
        try:
            fmeta = os.fstat(fd)
            if not stat.S_ISDIR(fmeta.st_mode):
                raise TraceValidationError(f"{label} must be a directory: {path}")
        finally:
            os.close(fd)
    return path


def _parse_topics(raw_topics: object, field_name: str) -> list[str]:
    if raw_topics is None:
        return []
    items = _require_list(raw_topics, field_name)
    result: list[str] = []
    for idx, item in enumerate(items):
        topic = _require_tla_identifier_str(item, f"{field_name}[{idx}]")
        if topic not in result:
            result.append(topic)
    return result


def parse_ndjson_trace(trace_path: Path) -> ParsedTrace:
    """Parse and fail-closed validate an NDJSON replication protocol trace."""
    raw_bytes = _assert_regular_non_symlink_file(
        trace_path,
        "trace file",
        max_bytes=MAX_TRACE_FILE_BYTES,
    )
    try:
        text = raw_bytes.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise TraceValidationError(f"Trace file is not valid UTF-8: {trace_path}") from exc

    lines = [line for line in text.splitlines() if line.strip()]
    if len(lines) < 2:
        raise TraceValidationError(f"Trace file must contain a header line and at least one event line: {trace_path}")
    if len(lines) - 1 > MAX_TRACE_EVENTS:
        raise TraceValidationError(f"Trace file exceeds maximum {MAX_TRACE_EVENTS} events: {trace_path}")

    try:
        header_obj = json.loads(lines[0])
    except json.JSONDecodeError as exc:
        raise TraceValidationError(f"Malformed JSON in trace header line 1: {exc.msg}") from exc

    header = _require_dict(header_obj, "header")
    if header.get("kind") != "header":
        raise TraceValidationError("Line 1 of trace file must have kind='header'")
    schema_version = header.get("schemaVersion")
    if isinstance(schema_version, bool) or not isinstance(schema_version, int) or schema_version != SCHEMA_VERSION:
        raise TraceValidationError(
            f"Unsupported trace schemaVersion {schema_version!r}; expected {SCHEMA_VERSION}"
        )

    scenario = _require_tla_identifier_str(header.get("scenario"), "header.scenario")
    raw_clients = _require_dict(header.get("clients"), "header.clients")
    if not raw_clients:
        raise TraceValidationError("header.clients must declare at least one client")

    clients: dict[str, TraceClientConfig] = {}
    for raw_name, raw_cfg in raw_clients.items():
        name = _require_tla_identifier_str(raw_name, "header.clients.<key>")
        cfg = _require_dict(raw_cfg, f"header.clients.{name}")
        raw_perms = _require_list(cfg.get("perms"), f"header.clients.{name}.perms")
        perms_set: set[str] = set()
        for idx, perm in enumerate(raw_perms):
            perm_str = _require_non_empty_str(perm, f"header.clients.{name}.perms[{idx}]")
            if perm_str not in VALID_PERMS:
                raise TraceValidationError(f"Unsupported permission {perm_str!r} for client {name!r}")
            perms_set.add(perm_str)
        pull = _require_bool(cfg.get("pull", False), f"header.clients.{name}.pull")
        subscriber = _require_bool(cfg.get("subscriber", False), f"header.clients.{name}.subscriber")
        sub_topics = frozenset(_parse_topics(cfg.get("subTopics", []), f"header.clients.{name}.subTopics"))
        sub_unfiltered = _require_bool(cfg.get("subUnfiltered", False), f"header.clients.{name}.subUnfiltered")
        clients[name] = TraceClientConfig(
            name=name,
            perms=frozenset(perms_set),
            pull=pull,
            subscriber=subscriber,
            sub_topics=sub_topics,
            sub_unfiltered=sub_unfiltered,
        )

    raw_init_docs = _require_list(header.get("initialDocuments", []), "header.initialDocuments")
    initial_documents: list[dict[str, object]] = []
    seen_init_doc_ids: set[str] = set()
    for idx, item in enumerate(raw_init_docs):
        doc = _require_dict(item, f"header.initialDocuments[{idx}]")
        doc_id = _require_non_empty_str(doc.get("id"), f"header.initialDocuments[{idx}].id")
        if doc_id in seen_init_doc_ids:
            raise TraceValidationError(f"Duplicate initial document id: {doc_id!r}")
        seen_init_doc_ids.add(doc_id)
        parse_iso8601_to_utc_ticks(doc.get("updatedAt"), f"header.initialDocuments[{idx}].updatedAt")
        _require_bool(doc.get("isDeleted", False), f"header.initialDocuments[{idx}].isDeleted")
        _parse_topics(doc.get("topics", []), f"header.initialDocuments[{idx}].topics")
        _require_non_empty_str(doc.get("value"), f"header.initialDocuments[{idx}].value")
        initial_documents.append(doc)

    raw_init_cps = _require_dict(header.get("initialCheckpoints", {}), "header.initialCheckpoints")
    initial_checkpoints: dict[str, dict[str, object] | None] = {}
    for raw_client, raw_cp in raw_init_cps.items():
        client_name = _require_tla_identifier_str(raw_client, "header.initialCheckpoints.<key>")
        if client_name not in clients or not clients[client_name].pull:
            raise TraceValidationError(
                f"initialCheckpoints client {client_name!r} must be declared with pull=true"
            )
        if raw_cp is None:
            initial_checkpoints[client_name] = None
        else:
            cp = _require_dict(raw_cp, f"header.initialCheckpoints.{client_name}")
            _require_non_empty_str(cp.get("lastDocumentId"), f"header.initialCheckpoints.{client_name}.lastDocumentId")
            parse_iso8601_to_utc_ticks(cp.get("updatedAt"), f"header.initialCheckpoints.{client_name}.updatedAt")
            initial_checkpoints[client_name] = cp

    events: list[dict[str, object]] = []
    for line_no, raw_line in enumerate(lines[1:], start=2):
        try:
            ev_obj = json.loads(raw_line)
        except json.JSONDecodeError as exc:
            raise TraceValidationError(f"Malformed JSON in trace event line {line_no}: {exc.msg}") from exc
        ev = _require_dict(ev_obj, f"event(line {line_no})")
        if ev.get("kind") != "event":
            raise TraceValidationError(f"Line {line_no} must have kind='event'")
        action = _require_non_empty_str(ev.get("action"), f"event(line {line_no}).action")
        if action not in VALID_ACTIONS:
            raise TraceValidationError(f"Unsupported event action {action!r} at line {line_no}")
        events.append(ev)

    return ParsedTrace(
        scenario=scenario,
        clients=clients,
        initial_documents=initial_documents,
        initial_checkpoints=initial_checkpoints,
        events=events,
    )


def _tla_str(value: str) -> str:
    return f'"{value}"'


def _tla_bool(value: bool) -> str:
    return "TRUE" if value else "FALSE"


def _tla_set(items: list[str]) -> str:
    return "{" + ", ".join(items) + "}"


def _tla_seq(items: list[str]) -> str:
    return "<<" + ", ".join(items) + ">>"


def translate_trace_to_tla(trace: ParsedTrace) -> str:
    """Deterministically normalize an NDJSON trace into a TLA+ TraceData module."""
    doc_ids_raw: set[str] = set()
    timestamps_raw: set[int] = set()
    topics_raw: set[str] = set()
    values_raw: set[str] = set()

    for cfg in trace.clients.values():
        topics_raw.update(cfg.sub_topics)

    for doc in trace.initial_documents:
        doc_ids_raw.add(str(doc["id"]))
        timestamps_raw.add(parse_iso8601_to_utc_ticks(doc["updatedAt"], "initialDocument.updatedAt"))
        topics_raw.update(_parse_topics(doc.get("topics", []), "initialDocument.topics"))
        values_raw.add(str(doc["value"]))

    for cp in trace.initial_checkpoints.values():
        if cp is not None:
            doc_ids_raw.add(str(cp["lastDocumentId"]))
            timestamps_raw.add(parse_iso8601_to_utc_ticks(cp["updatedAt"], "initialCheckpoint.updatedAt"))

    def collect_cp(cp_obj: object, label: str) -> None:
        if cp_obj is None:
            return
        cp = _require_dict(cp_obj, label)
        last_id = _require_field(cp, "lastDocumentId", f"{label}.lastDocumentId")
        upd = _require_field(cp, "updatedAt", f"{label}.updatedAt")
        if last_id is None and upd is None:
            return
        doc_ids_raw.add(_require_non_empty_str(last_id, f"{label}.lastDocumentId"))
        timestamps_raw.add(parse_iso8601_to_utc_ticks(upd, f"{label}.updatedAt"))

    for idx, ev in enumerate(trace.events, start=1):
        action = str(ev["action"])
        if action == "Pull":
            collect_cp(_require_field(ev, "inCp", f"event[{idx}].inCp"), f"event[{idx}].inCp")
            collect_cp(_require_field(ev, "outCp", f"event[{idx}].outCp"), f"event[{idx}].outCp")
            for did in _require_list(
                _require_field(ev, "returnedIds", f"event[{idx}].returnedIds"),
                f"event[{idx}].returnedIds",
            ):
                doc_ids_raw.add(_require_non_empty_str(did, f"event[{idx}].returnedIds[]"))
        elif action == "PushReadDenied":
            for did in _require_list(
                _require_field(ev, "disclosedIds", f"event[{idx}].disclosedIds"),
                f"event[{idx}].disclosedIds",
            ):
                doc_ids_raw.add(_require_non_empty_str(did, f"event[{idx}].disclosedIds[]"))
        elif action == "PushCategorize":
            raw_batch = _require_list(_require_field(ev, "batch", f"event[{idx}].batch"), f"event[{idx}].batch")
            if not raw_batch:
                raise TraceValidationError(f"event[{idx}].batch must not be empty")
            for r_idx, row_obj in enumerate(raw_batch):
                row = _require_dict(row_obj, f"event[{idx}].batch[{r_idx}]")
                doc_ids_raw.add(_require_non_empty_str(row.get("docId"), f"event[{idx}].batch[{r_idx}].docId"))
                values_raw.add(_require_non_empty_str(row.get("newVal"), f"event[{idx}].batch[{r_idx}].newVal"))
                topics_raw.update(_parse_topics(row.get("topics", []), f"event[{idx}].batch[{r_idx}].topics"))
                assumed = _require_field(row, "assumed", f"event[{idx}].batch[{r_idx}].assumed")
                if assumed is not None:
                    a_dict = _require_dict(assumed, f"event[{idx}].batch[{r_idx}].assumed")
                    values_raw.add(_require_non_empty_str(a_dict.get("value"), f"event[{idx}].batch[{r_idx}].assumed.value"))
                    timestamps_raw.add(
                        parse_iso8601_to_utc_ticks(
                            a_dict.get("updatedAt"), f"event[{idx}].batch[{r_idx}].assumed.updatedAt"
                        )
                    )
            for key in ("conflictIds", "createIds", "updateIds"):
                for did in _require_list(_require_field(ev, key, f"event[{idx}].{key}"), f"event[{idx}].{key}"):
                    doc_ids_raw.add(_require_non_empty_str(did, f"event[{idx}].{key}[]"))
        elif action == "PushApply":
            raw_staged = _require_list(
                _require_field(ev, "stagedWrites", f"event[{idx}].stagedWrites"),
                f"event[{idx}].stagedWrites",
            )
            if not raw_staged:
                raise TraceValidationError(f"event[{idx}].stagedWrites must not be empty")
            for did in raw_staged:
                doc_ids_raw.add(_require_non_empty_str(did, f"event[{idx}].stagedWrites[]"))
        elif action == "PushWriteDenied":
            for did in _require_list(
                _require_field(ev, "stagedWrites", f"event[{idx}].stagedWrites"),
                f"event[{idx}].stagedWrites",
            ):
                doc_ids_raw.add(_require_non_empty_str(did, f"event[{idx}].stagedWrites[]"))
        elif action == "PushCommit":
            outcome = _require_non_empty_str(ev.get("outcome"), f"event[{idx}].outcome")
            if outcome not in VALID_COMMIT_OUTCOMES:
                raise TraceValidationError(f"Unsupported PushCommit outcome {outcome!r} in event[{idx}]")
            if outcome == "Committed":
                timestamps_raw.add(parse_iso8601_to_utc_ticks(ev.get("commitTs"), f"event[{idx}].commitTs"))
            else:
                for did in _require_list(
                    _require_field(ev, "returnedConflictIds", f"event[{idx}].returnedConflictIds"),
                    f"event[{idx}].returnedConflictIds",
                ):
                    doc_ids_raw.add(_require_non_empty_str(did, f"event[{idx}].returnedConflictIds[]"))
        elif action == "SubscriptionBroadcast":
            for d_idx, doc_obj in enumerate(
                _require_list(_require_field(ev, "docs", f"event[{idx}].docs"), f"event[{idx}].docs")
            ):
                doc = _require_dict(doc_obj, f"event[{idx}].docs[{d_idx}]")
                doc_ids_raw.add(_require_non_empty_str(doc.get("id"), f"event[{idx}].docs[{d_idx}].id"))
                values_raw.add(_require_non_empty_str(doc.get("value"), f"event[{idx}].docs[{d_idx}].value"))
                topics_raw.update(_parse_topics(doc.get("topics", []), f"event[{idx}].docs[{d_idx}].topics"))
        elif action == "DeliverSubscription":
            for d_idx, doc_obj in enumerate(
                _require_list(
                    _require_field(ev, "deliveredDocs", f"event[{idx}].deliveredDocs"),
                    f"event[{idx}].deliveredDocs",
                )
            ):
                doc = _require_dict(doc_obj, f"event[{idx}].deliveredDocs[{d_idx}]")
                doc_ids_raw.add(_require_non_empty_str(doc.get("id"), f"event[{idx}].deliveredDocs[{d_idx}].id"))
                topics_raw.update(_parse_topics(doc.get("topics", []), f"event[{idx}].deliveredDocs[{d_idx}].topics"))
        elif action == "UncommittedTxBegin":
            doc_ids_raw.add(_require_non_empty_str(ev.get("docId"), f"event[{idx}].docId"))
            timestamps_raw.add(parse_iso8601_to_utc_ticks(ev.get("stampedTs"), f"event[{idx}].stampedTs"))
        elif action == "UncommittedTxCommit":
            doc_ids_raw.add(_require_non_empty_str(ev.get("docId"), f"event[{idx}].docId"))
            values_raw.add(_require_non_empty_str(ev.get("newVal"), f"event[{idx}].newVal"))
            topics_raw.update(_parse_topics(ev.get("topics", []), f"event[{idx}].topics"))

    # Preserve exact ordinal GUID string order: doc_id_map[a] < doc_id_map[b] <=> a < b.
    sorted_doc_ids = sorted(doc_ids_raw)
    doc_id_map: dict[str, int] = {raw: i for i, raw in enumerate(sorted_doc_ids, start=1)}
    if not doc_id_map:
        doc_id_map["__sentinel__"] = 1

    sorted_ticks = sorted(timestamps_raw)
    ts_map: dict[int, int] = {tick: i for i, tick in enumerate(sorted_ticks, start=1)}
    max_clock = max(len(ts_map), 1)

    sorted_values = sorted(values_raw)
    val_map: dict[str, int] = {val: i for i, val in enumerate(sorted_values, start=1)}
    max_val = max(len(val_map), 1)

    sorted_topics = sorted(topics_raw)

    # Track committed document state history strictly from initial documents and committed events
    # (never reading ev.conflictIds) so assumedMasterState resolves deterministically to its
    # historical version number or an unmatched sentinel version. Exact 7-digit UTC ticks take
    # priority; millisecond-truncated document timestamps (emitted by GraphQL's standard DateTime
    # scalar on document fields, matching ReplicatedDocument.TruncateToMilliseconds) fall back to
    # millisecond-bucket lookup while checkpoints and commitTs remain strictly 7-digit 100ns ticks.
    doc_history: dict[int, dict[tuple[int, int, bool], int]] = {d: {} for d in doc_id_map.values()}
    doc_history_ms: dict[int, dict[tuple[int, int, bool], int]] = {d: {} for d in doc_id_map.values()}
    doc_current_ver: dict[int, int] = {d: 0 for d in doc_id_map.values()}
    # Count upper bound on versions (initial + every push commit + every uncommitted tx commit + 2).
    max_ver = (
        len(trace.initial_documents)
        + sum(
            1
            for ev in trace.events
            if ev["action"] in ("PushCommit", "UncommittedTxCommit", "SubscriptionBroadcast")
        )
        + 3
    )
    mismatch_ver = max_ver

    init_store_entries: dict[int, str] = {}
    init_clock = 0
    for doc in trace.initial_documents:
        d = doc_id_map[str(doc["id"])]
        raw_ticks = parse_iso8601_to_utc_ticks(doc["updatedAt"], "initialDocument.updatedAt")
        ts = ts_map[raw_ticks]
        val = val_map[str(doc["value"])]
        is_del = bool(doc.get("isDeleted", False))
        topics = _parse_topics(doc.get("topics", []), "initialDocument.topics")
        doc_current_ver[d] = 1
        doc_history[d][(val, raw_ticks, is_del)] = 1
        doc_history_ms[d][(val, raw_ticks // 10_000, is_del)] = 1
        init_clock = max(init_clock, ts)
        init_store_entries[d] = (
            f"[ver |-> 1, baseVer |-> 0, prevVer |-> 0, val |-> {val}, "
            f"isDeleted |-> {_tla_bool(is_del)}, updatedAt |-> {ts}, "
            f"topics |-> {_tla_set([_tla_str(t) for t in sorted(topics)])}]"
        )

    # Track staged rows per client strictly for mapping PushCommit -> committed (val, ticks, del) history.
    staged_rows_by_client: dict[str, list[tuple[int, int, bool]]] = {}
    open_uncommitted_ticks: dict[int, int] = {}

    def format_cp(cp_obj: object, label: str) -> str:
        if cp_obj is None:
            return "ZeroCp"
        cp = _require_dict(cp_obj, label)
        last_id = _require_field(cp, "lastDocumentId", f"{label}.lastDocumentId")
        upd = _require_field(cp, "updatedAt", f"{label}.updatedAt")
        if last_id is None and upd is None:
            return "ZeroCp"
        d = doc_id_map[_require_non_empty_str(last_id, f"{label}.lastDocumentId")]
        ts = ts_map[parse_iso8601_to_utc_ticks(upd, f"{label}.updatedAt")]
        return f"[updatedAt |-> {ts}, id |-> {d}]"

    def require_known_client(raw_client: object, label: str) -> str:
        c = _require_tla_identifier_str(raw_client, label)
        if c not in trace.clients:
            raise TraceValidationError(f"Undeclared client {c!r} in {label}")
        return c

    tla_events: list[str] = []
    for idx, ev in enumerate(trace.events, start=1):
        action = str(ev["action"])
        if action == "Pull":
            c = require_known_client(ev.get("client"), f"event[{idx}].client")
            limit = _require_int(ev.get("limit"), f"event[{idx}].limit", minimum=1)
            in_cp = format_cp(_require_field(ev, "inCp", f"event[{idx}].inCp"), f"event[{idx}].inCp")
            out_cp = format_cp(_require_field(ev, "outCp", f"event[{idx}].outCp"), f"event[{idx}].outCp")
            ret_ids = [
                str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].returnedIds[]")])
                for did in _require_list(
                    _require_field(ev, "returnedIds", f"event[{idx}].returnedIds"),
                    f"event[{idx}].returnedIds",
                )
            ]
            tla_events.append(
                f'[action |-> "Pull", client |-> {_tla_str(c)}, limit |-> {limit}, '
                f'inCp |-> {in_cp}, outCp |-> {out_cp}, returnedIds |-> {_tla_seq(ret_ids)}]'
            )
        elif action == "PushReadDenied":
            c = require_known_client(ev.get("client"), f"event[{idx}].client")
            disclosed = [
                str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].disclosedIds[]")])
                for did in _require_list(
                    _require_field(ev, "disclosedIds", f"event[{idx}].disclosedIds"),
                    f"event[{idx}].disclosedIds",
                )
            ]
            tla_events.append(
                f'[action |-> "PushReadDenied", client |-> {_tla_str(c)}, '
                f'disclosedIds |-> {_tla_set(disclosed)}]'
            )
        elif action == "PushCategorize":
            c = require_known_client(ev.get("client"), f"event[{idx}].client")
            batch_strs: list[str] = []
            client_staged_candidates: list[tuple[int, int, bool]] = []
            for r_idx, row_obj in enumerate(
                _require_list(_require_field(ev, "batch", f"event[{idx}].batch"), f"event[{idx}].batch")
            ):
                row = _require_dict(row_obj, f"event[{idx}].batch[{r_idx}]")
                d = doc_id_map[_require_non_empty_str(row.get("docId"), f"event[{idx}].batch[{r_idx}].docId")]
                new_val = val_map[_require_non_empty_str(row.get("newVal"), f"event[{idx}].batch[{r_idx}].newVal")]
                is_del = _require_bool(row.get("del", False), f"event[{idx}].batch[{r_idx}].del")
                topics = sorted(_parse_topics(row.get("topics", []), f"event[{idx}].batch[{r_idx}].topics"))
                assumed_raw = _require_field(row, "assumed", f"event[{idx}].batch[{r_idx}].assumed")
                if assumed_raw is None:
                    assumed_str = "NoDoc"
                else:
                    a_dict = _require_dict(assumed_raw, f"event[{idx}].batch[{r_idx}].assumed")
                    a_val = val_map[_require_non_empty_str(a_dict.get("value"), f"event[{idx}].batch[{r_idx}].assumed.value")]
                    a_raw_ticks = parse_iso8601_to_utc_ticks(
                        a_dict.get("updatedAt"), f"event[{idx}].batch[{r_idx}].assumed.updatedAt"
                    )
                    a_del = _require_bool(a_dict.get("isDeleted", False), f"event[{idx}].batch[{r_idx}].assumed.isDeleted")
                    a_ver = doc_history[d].get((a_val, a_raw_ticks, a_del))
                    if a_ver is None and a_raw_ticks % 10_000 == 0:
                        a_ver = doc_history_ms[d].get((a_val, a_raw_ticks // 10_000, a_del))
                    if a_ver is None:
                        a_ver = mismatch_ver
                    assumed_str = f"[ver |-> {a_ver}, val |-> {a_val}, isDeleted |-> {_tla_bool(a_del)}]"
                batch_strs.append(
                    f"[docId |-> {d}, assumed |-> {assumed_str}, newVal |-> {new_val}, "
                    f"del |-> {_tla_bool(is_del)}, topics |-> {_tla_set([_tla_str(t) for t in topics])}]"
                )
                client_staged_candidates.append((d, new_val, is_del))
            conflict_ids = [
                str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].conflictIds[]")])
                for did in _require_list(
                    _require_field(ev, "conflictIds", f"event[{idx}].conflictIds"),
                    f"event[{idx}].conflictIds",
                )
            ]
            create_ids = [
                str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].createIds[]")])
                for did in _require_list(
                    _require_field(ev, "createIds", f"event[{idx}].createIds"),
                    f"event[{idx}].createIds",
                )
            ]
            update_ids = [
                str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].updateIds[]")])
                for did in _require_list(
                    _require_field(ev, "updateIds", f"event[{idx}].updateIds"),
                    f"event[{idx}].updateIds",
                )
            ]
            staged_rows_by_client[c] = client_staged_candidates if not conflict_ids else []
            tla_events.append(
                f'[action |-> "PushCategorize", client |-> {_tla_str(c)}, '
                f'batch |-> {_tla_seq(batch_strs)}, '
                f'conflictIds |-> {_tla_set(conflict_ids)}, '
                f'createIds |-> {_tla_seq(create_ids)}, '
                f'updateIds |-> {_tla_seq(update_ids)}]'
            )
        elif action == "PushWriteDenied":
            c = require_known_client(ev.get("client"), f"event[{idx}].client")
            staged = [
                str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].stagedWrites[]")])
                for did in _require_list(
                    _require_field(ev, "stagedWrites", f"event[{idx}].stagedWrites"),
                    f"event[{idx}].stagedWrites",
                )
            ]
            staged_rows_by_client.pop(c, None)
            tla_events.append(
                f'[action |-> "PushWriteDenied", client |-> {_tla_str(c)}, '
                f'stagedWrites |-> {_tla_seq(staged)}]'
            )
        elif action == "PushApply":
            c = require_known_client(ev.get("client"), f"event[{idx}].client")
            staged = [
                str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].stagedWrites[]")])
                for did in _require_list(
                    _require_field(ev, "stagedWrites", f"event[{idx}].stagedWrites"),
                    f"event[{idx}].stagedWrites",
                )
            ]
            tla_events.append(
                f'[action |-> "PushApply", client |-> {_tla_str(c)}, '
                f'stagedWrites |-> {_tla_seq(staged)}]'
            )
        elif action == "PushCommit":
            c = require_known_client(ev.get("client"), f"event[{idx}].client")
            outcome = str(ev["outcome"])
            if outcome == "Committed":
                commit_raw_ticks = parse_iso8601_to_utc_ticks(ev.get("commitTs"), f"event[{idx}].commitTs")
                commit_ts = ts_map[commit_raw_ticks]
                for d, new_val, is_del in staged_rows_by_client.pop(c, []):
                    doc_current_ver[d] += 1
                    doc_history[d][(new_val, commit_raw_ticks, is_del)] = doc_current_ver[d]
                    doc_history_ms[d][(new_val, commit_raw_ticks // 10_000, is_del)] = doc_current_ver[d]
                tla_events.append(
                    f'[action |-> "PushCommit", client |-> {_tla_str(c)}, '
                    f'outcome |-> "Committed", commitTs |-> {commit_ts}, returnedConflictIds |-> {{}}]'
                )
            else:
                staged_rows_by_client.pop(c, None)
                ret_conflicts = [
                    str(doc_id_map[_require_non_empty_str(did, f"event[{idx}].returnedConflictIds[]")])
                    for did in _require_list(
                        _require_field(ev, "returnedConflictIds", f"event[{idx}].returnedConflictIds"),
                        f"event[{idx}].returnedConflictIds",
                    )
                ]
                tla_events.append(
                    f'[action |-> "PushCommit", client |-> {_tla_str(c)}, '
                    f'outcome |-> "OccConflict", commitTs |-> 0, '
                    f'returnedConflictIds |-> {_tla_set(ret_conflicts)}]'
                )
        elif action == "SubscriptionBroadcast":
            docs_tla: list[str] = []
            for d_idx, doc_obj in enumerate(
                _require_list(_require_field(ev, "docs", f"event[{idx}].docs"), f"event[{idx}].docs")
            ):
                doc = _require_dict(doc_obj, f"event[{idx}].docs[{d_idx}]")
                d = doc_id_map[_require_non_empty_str(doc.get("id"), f"event[{idx}].docs[{d_idx}].id")]
                val = val_map[_require_non_empty_str(doc.get("value"), f"event[{idx}].docs[{d_idx}].value")]
                is_del = _require_bool(doc.get("isDeleted", False), f"event[{idx}].docs[{d_idx}].isDeleted")
                topics = sorted(_parse_topics(doc.get("topics", []), f"event[{idx}].docs[{d_idx}].topics"))
                ver = max(doc_current_ver[d], 1)
                docs_tla.append(
                    f"[id |-> {d}, ver |-> {ver}, val |-> {val}, isDeleted |-> {_tla_bool(is_del)}, "
                    f"topics |-> {_tla_set([_tla_str(t) for t in topics])}]"
                )
            tla_events.append(f'[action |-> "SubscriptionBroadcast", docs |-> {_tla_set(docs_tla)}]')
        elif action == "DeliverSubscription":
            c = require_known_client(ev.get("client"), f"event[{idx}].client")
            delivered_tla: list[str] = []
            for d_idx, doc_obj in enumerate(
                _require_list(
                    _require_field(ev, "deliveredDocs", f"event[{idx}].deliveredDocs"),
                    f"event[{idx}].deliveredDocs",
                )
            ):
                doc = _require_dict(doc_obj, f"event[{idx}].deliveredDocs[{d_idx}]")
                d = doc_id_map[_require_non_empty_str(doc.get("id"), f"event[{idx}].deliveredDocs[{d_idx}].id")]
                topics = sorted(_parse_topics(doc.get("topics", []), f"event[{idx}].deliveredDocs[{d_idx}].topics"))
                delivered_tla.append(f"[id |-> {d}, topics |-> {_tla_set([_tla_str(t) for t in topics])}]")
            tla_events.append(
                f'[action |-> "DeliverSubscription", client |-> {_tla_str(c)}, '
                f'deliveredDocs |-> {_tla_set(delivered_tla)}]'
            )
        elif action == "UncommittedTxBegin":
            d = doc_id_map[_require_non_empty_str(ev.get("docId"), f"event[{idx}].docId")]
            stamped_raw_ticks = parse_iso8601_to_utc_ticks(ev.get("stampedTs"), f"event[{idx}].stampedTs")
            stamped_ts = ts_map[stamped_raw_ticks]
            open_uncommitted_ticks[d] = stamped_raw_ticks
            tla_events.append(
                f'[action |-> "UncommittedTxBegin", docId |-> {d}, stampedTs |-> {stamped_ts}]'
            )
        elif action == "UncommittedTxCommit":
            d = doc_id_map[_require_non_empty_str(ev.get("docId"), f"event[{idx}].docId")]
            new_val = val_map[_require_non_empty_str(ev.get("newVal"), f"event[{idx}].newVal")]
            is_del = _require_bool(ev.get("del", False), f"event[{idx}].del")
            topics = sorted(_parse_topics(ev.get("topics", []), f"event[{idx}].topics"))
            raw_ticks = open_uncommitted_ticks.pop(d, None)
            if raw_ticks is not None:
                doc_current_ver[d] += 1
                doc_history[d][(new_val, raw_ticks, is_del)] = doc_current_ver[d]
                doc_history_ms[d][(new_val, raw_ticks // 10_000, is_del)] = doc_current_ver[d]
            tla_events.append(
                f'[action |-> "UncommittedTxCommit", docId |-> {d}, newVal |-> {new_val}, '
                f'del |-> {_tla_bool(is_del)}, topics |-> {_tla_set([_tla_str(t) for t in topics])}]'
            )

    sorted_clients = sorted(trace.clients)
    pull_clients = [c for c in sorted_clients if trace.clients[c].pull]
    subscribers = [c for c in sorted_clients if trace.clients[c].subscriber]

    def case_expr(mapping: dict[str, str], default_expr: str) -> str:
        if not mapping:
            return default_expr
        arms = [f'c = {_tla_str(k)} -> {v}' for k, v in mapping.items()]
        return "CASE " + "\n      [] ".join(arms) + f"\n      [] OTHER -> {default_expr}"

    perms_case = case_expr(
        {c: _tla_set([_tla_str(p) for p in sorted(trace.clients[c].perms)]) for c in sorted_clients},
        "{}",
    )
    sub_topics_case = case_expr(
        {c: _tla_set([_tla_str(t) for t in sorted(trace.clients[c].sub_topics)]) for c in sorted_clients},
        "{}",
    )
    sub_unfiltered_case = case_expr(
        {c: _tla_bool(trace.clients[c].sub_unfiltered) for c in sorted_clients},
        "FALSE",
    )

    store_cases: list[str] = []
    for d in sorted(doc_id_map.values()):
        if d in init_store_entries:
            store_cases.append(f"IF d = {d} THEN {init_store_entries[d]}")
    if store_cases:
        init_store_expr = "[d \\in DocIds |-> " + " ELSE ".join(store_cases) + " ELSE NoDoc]"
    else:
        init_store_expr = "[d \\in DocIds |-> NoDoc]"

    init_cp_arms = [
        f"c = {_tla_str(c)} -> {format_cp(trace.initial_checkpoints.get(c), f'initialCheckpoints.{c}')}"
        for c in pull_clients
    ]
    if init_cp_arms:
        init_cp_expr = (
            "[c \\in PullClients |-> CASE "
            + " [] ".join(init_cp_arms)
            + " [] OTHER -> ZeroCp]"
        )
    else:
        init_cp_expr = "[c \\in PullClients |-> ZeroCp]"

    # Initialize pulledVer and clientLocal consistently with any non-zero initial checkpoint:
    # documents already at or behind a client's initial checkpoint are already synced.
    init_pulled_ver_expr = (
        "[c \\in PullClients |-> [d \\in DocIds |-> "
        "IF InitStore[d] # NoDoc /\\ CpLeq([updatedAt |-> InitStore[d].updatedAt, id |-> d], InitClientCp[c]) "
        "THEN InitStore[d].ver ELSE 0]]"
    )
    init_client_local_expr = (
        "[c \\in PullClients |-> [d \\in DocIds |-> "
        "IF InitStore[d] # NoDoc /\\ CpLeq([updatedAt |-> InitStore[d].updatedAt, id |-> d], InitClientCp[c]) "
        "THEN ClientDoc(InitStore[d]) ELSE NoDoc]]"
    )

    events_block = ",\n    ".join(tla_events)
    lines = [
        "------------------------------ MODULE TraceData ------------------------------",
        f"(* Auto-generated deterministically from scenario: {trace.scenario} *)",
        "EXTENDS Naturals, Sequences, FiniteSets, RxDBReplicationCore",
        "",
        f"DocIds == 1..{len(doc_id_map)}",
        f"Clients == {_tla_set([_tla_str(c) for c in sorted_clients])}",
        f"PullClients == {_tla_set([_tla_str(c) for c in pull_clients])}",
        f"Subscribers == {_tla_set([_tla_str(c) for c in subscribers])}",
        f"Topics == {_tla_set([_tla_str(t) for t in sorted_topics])}",
        f"MaxClock == {max_clock}",
        f"MaxVer == {max_ver}",
        f"MaxVal == {max_val}",
        "",
        "ClientPerms(c) ==",
        f"    {perms_case}",
        "",
        "ClientSubTopics(c) ==",
        f"    {sub_topics_case}",
        "",
        "ClientSubUnfiltered(c) ==",
        f"    {sub_unfiltered_case}",
        "",
        f"InitStore == {init_store_expr}",
        f"InitClock == {init_clock}",
        f"InitClientCp == {init_cp_expr}",
        f"InitPulledVer == {init_pulled_ver_expr}",
        f"InitClientLocal == {init_client_local_expr}",
        "",
        "Trace == <<",
        f"    {events_block}",
        ">>",
        "",
        "=============================================================================",
        "",
    ]
    return "\n".join(lines)


def resolve_and_verify_tla_jar(explicit_jar: str | None) -> Path:
    """Resolve the pinned tla2tools.jar and verify its SHA-256 digest fail-closed."""
    if explicit_jar is not None:
        jar_path = _validate_path_arg(explicit_jar, "--tla-jar")
    elif os.environ.get("TLA2TOOLS_CACHE"):
        jar_path = _validate_path_arg(os.environ["TLA2TOOLS_CACHE"], "TLA2TOOLS_CACHE")
    else:
        xdg_cache = os.environ.get("XDG_CACHE_HOME", "")
        home_dir = os.environ.get("HOME", "")
        if xdg_cache:
            base_dir = _validate_path_arg(xdg_cache, "XDG_CACHE_HOME", allow_trailing_slash=True)
            jar_path = base_dir / "rxdbdotnet" / f"tla2tools-{TLA_VERSION}.jar"
        elif home_dir:
            base_dir = _validate_path_arg(home_dir, "HOME", allow_trailing_slash=True)
            jar_path = base_dir / ".cache" / "rxdbdotnet" / f"tla2tools-{TLA_VERSION}.jar"
        else:
            raise TraceValidationError("Either --tla-jar, TLA2TOOLS_CACHE, XDG_CACHE_HOME, or HOME must be set")

    jar_bytes = _assert_regular_non_symlink_file(jar_path, "tla2tools.jar")
    actual_sha = hashlib.sha256(jar_bytes).hexdigest()
    if actual_sha != TLA_SHA256:
        raise TraceValidationError(
            f"SHA-256 mismatch for {jar_path}: expected {TLA_SHA256}, got {actual_sha}"
        )
    return Path(os.path.abspath(jar_path))


def run_tlc_on_trace(
    tla_module_text: str,
    spec_dir: Path,
    tla_jar: Path,
    *,
    expect_failure: str | None = None,
) -> tuple[bool, str]:
    """Execute pinned TLC against TraceValidation.tla with generated TraceData.tla."""
    if shutil.which("java") is None:
        raise TraceValidationError("java (JDK 17+) is required on PATH to run TLC trace validation")

    tla_jar_abs = Path(os.path.abspath(tla_jar))
    spec_contents = {
        required: _assert_regular_non_symlink_file(spec_dir / required, f"spec file {required}")
        for required in _REQUIRED_SPEC_FILES
    }

    try:
        with tempfile.TemporaryDirectory(prefix="rxdb_tla_trace_") as tmp_dir_str:
            work_dir = Path(os.path.abspath(tmp_dir_str))
            for required, content in spec_contents.items():
                (work_dir / required).write_bytes(content)
            (work_dir / "TraceData.tla").write_text(tla_module_text, encoding="utf-8")
            meta_dir = work_dir / "meta"

            completed = subprocess.run(
                [
                    "java",
                    "-XX:+UseParallelGC",
                    "-cp",
                    str(tla_jar_abs),
                    "tlc2.TLC",
                    "-workers",
                    TLC_WORKERS,
                    "-fp",
                    TLC_FP,
                    "-seed",
                    TLC_SEED,
                    "-cleanup",
                    "-metadir",
                    str(meta_dir),
                    "-config",
                    str(work_dir / "TraceValidation.cfg"),
                    str(work_dir / "TraceValidation.tla"),
                ],
                cwd=str(work_dir),
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                check=False,
            )
    except OSError as exc:
        raise TraceValidationError(f"Failed to execute TLC trace validation: {exc}") from exc

    output = completed.stdout
    rc = completed.returncode

    if expect_failure is None:
        if rc == 0 and "Model checking completed. No error has been found." in output:
            return True, output
        return False, output

    if expect_failure == "Deadlock":
        ok = rc == 11 and "Error: Deadlock reached." in output
        return ok, output

    if expect_failure == "TraceReachedEnd":
        ok = rc == 13 and "Error: Temporal properties were violated." in output
        return ok, output

    expected_line = f"Error: Invariant {expect_failure} is violated."
    ok = rc == 12 and expected_line in output
    return ok, output


def _default_spec_dir() -> Path:
    return Path(__file__).resolve().parent.parent / "formal" / "replication-protocol"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Validate RxDBDotNet NDJSON runtime traces against RxDBReplicationCore/TraceValidation via TLC."
    )
    parser.add_argument(
        "traces",
        nargs="+",
        help="One or more NDJSON trace files to validate.",
    )
    parser.add_argument(
        "--spec-dir",
        default=None,
        help="Path to directory containing RxDBReplicationCore.tla, TraceValidation.tla, and TraceValidation.cfg.",
    )
    parser.add_argument(
        "--tla-jar",
        default=None,
        help="Path to pinned tla2tools-v1.7.4.jar (SHA-256 verified fail-closed).",
    )
    parser.add_argument(
        "--translate-only",
        action="store_true",
        help="Validate NDJSON schema and translate to TraceData.tla without invoking Java/TLC.",
    )
    parser.add_argument(
        "--expect-failure",
        default=None,
        help="Expect TLC to reject the trace with a specific failure (Deadlock, TraceReachedEnd, or invariant name).",
    )

    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:
        return int(exc.code) if isinstance(exc.code, int) else 2

    try:
        if args.expect_failure is not None:
            if args.translate_only:
                raise TraceValidationError("--expect-failure cannot be combined with --translate-only")
            if args.expect_failure not in VALID_EXPECTED_FAILURES:
                raise TraceValidationError(
                    f"Unsupported --expect-failure value {args.expect_failure!r}; "
                    f"expected one of {sorted(VALID_EXPECTED_FAILURES)}"
                )

        spec_dir = (
            _assert_non_symlink_dir(
                _validate_path_arg(args.spec_dir, "--spec-dir", allow_trailing_slash=True),
                "--spec-dir",
            )
            if args.spec_dir is not None
            else _assert_non_symlink_dir(_default_spec_dir(), "default spec directory")
        )
        if args.translate_only:
            tla_jar = resolve_and_verify_tla_jar(args.tla_jar) if args.tla_jar is not None else None
        else:
            tla_jar = resolve_and_verify_tla_jar(args.tla_jar)

        trace_paths = [_validate_path_arg(raw, "trace file") for raw in args.traces]

        for trace_path in trace_paths:
            parsed = parse_ndjson_trace(trace_path)
            tla_text = translate_trace_to_tla(parsed)
            if args.translate_only:
                print(
                    f"  [TRANSLATED] {parsed.scenario} ({len(parsed.events)} events) <- {trace_path.name}"
                )
                continue

            if tla_jar is None:
                raise TraceValidationError("tla2tools.jar was not resolved")
            passed, tlc_output = run_tlc_on_trace(
                tla_text,
                spec_dir,
                tla_jar,
                expect_failure=args.expect_failure,
            )
            if not passed:
                print(
                    f"FAIL: trace '{parsed.scenario}' ({trace_path.name}) did not match expected TLC outcome "
                    f"({args.expect_failure or 'PASS'}).",
                    file=sys.stderr,
                )
                print(tlc_output, file=sys.stderr)
                return 1

            label = (
                f"{parsed.scenario} -> expected {args.expect_failure}"
                if args.expect_failure
                else f"{parsed.scenario} ({len(parsed.events)} events)"
            )
            print(f"  [PASS] {label}")
    except (TraceValidationError, OSError) as exc:
        print(f"trace-validation-error: {exc}", file=sys.stderr)
        return 2

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

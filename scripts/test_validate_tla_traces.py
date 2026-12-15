#!/usr/bin/env python3
"""Unit, boundary, and real-TLC trace validation tests for scripts/validate_tla_traces.py."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

SCRIPT_PATH = Path(__file__).with_name("validate_tla_traces.py")
SPEC_DIR = Path(__file__).resolve().parent.parent / "formal" / "replication-protocol"


def _load_module():
    spec = importlib.util.spec_from_file_location("validate_tla_traces", SCRIPT_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Failed to load {SCRIPT_PATH}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


MOD = _load_module()


def _write_ndjson(path: Path, records: list[dict[str, object]]) -> Path:
    text = "\n".join(json.dumps(record, separators=(",", ":")) for record in records) + "\n"
    path.write_text(text, encoding="utf-8")
    return path


def _has_real_tlc() -> Path | None:
    if shutil.which("java") is None:
        return None
    try:
        return MOD.resolve_and_verify_tla_jar(None)
    except MOD.TraceValidationError:
        return None


class ValidateTlaTracesBoundaryTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmpdir.cleanup)
        self.root = Path(self._tmpdir.name)

    def _run_cli(
        self,
        *args: str,
        env: dict[str, str | None] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        run_env = os.environ.copy()
        if env is not None:
            for key, value in env.items():
                if value is None:
                    run_env.pop(key, None)
                else:
                    run_env[key] = value
        return subprocess.run(
            [sys.executable, "-B", str(SCRIPT_PATH), *args],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=run_env,
            check=False,
        )

    def test_parse_iso8601_preserves_7_digit_sub_millisecond_order(self) -> None:
        t_trunc = MOD.parse_iso8601_to_utc_ticks("2026-04-15T14:30:00.490Z", "ts")
        t_full = MOD.parse_iso8601_to_utc_ticks("2026-04-15T14:30:00.4900045+00:00", "ts")
        t_offset = MOD.parse_iso8601_to_utc_ticks("2026-04-15T16:30:00.4900045+02:00", "ts")
        self.assertLess(t_trunc, t_full)
        self.assertEqual(t_full - t_trunc, 45)
        self.assertEqual(t_full, t_offset)
        self.assertEqual(MOD.parse_iso8601_to_utc_ticks("0001-01-01T02:00:00+02:00", "ts"), 0)
        self.assertEqual(
            MOD.parse_iso8601_to_utc_ticks("9999-12-31T21:59:59.9999999-02:00", "ts"),
            3155378975999999999,
        )

    def test_parse_iso8601_rejects_malformed_and_out_of_range_offsets(self) -> None:
        for bad in (
            "",
            "not-a-timestamp",
            "2026-04-15T14:30:00.12345678Z",
            "2026-04-15T14:30:00+15:00",
            "2026-02-30T00:00:00Z",
            "0001-01-01T00:00:00+02:00",
            "9999-12-31T23:59:59-02:00",
        ):
            with self.assertRaises(MOD.TraceValidationError):
                MOD.parse_iso8601_to_utc_ticks(bad, "ts")

        doc1 = "00000000-0000-0000-0000-000000000001"
        for label, bad_ts in (
            ("utc_underflow", "0001-01-01T00:00:00+02:00"),
            ("utc_overflow", "9999-12-31T23:59:59-02:00"),
        ):
            trace = _write_ndjson(
                self.root / f"{label}.ndjson",
                [
                    {
                        "kind": "header",
                        "schemaVersion": 1,
                        "scenario": label,
                        "clients": {"reader": {"perms": ["Read"], "pull": True}},
                        "initialDocuments": [
                            {"id": doc1, "updatedAt": bad_ts, "isDeleted": False, "topics": ["t1"], "value": "v1"}
                        ],
                        "initialCheckpoints": {"reader": None},
                    },
                    {
                        "kind": "event",
                        "action": "Pull",
                        "client": "reader",
                        "limit": 1,
                        "inCp": None,
                        "outCp": None,
                        "returnedIds": [],
                    },
                ],
            )
            proc = self._run_cli("--translate-only", str(trace))
            self.assertEqual(proc.returncode, 2, f"{label}: rc={proc.returncode} stderr={proc.stderr}")
            self.assertIn("trace-validation-error:", proc.stderr)
            self.assertNotIn("Traceback", proc.stderr)

    def test_rejects_path_traversal_symlink_and_bad_schema(self) -> None:
        proc_trav = self._run_cli("--translate-only", "../escape.ndjson")
        self.assertEqual(proc_trav.returncode, 2)
        self.assertIn("..", proc_trav.stderr)

        real_file = _write_ndjson(
            self.root / "real.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "ok",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": None,
                    "returnedIds": [],
                },
            ],
        )
        sym_file = self.root / "link.ndjson"
        sym_file.symlink_to(real_file)
        proc_sym = self._run_cli("--translate-only", str(sym_file))
        self.assertEqual(proc_sym.returncode, 2)
        self.assertIn("symlink", proc_sym.stderr)

        bad_schema = _write_ndjson(
            self.root / "bad-schema.ndjson",
            [
                {"kind": "header", "schemaVersion": 99, "scenario": "bad", "clients": {}},
                {"kind": "event", "action": "Pull"},
            ],
        )
        proc_schema = self._run_cli("--translate-only", str(bad_schema))
        self.assertEqual(proc_schema.returncode, 2)
        self.assertIn("schemaVersion", proc_schema.stderr)

    def test_rejects_corrupted_jar_and_invalid_expect_failure_flag(self) -> None:
        trace = _write_ndjson(
            self.root / "ok.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "ok",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": None,
                    "returnedIds": [],
                },
            ],
        )
        fake_jar = self.root / "bad.jar"
        fake_jar.write_bytes(b"corrupted-jar")
        proc_jar = self._run_cli("--tla-jar", str(fake_jar), str(trace))
        self.assertEqual(proc_jar.returncode, 2)
        self.assertIn("SHA-256 mismatch", proc_jar.stderr)

        proc_flag = self._run_cli("--expect-failure", "NotARealInvariant", "--tla-jar", str(fake_jar), str(trace))
        self.assertEqual(proc_flag.returncode, 2)
        self.assertIn("Unsupported --expect-failure", proc_flag.stderr)

        proc_combo = self._run_cli("--translate-only", "--expect-failure", "Deadlock", str(trace))
        self.assertEqual(proc_combo.returncode, 2)
        self.assertIn("cannot be combined", proc_combo.stderr)

    def test_rejects_nonexistent_spec_dir_and_symlink_spec_dir(self) -> None:
        trace = _write_ndjson(
            self.root / "ok.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "ok",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": None,
                    "returnedIds": [],
                },
            ],
        )
        sym_dir = self.root / "spec-link"
        sym_dir.symlink_to(SPEC_DIR)
        proc = self._run_cli("--translate-only", "--spec-dir", str(sym_dir), str(trace))
        self.assertEqual(proc.returncode, 2)
        self.assertIn("symlink", proc.stderr)

        missing_dir = self.root / "does-not-exist"
        proc_missing = self._run_cli("--translate-only", "--spec-dir", str(missing_dir), str(trace))
        self.assertEqual(proc_missing.returncode, 2)
        self.assertIn("does not exist", proc_missing.stderr)

        not_a_dir = self.root / "spec-file.txt"
        not_a_dir.write_text("not a dir", encoding="utf-8")
        proc_file = self._run_cli("--translate-only", "--spec-dir", str(not_a_dir), str(trace))
        self.assertEqual(proc_file.returncode, 2)
        self.assertIn("must be a directory", proc_file.stderr)

        proc_double_slash = self._run_cli("--translate-only", "--spec-dir", f"{SPEC_DIR}//", str(trace))
        self.assertEqual(proc_double_slash.returncode, 2)
        self.assertIn("non-canonical", proc_double_slash.stderr)

        proc_single_slash = self._run_cli("--translate-only", "--spec-dir", f"{SPEC_DIR}/", str(trace))
        self.assertEqual(proc_single_slash.returncode, 0, proc_single_slash.stderr)

    def test_translate_only_succeeds_and_preserves_guid_ordinal_order(self) -> None:
        trace = _write_ndjson(
            self.root / "tie.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tie-order",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [
                        {
                            "id": "00000000-0000-0000-0000-00000000000b",
                            "updatedAt": "2026-04-15T14:30:00.4900045Z",
                            "isDeleted": False,
                            "topics": ["t1"],
                            "value": "docB",
                        },
                        {
                            "id": "00000000-0000-0000-0000-00000000000a",
                            "updatedAt": "2026-04-15T14:30:00.4900045Z",
                            "isDeleted": False,
                            "topics": ["t1"],
                            "value": "docA",
                        },
                    ],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": {
                        "lastDocumentId": "00000000-0000-0000-0000-00000000000a",
                        "updatedAt": "2026-04-15T14:30:00.4900045Z",
                    },
                    "returnedIds": ["00000000-0000-0000-0000-00000000000a"],
                },
            ],
        )
        proc = self._run_cli("--translate-only", str(trace))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("[TRANSLATED] tie-order", proc.stdout)

    def test_rejects_non_canonical_paths_directories_and_invalid_env_paths(self) -> None:
        valid_trace = _write_ndjson(
            self.root / "valid.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "ok",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": None,
                    "returnedIds": [],
                },
            ],
        )

        # Empty, duplicate slashes, dot segments, trailing slash on file path, leading/trailing whitespace,
        # interior ASCII control chars, and directory-as-file.
        bad_paths = [
            "",
            f"{self.root}//valid.ndjson",
            f"{self.root}/./valid.ndjson",
            f"{valid_trace}/",
            f" {valid_trace}",
            f"{self.root}/bad\nname.ndjson",
            f"{self.root}/bad\tname.ndjson",
            f"{self.root}/bad\x7fname.ndjson",
            str(self.root),
        ]
        if os.sep != "\\":
            bad_paths.append(str(self.root) + "\\valid.ndjson")

        for bad in bad_paths:
            proc = self._run_cli("--translate-only", bad)
            self.assertEqual(proc.returncode, 2, f"Expected exit 2 for {bad!r}, got {proc.returncode}: {proc.stderr}")

        # --tla-jar must still fail closed under --translate-only and reject symlinks/directories/control chars.
        real_jar = self.root / "dummy.jar"
        real_jar.write_bytes(b"not-a-valid-jar")
        sym_jar = self.root / "sym.jar"
        sym_jar.symlink_to(real_jar)

        for bad_jar in (
            "",
            "../escape.jar",
            f"{self.root}/bad\n.jar",
            str(sym_jar),
            str(self.root),
        ):
            proc_t = self._run_cli("--translate-only", "--tla-jar", bad_jar, str(valid_trace))
            self.assertEqual(proc_t.returncode, 2, f"Expected exit 2 for --translate-only --tla-jar={bad_jar!r}: {proc_t.stderr}")

            proc_f = self._run_cli("--tla-jar", bad_jar, str(valid_trace))
            self.assertEqual(proc_f.returncode, 2, f"Expected exit 2 for --tla-jar={bad_jar!r}: {proc_f.stderr}")

        self.assertEqual(MOD.main(["--translate-only", "--tla-jar", "bad\x00.jar", str(valid_trace)]), 2)

        # Invalid or unset TLA2TOOLS_CACHE / XDG_CACHE_HOME / HOME fail closed when resolving the jar.
        env_overrides: tuple[dict[str, str | None], ...] = (
            {"TLA2TOOLS_CACHE": "   "},
            {"TLA2TOOLS_CACHE": str(self.root / ".." / "bad.jar")},
            {"TLA2TOOLS_CACHE": f"{self.root}/bad\x1b.jar"},
            {"TLA2TOOLS_CACHE": "", "XDG_CACHE_HOME": "   "},
            {"TLA2TOOLS_CACHE": "", "XDG_CACHE_HOME": str(self.root) + "/../cache"},
            {"TLA2TOOLS_CACHE": "", "XDG_CACHE_HOME": f"{self.root}/cache///"},
            {"TLA2TOOLS_CACHE": "", "XDG_CACHE_HOME": f"{self.root}/cache\n"},
            {"TLA2TOOLS_CACHE": "", "XDG_CACHE_HOME": "", "HOME": "   "},
            {"TLA2TOOLS_CACHE": "", "XDG_CACHE_HOME": "", "HOME": str(self.root) + "/../home"},
            {"TLA2TOOLS_CACHE": "", "XDG_CACHE_HOME": "", "HOME": f"{self.root}/home//"},
            {"TLA2TOOLS_CACHE": None, "XDG_CACHE_HOME": None, "HOME": None},
        )
        for env_override in env_overrides:
            proc = self._run_cli(str(valid_trace), env=env_override)
            self.assertEqual(proc.returncode, 2, f"Expected exit 2 for env={env_override!r}: {proc.stderr}")

    def test_rejects_file_level_trace_errors(self) -> None:
        # Nonexistent trace file.
        proc_missing = self._run_cli("--translate-only", str(self.root / "missing.ndjson"))
        self.assertEqual(proc_missing.returncode, 2)
        self.assertIn("does not exist", proc_missing.stderr)

        # Invalid UTF-8 trace file.
        bad_utf8 = self.root / "bad-utf8.ndjson"
        bad_utf8.write_bytes(b"\xff\xfe\x80\x81\n")
        proc_utf8 = self._run_cli("--translate-only", str(bad_utf8))
        self.assertEqual(proc_utf8.returncode, 2)
        self.assertIn("UTF-8", proc_utf8.stderr)

        # Oversized trace file (> MAX_TRACE_FILE_BYTES).
        oversized = self.root / "oversized.ndjson"
        with open(oversized, "wb") as handle:
            handle.truncate(MOD.MAX_TRACE_FILE_BYTES + 1)
        proc_big = self._run_cli("--translate-only", str(oversized))
        self.assertEqual(proc_big.returncode, 2)
        self.assertIn("maximum size", proc_big.stderr)

        # Fewer than 2 non-empty lines (header only).
        one_line = _write_ndjson(
            self.root / "one-line.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "one",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [],
                    "initialCheckpoints": {"reader": None},
                }
            ],
        )
        proc_short = self._run_cli("--translate-only", str(one_line))
        self.assertEqual(proc_short.returncode, 2)
        self.assertIn("at least one event", proc_short.stderr)

        # More than MAX_TRACE_EVENTS event lines.
        header_line = json.dumps(
            {
                "kind": "header",
                "schemaVersion": 1,
                "scenario": "too-many",
                "clients": {"reader": {"perms": ["Read"], "pull": True}},
                "initialDocuments": [],
                "initialCheckpoints": {"reader": None},
            },
            separators=(",", ":"),
        )
        event_line = json.dumps(
            {
                "kind": "event",
                "action": "Pull",
                "client": "reader",
                "limit": 1,
                "inCp": None,
                "outCp": None,
                "returnedIds": [],
            },
            separators=(",", ":"),
        )
        too_many = self.root / "too-many-events.ndjson"
        too_many.write_text(
            header_line + "\n" + ((event_line + "\n") * (MOD.MAX_TRACE_EVENTS + 1)),
            encoding="utf-8",
        )
        proc_many = self._run_cli("--translate-only", str(too_many))
        self.assertEqual(proc_many.returncode, 2)
        self.assertIn("maximum", proc_many.stderr)

    def test_rejects_header_schema_and_required_event_field_violations(self) -> None:
        ts1 = "2026-04-15T14:30:00.1000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        base_header = {
            "kind": "header",
            "schemaVersion": 1,
            "scenario": "ok",
            "clients": {
                "reader": {"perms": ["Read"], "pull": True},
                "writer": {"perms": ["Read", "Create", "Update"], "pull": False},
                "subT1": {"perms": ["Read"], "subscriber": True, "subTopics": ["t1"]},
            },
            "initialDocuments": [],
            "initialCheckpoints": {"reader": None},
        }
        ok_pull = {
            "kind": "event",
            "action": "Pull",
            "client": "reader",
            "limit": 1,
            "inCp": None,
            "outCp": None,
            "returnedIds": [],
        }

        cases: list[tuple[str, list[dict[str, object]], str]] = [
            ("schema_bool_true", [{**base_header, "schemaVersion": True}, ok_pull], "schemaVersion"),
            ("schema_float", [{**base_header, "schemaVersion": 1.0}, ok_pull], "schemaVersion"),
            ("header_kind_mismatch", [{**base_header, "kind": "event"}, ok_pull], "kind='header'"),
            ("event_kind_mismatch", [base_header, {**ok_pull, "kind": "header"}], "kind='event'"),
            ("tla_injection_scenario", [{**base_header, "scenario": 'evil" \\/ TRUE'}, ok_pull], "unsupported characters"),
            ("tla_injection_client", [{**base_header, "clients": {'bad"client': {"perms": ["Read"]}}}, ok_pull], "unsupported characters"),
            ("empty_clients", [{**base_header, "clients": {}}, ok_pull], "at least one client"),
            ("invalid_perms", [{**base_header, "clients": {"reader": {"perms": ["Admin"], "pull": True}}}, ok_pull], "Unsupported permission"),
            (
                "duplicate_initial_doc_ids",
                [
                    {
                        **base_header,
                        "initialDocuments": [
                            {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "v1"},
                            {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "v2"},
                        ],
                    },
                    ok_pull,
                ],
                "Duplicate initial document id",
            ),
            (
                "non_pull_initial_checkpoint",
                [{**base_header, "initialCheckpoints": {"writer": None}}, ok_pull],
                "pull=true",
            ),
            (
                "partial_initial_checkpoint_no_ts",
                [{**base_header, "initialCheckpoints": {"reader": {"lastDocumentId": doc1}}}, ok_pull],
                "updatedAt",
            ),
            (
                "partial_pull_cp_no_ts",
                [base_header, {**ok_pull, "inCp": {"lastDocumentId": doc1, "updatedAt": None}}],
                "updatedAt",
            ),
            (
                "partial_pull_cp_no_id",
                [base_header, {**ok_pull, "outCp": {"lastDocumentId": None, "updatedAt": ts1}}],
                "lastDocumentId",
            ),
            (
                "empty_dict_pull_cp",
                [base_header, {**ok_pull, "inCp": {}}],
                "Missing required field",
            ),
            ("limit_bool_true", [base_header, {**ok_pull, "limit": True}], "limit"),
            (
                "invalid_push_commit_outcome",
                [base_header, {"kind": "event", "action": "PushCommit", "client": "writer", "outcome": "RolledBack"}],
                "Unsupported PushCommit outcome",
            ),
            ("pull_missing_inCp", [base_header, {"kind": "event", "action": "Pull", "client": "reader", "limit": 1, "outCp": None, "returnedIds": []}], "Missing required field"),
            ("pull_missing_outCp", [base_header, {"kind": "event", "action": "Pull", "client": "reader", "limit": 1, "inCp": None, "returnedIds": []}], "Missing required field"),
            ("pull_missing_returnedIds", [base_header, {"kind": "event", "action": "Pull", "client": "reader", "limit": 1, "inCp": None, "outCp": None}], "Missing required field"),
            ("read_denied_missing_disclosedIds", [base_header, {"kind": "event", "action": "PushReadDenied", "client": "writer"}], "Missing required field"),
            (
                "categorize_missing_conflictIds",
                [
                    base_header,
                    {
                        "kind": "event",
                        "action": "PushCategorize",
                        "client": "writer",
                        "batch": [{"docId": doc1, "assumed": None, "newVal": "v1", "del": False, "topics": ["t1"]}],
                        "createIds": [doc1],
                        "updateIds": [],
                    },
                ],
                "Missing required field",
            ),
            (
                "categorize_missing_createIds",
                [
                    base_header,
                    {
                        "kind": "event",
                        "action": "PushCategorize",
                        "client": "writer",
                        "batch": [{"docId": doc1, "assumed": None, "newVal": "v1", "del": False, "topics": ["t1"]}],
                        "conflictIds": [],
                        "updateIds": [],
                    },
                ],
                "Missing required field",
            ),
            (
                "categorize_missing_updateIds",
                [
                    base_header,
                    {
                        "kind": "event",
                        "action": "PushCategorize",
                        "client": "writer",
                        "batch": [{"docId": doc1, "assumed": None, "newVal": "v1", "del": False, "topics": ["t1"]}],
                        "conflictIds": [],
                        "createIds": [doc1],
                    },
                ],
                "Missing required field",
            ),
            ("write_denied_missing_stagedWrites", [base_header, {"kind": "event", "action": "PushWriteDenied", "client": "writer"}], "Missing required field"),
            ("apply_missing_stagedWrites", [base_header, {"kind": "event", "action": "PushApply", "client": "writer"}], "Missing required field"),
            ("occ_commit_missing_returnedConflictIds", [base_header, {"kind": "event", "action": "PushCommit", "client": "writer", "outcome": "OccConflict"}], "Missing required field"),
            ("broadcast_missing_docs", [base_header, {"kind": "event", "action": "SubscriptionBroadcast"}], "Missing required field"),
            ("deliver_missing_deliveredDocs", [base_header, {"kind": "event", "action": "DeliverSubscription", "client": "subT1"}], "Missing required field"),
        ]

        for name, records, expected_msg in cases:
            path = _write_ndjson(self.root / f"{name}.ndjson", records)
            proc = self._run_cli("--translate-only", str(path))
            self.assertEqual(proc.returncode, 2, f"{name}: rc={proc.returncode} stderr={proc.stderr}")
            self.assertIn(expected_msg, proc.stderr, f"{name}: stderr={proc.stderr}")

    def test_uncommitted_tx_at_epoch_zero_ticks_preserves_version_history(self) -> None:
        epoch_ts = "0001-01-01T00:00:00.0000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        trace_path = _write_ndjson(
            self.root / "epoch_uncommitted.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "epoch-zero-ticks",
                    "clients": {"writer": {"perms": ["Read", "Update"], "pull": False}},
                    "initialDocuments": [],
                    "initialCheckpoints": {},
                },
                {"kind": "event", "action": "UncommittedTxBegin", "docId": doc1, "stampedTs": epoch_ts},
                {"kind": "event", "action": "UncommittedTxCommit", "docId": doc1, "newVal": "v1", "del": False, "topics": ["t1"]},
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writer",
                    "batch": [
                        {
                            "docId": doc1,
                            "assumed": {"value": "v1", "updatedAt": epoch_ts, "isDeleted": False},
                            "newVal": "v2",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc1],
                },
            ],
        )
        parsed = MOD.parse_ndjson_trace(trace_path)
        tla_text = MOD.translate_trace_to_tla(parsed)
        self.assertIn("assumed |-> [ver |-> 1,", tla_text)

    def test_rejects_empty_batch_empty_staged_writes_and_malformed_events(self) -> None:
        base_header = {
            "kind": "header",
            "schemaVersion": 1,
            "scenario": "bad-events",
            "clients": {"writer": {"perms": ["Read", "Create", "Update"], "pull": True}},
            "initialDocuments": [],
            "initialCheckpoints": {"writer": None},
        }
        cases: list[tuple[str, list[dict[str, object]], str]] = [
            (
                "empty_batch",
                [
                    base_header,
                    {
                        "kind": "event",
                        "action": "PushCategorize",
                        "client": "writer",
                        "batch": [],
                        "conflictIds": [],
                        "createIds": [],
                        "updateIds": [],
                    },
                ],
                "batch must not be empty",
            ),
            (
                "empty_staged_writes",
                [
                    base_header,
                    {
                        "kind": "event",
                        "action": "PushApply",
                        "client": "writer",
                        "stagedWrites": [],
                    },
                ],
                "stagedWrites must not be empty",
            ),
            (
                "bad_limit",
                [
                    base_header,
                    {
                        "kind": "event",
                        "action": "Pull",
                        "client": "writer",
                        "limit": 0,
                        "inCp": None,
                        "outCp": None,
                        "returnedIds": [],
                    },
                ],
                "limit",
            ),
            (
                "unknown_action",
                [
                    base_header,
                    {"kind": "event", "action": "NoSuchAction"},
                ],
                "Unsupported event action",
            ),
            (
                "unknown_client",
                [
                    base_header,
                    {
                        "kind": "event",
                        "action": "Pull",
                        "client": "ghost",
                        "limit": 1,
                        "inCp": None,
                        "outCp": None,
                        "returnedIds": [],
                    },
                ],
                "Undeclared client",
            ),
        ]

        for name, records, expected_msg in cases:
            path = _write_ndjson(self.root / f"{name}.ndjson", records)
            proc = self._run_cli("--translate-only", str(path))
            self.assertEqual(proc.returncode, 2, f"{name}: {proc.stderr}")
            self.assertIn(expected_msg, proc.stderr, f"{name}: {proc.stderr}")

        malformed = self.root / "malformed.ndjson"
        malformed.write_text('{"kind":"header"}\nnot-json\n', encoding="utf-8")
        proc_bad_json = self._run_cli("--translate-only", str(malformed))
        self.assertEqual(proc_bad_json.returncode, 2)
        self.assertIn("schemaVersion", proc_bad_json.stderr)

        bad_event_json = self.root / "bad-event-json.ndjson"
        bad_event_json.write_text(json.dumps(base_header) + "\n{bad-json\n", encoding="utf-8")
        proc_bad_ev = self._run_cli("--translate-only", str(bad_event_json))
        self.assertEqual(proc_bad_ev.returncode, 2)
        self.assertIn("Malformed JSON", proc_bad_ev.stderr)


class ValidateTlaTracesRealTlcTests(unittest.TestCase):
    """End-to-end TLC replay tests (valid traces + fail-closed tampered traces)."""

    def setUp(self) -> None:
        self.tla_jar = _has_real_tlc()
        if self.tla_jar is None:
            self.skipTest("Pinned tla2tools.jar or java is not available locally")
        self._tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmpdir.cleanup)
        self.root = Path(self._tmpdir.name)

    def _validate(self, name: str, records: list[dict[str, object]], *, expect_failure: str | None = None) -> None:
        trace_path = _write_ndjson(self.root / f"{name}.ndjson", records)
        args = ["--spec-dir", str(SPEC_DIR), "--tla-jar", str(self.tla_jar)]
        if expect_failure is not None:
            args.extend(["--expect-failure", expect_failure])
        args.append(str(trace_path))
        completed = subprocess.run(
            [sys.executable, "-B", str(SCRIPT_PATH), *args],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
        self.assertEqual(
            completed.returncode,
            0,
            f"Unexpected exit {completed.returncode} for {name} (expect={expect_failure}):\n"
            f"STDOUT:\n{completed.stdout}\nSTDERR:\n{completed.stderr}",
        )

    def test_valid_toctou_occ_conflict_and_retry_trace_passes(self) -> None:
        ts1 = "2026-04-15T14:30:00.1000000Z"
        ts2 = "2026-04-15T14:30:00.2000000Z"
        ts3 = "2026-04-15T14:30:00.3000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        self._validate(
            "valid_toctou",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "valid-toctou-occ",
                    "clients": {
                        "writerA": {"perms": ["Read", "Create", "Update", "Delete"], "pull": True},
                        "writerB": {"perms": ["Read", "Create", "Update", "Delete"], "pull": True},
                    },
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "v1"}
                    ],
                    "initialCheckpoints": {
                        "writerA": {"lastDocumentId": doc1, "updatedAt": ts1},
                        "writerB": {"lastDocumentId": doc1, "updatedAt": ts1},
                    },
                },
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writerA",
                    "batch": [
                        {
                            "docId": doc1,
                            "assumed": {"value": "v1", "updatedAt": ts1, "isDeleted": False},
                            "newVal": "v2-win",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc1],
                },
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writerB",
                    "batch": [
                        {
                            "docId": doc1,
                            "assumed": {"value": "v1", "updatedAt": ts1, "isDeleted": False},
                            "newVal": "v2-lose",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc1],
                },
                {"kind": "event", "action": "PushApply", "client": "writerA", "stagedWrites": [doc1]},
                {"kind": "event", "action": "PushApply", "client": "writerB", "stagedWrites": [doc1]},
                {"kind": "event", "action": "PushCommit", "client": "writerA", "outcome": "Committed", "commitTs": ts2},
                {
                    "kind": "event",
                    "action": "PushCommit",
                    "client": "writerB",
                    "outcome": "OccConflict",
                    "returnedConflictIds": [doc1],
                },
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writerB",
                    "batch": [
                        {
                            "docId": doc1,
                            "assumed": {"value": "v2-win", "updatedAt": ts2, "isDeleted": False},
                            "newVal": "v3-merged",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc1],
                },
                {"kind": "event", "action": "PushApply", "client": "writerB", "stagedWrites": [doc1]},
                {"kind": "event", "action": "PushCommit", "client": "writerB", "outcome": "Committed", "commitTs": ts3},
            ],
        )

    def test_tampered_lost_committed_update_is_rejected_by_tlc(self) -> None:
        ts1 = "2026-04-15T14:30:00.1000000Z"
        ts2 = "2026-04-15T14:30:00.2000000Z"
        ts3 = "2026-04-15T14:30:00.3000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        self._validate(
            "tampered_lost_update",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tampered-lost-update",
                    "clients": {
                        "writerA": {"perms": ["Read", "Update"], "pull": False},
                        "writerB": {"perms": ["Read", "Update"], "pull": False},
                    },
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "v1"}
                    ],
                    "initialCheckpoints": {},
                },
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writerA",
                    "batch": [
                        {
                            "docId": doc1,
                            "assumed": {"value": "v1", "updatedAt": ts1, "isDeleted": False},
                            "newVal": "v2A",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc1],
                },
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writerB",
                    "batch": [
                        {
                            "docId": doc1,
                            "assumed": {"value": "v1", "updatedAt": ts1, "isDeleted": False},
                            "newVal": "v2B",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc1],
                },
                {"kind": "event", "action": "PushApply", "client": "writerA", "stagedWrites": [doc1]},
                {"kind": "event", "action": "PushApply", "client": "writerB", "stagedWrites": [doc1]},
                {"kind": "event", "action": "PushCommit", "client": "writerA", "outcome": "Committed", "commitTs": ts2},
                # Tampered: writerB silently overwrites without OCC rollback!
                {"kind": "event", "action": "PushCommit", "client": "writerB", "outcome": "Committed", "commitTs": ts3},
            ],
            expect_failure="NoLostCommittedUpdate",
        )

    def test_tampered_unauthorized_disclosure_is_rejected_by_tlc(self) -> None:
        ts1 = "2026-04-15T14:30:00.1000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        self._validate(
            "tampered_unauth_disclosure",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tampered-unauth-disclosure",
                    "clients": {"unauth": {"perms": [], "pull": False}},
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "secret-doc"}
                    ],
                    "initialCheckpoints": {},
                },
                {
                    "kind": "event",
                    "action": "PushReadDenied",
                    "client": "unauth",
                    "disclosedIds": [doc1],
                },
            ],
            expect_failure="NoUnauthorizedDisclosure",
        )

    def test_tampered_partial_batch_write_is_rejected_by_tlc(self) -> None:
        ts1 = "2026-04-15T14:30:00.1000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        doc3 = "00000000-0000-0000-0000-000000000003"
        self._validate(
            "tampered_partial_batch",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tampered-partial-batch",
                    "clients": {"creator": {"perms": ["Read", "Create"], "pull": False}},
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "v1"}
                    ],
                    "initialCheckpoints": {},
                },
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "creator",
                    "batch": [
                        {"docId": doc3, "assumed": None, "newVal": "vNew", "del": False, "topics": ["t1"]},
                        {
                            "docId": doc1,
                            "assumed": {"value": "v1", "updatedAt": ts1, "isDeleted": False},
                            "newVal": "vDel",
                            "del": True,
                            "topics": ["t1"],
                        },
                    ],
                    "conflictIds": [],
                    "createIds": [doc3],
                    "updateIds": [doc1],
                },
                # Tampered: staged doc3 before Delete auth failed!
                {"kind": "event", "action": "PushWriteDenied", "client": "creator", "stagedWrites": [doc3]},
            ],
            expect_failure="NoPartialBatchWrite",
        )

    def test_tampered_out_of_scope_subscription_is_rejected_by_tlc(self) -> None:
        ts1 = "2026-04-15T14:30:00.1000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        doc2 = "00000000-0000-0000-0000-000000000002"
        self._validate(
            "tampered_sub_scope",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tampered-sub-scope",
                    "clients": {
                        "subT1": {
                            "perms": ["Read"],
                            "pull": False,
                            "subscriber": True,
                            "subTopics": ["t1"],
                            "subUnfiltered": False,
                        }
                    },
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "a"},
                        {"id": doc2, "updatedAt": ts1, "isDeleted": False, "topics": ["t2"], "value": "b"},
                    ],
                    "initialCheckpoints": {},
                },
                {
                    "kind": "event",
                    "action": "SubscriptionBroadcast",
                    "docs": [
                        {"id": doc1, "value": "a", "isDeleted": False, "topics": ["t1"]},
                        {"id": doc2, "value": "b", "isDeleted": False, "topics": ["t2"]},
                    ],
                },
                # Tampered: subscriber t1 receives doc2 (topic t2)!
                {
                    "kind": "event",
                    "action": "DeliverSubscription",
                    "client": "subT1",
                    "deliveredDocs": [
                        {"id": doc1, "topics": ["t1"]},
                        {"id": doc2, "topics": ["t2"]},
                    ],
                },
            ],
            expect_failure="NoUnauthorizedDisclosure",
        )

    def test_tampered_truncated_checkpoint_is_rejected_by_tlc(self) -> None:
        ts_full = "2026-04-15T14:30:00.4900045Z"
        ts_trunc = "2026-04-15T14:30:00.4900000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        self._validate(
            "tampered_truncated_cp",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tampered-truncated-cp",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts_full, "isDeleted": False, "topics": ["t1"], "value": "v1"}
                    ],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": {"lastDocumentId": doc1, "updatedAt": ts_trunc},
                    "returnedIds": [doc1],
                },
            ],
            expect_failure="CheckpointMonotonicity",
        )

    def test_tampered_rcsi_premature_pull_skip_is_rejected_by_tlc(self) -> None:
        ts0 = "2026-04-15T14:30:00.1000000Z"
        ts1 = "2026-04-15T14:30:00.2000000Z"
        ts2 = "2026-04-15T14:30:00.3000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        doc2 = "00000000-0000-0000-0000-000000000002"
        self._validate(
            "tampered_rcsi_skip",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tampered-rcsi-skip",
                    "clients": {
                        "reader": {"perms": ["Read"], "pull": True},
                        "writer": {"perms": ["Read", "Update"], "pull": False},
                    },
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts0, "isDeleted": False, "topics": ["t1"], "value": "d1-v1"},
                        {"id": doc2, "updatedAt": ts0, "isDeleted": False, "topics": ["t1"], "value": "d2-v1"},
                    ],
                    "initialCheckpoints": {"reader": {"lastDocumentId": doc2, "updatedAt": ts0}},
                },
                {"kind": "event", "action": "UncommittedTxBegin", "docId": doc1, "stampedTs": ts1},
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writer",
                    "batch": [
                        {
                            "docId": doc2,
                            "assumed": {"value": "d2-v1", "updatedAt": ts0, "isDeleted": False},
                            "newVal": "d2-v2",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc2],
                },
                {"kind": "event", "action": "PushApply", "client": "writer", "stagedWrites": [doc2]},
                {"kind": "event", "action": "PushCommit", "client": "writer", "outcome": "Committed", "commitTs": ts2},
                # Tampered: Pull returns doc2 while tx1 is still uncommitted, leaping past T1!
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 10,
                    "inCp": {"lastDocumentId": doc2, "updatedAt": ts0},
                    "outCp": {"lastDocumentId": doc2, "updatedAt": ts2},
                    "returnedIds": [doc2],
                },
            ],
            expect_failure="Deadlock",
        )

    def test_valid_tie_group_pull_and_7_digit_checkpoint_passes(self) -> None:
        ts_tie = "2026-04-15T14:30:00.4900045Z"
        ts_next = "2026-04-15T14:30:00.4910045Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        doc2 = "00000000-0000-0000-0000-000000000002"
        doc3 = "00000000-0000-0000-0000-000000000003"
        self._validate(
            "valid_tie_group",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "valid-tie-group",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [
                        {"id": doc2, "updatedAt": ts_tie, "isDeleted": False, "topics": ["t1"], "value": "b"},
                        {"id": doc1, "updatedAt": ts_tie, "isDeleted": False, "topics": ["t1"], "value": "a"},
                        {"id": doc3, "updatedAt": ts_next, "isDeleted": False, "topics": ["t1"], "value": "c"},
                    ],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": {"lastDocumentId": doc1, "updatedAt": ts_tie},
                    "returnedIds": [doc1],
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": {"lastDocumentId": doc1, "updatedAt": ts_tie},
                    "outCp": {"lastDocumentId": doc2, "updatedAt": ts_tie},
                    "returnedIds": [doc2],
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": {"lastDocumentId": doc2, "updatedAt": ts_tie},
                    "outCp": {"lastDocumentId": doc3, "updatedAt": ts_next},
                    "returnedIds": [doc3],
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": {"lastDocumentId": doc3, "updatedAt": ts_next},
                    "outCp": {"lastDocumentId": doc3, "updatedAt": ts_next},
                    "returnedIds": [],
                },
            ],
        )

    def test_valid_rcsi_visibility_and_post_commit_catchup_passes(self) -> None:
        ts0 = "2026-04-15T14:30:00.1000000Z"
        ts1 = "2026-04-15T14:30:00.2000000Z"
        ts2 = "2026-04-15T14:30:00.3000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        doc2 = "00000000-0000-0000-0000-000000000002"
        self._validate(
            "valid_rcsi",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "valid-rcsi",
                    "clients": {"reader": {"perms": ["Read", "Update"], "pull": True}},
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts0, "isDeleted": False, "topics": ["t1"], "value": "d1-v1"},
                        {"id": doc2, "updatedAt": ts0, "isDeleted": False, "topics": ["t1"], "value": "d2-v1"},
                    ],
                    "initialCheckpoints": {"reader": {"lastDocumentId": doc2, "updatedAt": ts0}},
                },
                {"kind": "event", "action": "UncommittedTxBegin", "docId": doc1, "stampedTs": ts1},
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "reader",
                    "batch": [
                        {
                            "docId": doc2,
                            "assumed": {"value": "d2-v1", "updatedAt": ts0, "isDeleted": False},
                            "newVal": "d2-v2",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc2],
                },
                {"kind": "event", "action": "PushApply", "client": "reader", "stagedWrites": [doc2]},
                {"kind": "event", "action": "PushCommit", "client": "reader", "outcome": "Committed", "commitTs": ts2},
                # Pull while tx1 is open sees neither doc1 nor doc2 (MIN_ACTIVE_ROWVERSION()).
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 10,
                    "inCp": {"lastDocumentId": doc2, "updatedAt": ts0},
                    "outCp": {"lastDocumentId": doc2, "updatedAt": ts0},
                    "returnedIds": [],
                },
                {
                    "kind": "event",
                    "action": "UncommittedTxCommit",
                    "docId": doc1,
                    "newVal": "d1-v2",
                    "del": False,
                    "topics": ["t1"],
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 10,
                    "inCp": {"lastDocumentId": doc2, "updatedAt": ts0},
                    "outCp": {"lastDocumentId": doc2, "updatedAt": ts2},
                    "returnedIds": [doc1, doc2],
                },
            ],
        )

    def test_valid_topic_filtered_subscription_and_millisecond_assumed_retry_passes(self) -> None:
        ts1_7 = "2026-04-15T14:30:00.1234567Z"
        ts1_ms = "2026-04-15T14:30:00.1230000Z"
        ts2_7 = "2026-04-15T14:30:00.2345678Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        self._validate(
            "valid_sub_and_ms_retry",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "valid-sub-ms-retry",
                    "clients": {
                        "writer": {"perms": ["Read", "Create", "Update"], "pull": False},
                        "subT1": {
                            "perms": ["Read"],
                            "pull": False,
                            "subscriber": True,
                            "subTopics": ["t1"],
                            "subUnfiltered": False,
                        },
                    },
                    "initialDocuments": [],
                    "initialCheckpoints": {},
                },
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writer",
                    "batch": [
                        {"docId": doc1, "assumed": None, "newVal": "v1", "del": False, "topics": ["t1"]},
                    ],
                    "conflictIds": [],
                    "createIds": [doc1],
                    "updateIds": [],
                },
                {"kind": "event", "action": "PushApply", "client": "writer", "stagedWrites": [doc1]},
                {"kind": "event", "action": "PushCommit", "client": "writer", "outcome": "Committed", "commitTs": ts1_7},
                {
                    "kind": "event",
                    "action": "DeliverSubscription",
                    "client": "subT1",
                    "deliveredDocs": [{"id": doc1, "topics": ["t1"]}],
                },
                # Retry using 3-digit millisecond-truncated document updatedAt (HotChocolate DateTime scalar).
                {
                    "kind": "event",
                    "action": "PushCategorize",
                    "client": "writer",
                    "batch": [
                        {
                            "docId": doc1,
                            "assumed": {"value": "v1", "updatedAt": ts1_ms, "isDeleted": False},
                            "newVal": "v2",
                            "del": False,
                            "topics": ["t1"],
                        }
                    ],
                    "conflictIds": [],
                    "createIds": [],
                    "updateIds": [doc1],
                },
                {"kind": "event", "action": "PushApply", "client": "writer", "stagedWrites": [doc1]},
                {"kind": "event", "action": "PushCommit", "client": "writer", "outcome": "Committed", "commitTs": ts2_7},
                {
                    "kind": "event",
                    "action": "DeliverSubscription",
                    "client": "subT1",
                    "deliveredDocs": [{"id": doc1, "topics": ["t1"]}],
                },
            ],
        )

    def test_oserror_during_tlc_execution_exits_2_without_traceback(self) -> None:
        trace_path = _write_ndjson(
            self.root / "simple_valid.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "simple-ok",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": None,
                    "returnedIds": [],
                },
            ],
        )

        # Executable java stub with broken shebang passes shutil.which() and raises OSError in subprocess.run.
        fake_bin = self.root / "fake-bin"
        fake_bin.mkdir()
        fake_java = fake_bin / "java"
        fake_java.write_text("#!/nonexistent-rxdb-java-interp\n", encoding="utf-8")
        fake_java.chmod(0o755)
        bad_java_env = os.environ.copy()
        bad_java_env["PATH"] = str(fake_bin)
        proc_java = subprocess.run(
            [
                sys.executable,
                "-B",
                str(SCRIPT_PATH),
                "--spec-dir",
                str(SPEC_DIR),
                "--tla-jar",
                str(self.tla_jar),
                str(trace_path),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=bad_java_env,
            check=False,
        )
        self.assertEqual(proc_java.returncode, 2, proc_java.stderr)
        self.assertIn("trace-validation-error:", proc_java.stderr)
        self.assertNotIn("Traceback", proc_java.stderr)

        # Non-executable java on PATH fails closed with exit 2.
        fake_java.chmod(0o644)
        proc_noexec = subprocess.run(
            [
                sys.executable,
                "-B",
                str(SCRIPT_PATH),
                "--spec-dir",
                str(SPEC_DIR),
                "--tla-jar",
                str(self.tla_jar),
                str(trace_path),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=bad_java_env,
            check=False,
        )
        self.assertEqual(proc_noexec.returncode, 2, proc_noexec.stderr)
        self.assertIn("trace-validation-error:", proc_noexec.stderr)
        self.assertNotIn("Traceback", proc_noexec.stderr)

        # OSError from TemporaryDirectory is caught and exits with code 2 (no unhandled traceback).
        stderr_buf = io.StringIO()
        with (
            mock.patch.object(MOD.tempfile, "TemporaryDirectory", side_effect=PermissionError("unwritable tmpdir")),
            contextlib.redirect_stderr(stderr_buf),
        ):
            rc = MOD.main(["--spec-dir", str(SPEC_DIR), "--tla-jar", str(self.tla_jar), str(trace_path)])
        self.assertEqual(rc, 2)
        self.assertIn("trace-validation-error:", stderr_buf.getvalue())
        self.assertNotIn("Traceback", stderr_buf.getvalue())

    def test_tampered_trace_without_expect_failure_or_mismatched_expect_failure_exits_1(self) -> None:
        ts1 = "2026-04-15T14:30:00.1000000Z"
        doc1 = "00000000-0000-0000-0000-000000000001"
        tampered_path = _write_ndjson(
            self.root / "tampered_no_expect.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "tampered-unauth-exit1",
                    "clients": {"unauth": {"perms": [], "pull": False}},
                    "initialDocuments": [
                        {"id": doc1, "updatedAt": ts1, "isDeleted": False, "topics": ["t1"], "value": "secret"}
                    ],
                    "initialCheckpoints": {},
                },
                {
                    "kind": "event",
                    "action": "PushReadDenied",
                    "client": "unauth",
                    "disclosedIds": [doc1],
                },
            ],
        )

        # Without --expect-failure, TLC invariant violation must fail with exit code 1.
        proc_unexp = subprocess.run(
            [
                sys.executable,
                "-B",
                str(SCRIPT_PATH),
                "--spec-dir",
                str(SPEC_DIR),
                "--tla-jar",
                str(self.tla_jar),
                str(tampered_path),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
        self.assertEqual(proc_unexp.returncode, 1, proc_unexp.stderr)
        self.assertIn("FAIL:", proc_unexp.stderr)

        # With a mismatched --expect-failure invariant, validator must fail with exit code 1.
        proc_mismatch = subprocess.run(
            [
                sys.executable,
                "-B",
                str(SCRIPT_PATH),
                "--spec-dir",
                str(SPEC_DIR),
                "--tla-jar",
                str(self.tla_jar),
                "--expect-failure",
                "NoPartialBatchWrite",
                str(tampered_path),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
        self.assertEqual(proc_mismatch.returncode, 1, proc_mismatch.stderr)
        self.assertIn("FAIL:", proc_mismatch.stderr)

    def test_relative_tla_jar_and_cache_paths_work_across_tlc_workdir(self) -> None:
        trace_path = _write_ndjson(
            self.root / "rel_jar_valid.ndjson",
            [
                {
                    "kind": "header",
                    "schemaVersion": 1,
                    "scenario": "relative-jar-ok",
                    "clients": {"reader": {"perms": ["Read"], "pull": True}},
                    "initialDocuments": [],
                    "initialCheckpoints": {"reader": None},
                },
                {
                    "kind": "event",
                    "action": "Pull",
                    "client": "reader",
                    "limit": 1,
                    "inCp": None,
                    "outCp": None,
                    "returnedIds": [],
                },
            ],
        )

        rel_dir = self.root / "rel-cache"
        rel_dir.mkdir()
        rel_jar_name = f"tla2tools-{MOD.TLA_VERSION}.jar"
        shutil.copyfile(self.tla_jar, rel_dir / rel_jar_name)
        rel_jar_arg = f"rel-cache/{rel_jar_name}"

        proc_flag = subprocess.run(
            [
                sys.executable,
                "-B",
                str(SCRIPT_PATH),
                "--spec-dir",
                str(SPEC_DIR),
                "--tla-jar",
                rel_jar_arg,
                str(trace_path),
            ],
            cwd=str(self.root),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
        self.assertEqual(proc_flag.returncode, 0, f"STDOUT:\n{proc_flag.stdout}\nSTDERR:\n{proc_flag.stderr}")
        self.assertIn("[PASS] relative-jar-ok", proc_flag.stdout)

        env_rel = os.environ.copy()
        env_rel["TLA2TOOLS_CACHE"] = rel_jar_arg
        proc_env = subprocess.run(
            [
                sys.executable,
                "-B",
                str(SCRIPT_PATH),
                "--spec-dir",
                str(SPEC_DIR),
                str(trace_path),
            ],
            cwd=str(self.root),
            env=env_rel,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
        self.assertEqual(proc_env.returncode, 0, f"STDOUT:\n{proc_env.stdout}\nSTDERR:\n{proc_env.stderr}")
        self.assertIn("[PASS] relative-jar-ok", proc_env.stdout)


if __name__ == "__main__":
    unittest.main()

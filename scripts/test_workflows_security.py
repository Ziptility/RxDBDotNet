#!/usr/bin/env python3
"""Cross-workflow concurrency and security guards covering all .github/workflows/*.yml files."""

from __future__ import annotations

import importlib.util
import re
import shutil
import sys
import tempfile
import textwrap
import types
import unittest
from pathlib import Path
from typing import Any
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent
WORKFLOWS_DIR = REPO_ROOT / ".github" / "workflows"
EXPECTED_WORKFLOW_FILES = frozenset(
    {
        "ci.yml",
        "pr-review-signal.yml",
        "release.yml",
        "triage-and-review-gate.yml",
    }
)

PINNED_ACTION_RE = re.compile(
    r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*@[0-9a-f]{40}$"
)
VALID_PERMISSION_SCOPES = frozenset(
    {
        "actions",
        "attestations",
        "checks",
        "contents",
        "deployments",
        "discussions",
        "id-token",
        "issues",
        "models",
        "packages",
        "pages",
        "pull-requests",
        "repository-projects",
        "security-events",
        "statuses",
    }
)
VALID_PERMISSION_LEVELS = frozenset({"read", "write", "none"})
UNTRUSTED_CONCURRENCY_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("github.head_ref", re.compile(r"\bgithub\.head_ref\b", re.IGNORECASE)),
    ("github.event.pull_request.title", re.compile(r"\bgithub\.event\.pull_request\.title\b", re.IGNORECASE)),
    ("github.event.pull_request.body", re.compile(r"\bgithub\.event\.pull_request\.body\b", re.IGNORECASE)),
    ("github.event.pull_request.head.ref", re.compile(r"\bgithub\.event\.pull_request\.head\.ref\b", re.IGNORECASE)),
    ("github.event.pull_request.head.label", re.compile(r"\bgithub\.event\.pull_request\.head\.label\b", re.IGNORECASE)),
    ("github.event.issue.title", re.compile(r"\bgithub\.event\.issue\.title\b", re.IGNORECASE)),
    ("github.event.issue.body", re.compile(r"\bgithub\.event\.issue\.body\b", re.IGNORECASE)),
    ("github.event.comment.body", re.compile(r"\bgithub\.event\.comment\.body\b", re.IGNORECASE)),
    ("github.event.review.body", re.compile(r"\bgithub\.event\.review\.body\b", re.IGNORECASE)),
    ("github.event.commits", re.compile(r"\bgithub\.event\.commits\b", re.IGNORECASE)),
    ("github.event.head_commit", re.compile(r"\bgithub\.event\.head_commit\b", re.IGNORECASE)),
    ("github.event.discussion", re.compile(r"\bgithub\.event\.discussion\b", re.IGNORECASE)),
    ("github.event.pages", re.compile(r"\bgithub\.event\.pages\b", re.IGNORECASE)),
)


def _load_triage_helpers():
    module_name = "_rxdbdotnet_triage_workflow_helpers"
    existing = sys.modules.get(module_name)
    if existing is not None:
        return existing
    helper_path = Path(__file__).with_name("test_triage_workflow.py")
    spec = importlib.util.spec_from_file_location(module_name, helper_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Unable to load workflow parser helpers from {helper_path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[module_name] = module
    try:
        spec.loader.exec_module(module)
    except Exception:
        sys.modules.pop(module_name, None)
        raise
    return module


_HELPERS = _load_triage_helpers()
_parse_yaml_stdlib = _HELPERS._parse_yaml_stdlib
_normalize_pyyaml_doc = _HELPERS._normalize_pyyaml_doc
_assert_yaml_parity = _HELPERS._assert_yaml_parity
_strict_equal = _HELPERS._strict_equal
_eval_gha_if = _HELPERS._eval_gha_if
_eval_gha_template = _HELPERS._eval_gha_template
load_yaml_file = _HELPERS.load_yaml_file


def _load_yaml_checked(wf_path: Path) -> Any:
    raw = wf_path.read_text(encoding="utf-8")
    stdlib_doc = _parse_yaml_stdlib(raw)
    try:
        import yaml  # type: ignore[import-not-found]
    except ImportError:
        return stdlib_doc
    try:
        pyyaml_doc = _normalize_pyyaml_doc(yaml.safe_load(raw))
    except yaml.YAMLError as exc:
        raise ValueError(f"PyYAML failed to parse {wf_path.name}: {exc}") from exc
    if not _strict_equal(stdlib_doc, pyyaml_doc):
        raise ValueError(f"YAML stdlib/PyYAML mismatch for {wf_path.name}")
    return pyyaml_doc


def _validate_concurrency_block(
    concurrency: Any,
    location: str,
    violations: list[str],
) -> bool:
    if not isinstance(concurrency, dict):
        violations.append(f"invalid-concurrency {location}: concurrency must be a mapping")
        return False
    ok = True
    group = concurrency.get("group")
    if not isinstance(group, str) or not group.strip():
        violations.append(f"invalid-concurrency {location}.group: must be a non-empty string")
        ok = False
    else:
        for label, pattern in UNTRUSTED_CONCURRENCY_PATTERNS:
            if pattern.search(group):
                violations.append(
                    f"untrusted-concurrency-expr {location}.group: references untrusted context {label}"
                )
                ok = False
    cancel = concurrency.get("cancel-in-progress")
    if isinstance(cancel, bool):
        pass
    elif isinstance(cancel, str) and cancel.strip().startswith("${{") and cancel.strip().endswith("}}"):
        pass
    else:
        violations.append(
            f"invalid-concurrency {location}.cancel-in-progress: must be an explicit boolean or GHA expression"
        )
        ok = False
    return ok


def _validate_permissions_mapping(
    permissions: Any,
    location: str,
    *,
    allow_write: bool,
    violations: list[str],
) -> None:
    if not isinstance(permissions, dict):
        violations.append(f"excessive-permissions {location}: must be an explicit mapping, got {permissions!r}")
        return
    for scope, level in permissions.items():
        if not isinstance(scope, str) or scope not in VALID_PERMISSION_SCOPES:
            violations.append(f"excessive-permissions {location}.{scope}: unknown permission scope")
            continue
        if not isinstance(level, str) or level not in VALID_PERMISSION_LEVELS:
            violations.append(f"excessive-permissions {location}.{scope}: invalid permission level {level!r}")
            continue
        if not allow_write and level == "write":
            violations.append(
                f"excessive-permissions {location}.{scope}: top-level permissions must not grant write"
            )


def _has_control_or_nul(value: str) -> bool:
    return any(ord(ch) < 0x20 or ord(ch) == 0x7F for ch in value)


def _parse_canonical_local_workflow_name(uses: str) -> str | None:
    if (
        not uses.startswith("./.github/workflows/")
        or "\\" in uses
        or uses.endswith("/")
        or uses != uses.strip()
        or _has_control_or_nul(uses)
    ):
        return None
    remainder = uses.removeprefix("./.github/workflows/")
    if not remainder or "/" in remainder or remainder in (".", ".."):
        return None
    if Path(remainder).suffix.lower() not in (".yml", ".yaml"):
        return None
    return remainder


def _validate_uses_ref(
    uses: Any,
    location: str,
    workflows_dir: Path,
    violations: list[str],
    *,
    is_job_level: bool = False,
) -> str | None:
    if not isinstance(uses, str) or not uses.strip():
        violations.append(f"unpinned-action {location}: uses must be a non-empty string")
        return None
    if uses != uses.strip() or _has_control_or_nul(uses):
        code = "invalid-local-uses" if uses.strip().startswith("./") else "unpinned-action"
        violations.append(f"{code} {location}: uses contains invalid whitespace or control characters: {uses!r}")
        return None
    if uses.startswith("./"):
        if "\\" in uses or uses.endswith("/"):
            violations.append(f"invalid-local-uses {location}: non-canonical local uses {uses!r}")
            return None
        rel = uses[2:]
        segments = rel.split("/")
        if (
            not rel
            or any(seg in ("", ".", "..") for seg in segments)
            or segments[0] != ".github"
            or len(segments) < 2
        ):
            violations.append(f"invalid-local-uses {location}: non-canonical local uses {uses!r}")
            return None
        if is_job_level and _parse_canonical_local_workflow_name(uses) is None:
            violations.append(
                f"invalid-local-uses {location}: job-level local uses must target a canonical .yml/.yaml file under ./.github/workflows/: {uses!r}"
            )
            return None
        repo_base = workflows_dir.parent.parent
        current = repo_base
        for seg in segments:
            current = current / seg
            if current.is_symlink():
                violations.append(
                    f"invalid-local-uses {location}: symlink path component is not permitted in local uses: {uses!r}"
                )
                return None
        if not current.exists():
            violations.append(f"invalid-local-uses {location}: local uses target missing: {uses!r}")
            return None
        if is_job_level and not current.is_file():
            violations.append(
                f"invalid-local-uses {location}: job-level local uses must target a regular file: {uses!r}"
            )
            return None
        return uses
    segments = uses.split("@", 1)[0].split("/")
    if any(seg in ("", ".", "..") for seg in segments) or not PINNED_ACTION_RE.fullmatch(uses):
        violations.append(f"unpinned-action {location}: action must be pinned to a full 40-hex SHA: {uses!r}")
        return None
    return uses


def validate_workflow_doc(
    filename: str,
    doc: Any,
    workflows_dir: Path,
) -> list[str]:
    violations: list[str] = []
    if not isinstance(doc, dict):
        return [f"workflow-file-boundary {filename}: root YAML document must be a mapping"]

    wf_name = doc.get("name")
    if not isinstance(wf_name, str) or not wf_name.strip():
        violations.append(f"workflow-file-boundary {filename}: missing non-empty workflow name")

    triggers = doc.get("on")
    if not isinstance(triggers, dict) or not triggers:
        violations.append(f"workflow-file-boundary {filename}: missing trigger mapping under 'on'")
    elif "pull_request_target" in triggers:
        violations.append(f"forbidden-trigger {filename}: pull_request_target is forbidden")

    if "permissions" not in doc:
        violations.append(f"missing-permissions {filename}: top-level permissions mapping is required")
    else:
        _validate_permissions_mapping(
            doc["permissions"],
            f"{filename}.permissions",
            allow_write=False,
            violations=violations,
        )

    jobs = doc.get("jobs")
    if not isinstance(jobs, dict) or not jobs:
        violations.append(f"workflow-file-boundary {filename}: missing non-empty jobs mapping")
        return violations

    has_top_concurrency = "concurrency" in doc
    if has_top_concurrency:
        _validate_concurrency_block(doc["concurrency"], f"{filename}.concurrency", violations)

    for job_id, job in jobs.items():
        job_loc = f"{filename}.jobs.{job_id}"
        if not isinstance(job, dict):
            violations.append(f"workflow-file-boundary {job_loc}: job must be a mapping")
            continue

        if "permissions" in job:
            _validate_permissions_mapping(
                job["permissions"],
                f"{job_loc}.permissions",
                allow_write=True,
                violations=violations,
            )

        if "concurrency" in job:
            _validate_concurrency_block(job["concurrency"], f"{job_loc}.concurrency", violations)
        elif not has_top_concurrency:
            violations.append(
                f"missing-concurrency {job_loc}: workflow lacks top-level concurrency and job defines none"
            )

        if "uses" in job:
            _validate_uses_ref(job["uses"], f"{job_loc}.uses", workflows_dir, violations, is_job_level=True)
            continue

        timeout = job.get("timeout-minutes")
        if not isinstance(timeout, int) or isinstance(timeout, bool) or timeout < 1 or timeout > 60:
            violations.append(
                f"missing-timeout {job_loc}: non-reusable job must set timeout-minutes between 1 and 60"
            )

        steps = job.get("steps")
        if not isinstance(steps, list) or not steps:
            violations.append(f"workflow-file-boundary {job_loc}: non-reusable job must define steps")
            continue

        for idx, step in enumerate(steps):
            step_loc = f"{job_loc}.steps[{idx}]"
            if not isinstance(step, dict):
                violations.append(f"workflow-file-boundary {step_loc}: step must be a mapping")
                continue

            uses_raw = step.get("uses")
            if uses_raw is not None:
                _validate_uses_ref(uses_raw, f"{step_loc}.uses", workflows_dir, violations, is_job_level=False)
                if isinstance(uses_raw, str):
                    lowered_uses = uses_raw.lower()
                    if lowered_uses.startswith("actions/checkout@"):
                        step_with = step.get("with")
                        if not isinstance(step_with, dict) or step_with.get("persist-credentials") is not False:
                            violations.append(
                                f"checkout-persist-credentials {step_loc}: actions/checkout must set persist-credentials: false"
                            )
                    elif lowered_uses.startswith("actions/github-script@"):
                        step_with = step.get("with")
                        if isinstance(step_with, dict) and isinstance(step_with.get("script"), str):
                            if "${{" in step_with["script"]:
                                violations.append(
                                    f"script-expression-interpolation {step_loc}.with.script: direct GHA expression interpolation is forbidden"
                                )

            if "run" in step:
                run_body = step["run"]
                if not isinstance(run_body, str) or not run_body.strip():
                    violations.append(f"workflow-file-boundary {step_loc}.run: must be a non-empty string")
                elif "${{" in run_body:
                    violations.append(
                        f"run-expression-interpolation {step_loc}.run: direct GHA expression interpolation in run: is forbidden (bind via env:)"
                    )

    return violations


def _collect_concurrency_groups(
    doc: dict[str, Any],
    *,
    job_id: str | None = None,
    all_jobs: bool = False,
) -> list[tuple[str, str]]:
    groups: list[tuple[str, str]] = []
    top_conc = doc.get("concurrency")
    if isinstance(top_conc, dict) and isinstance(top_conc.get("group"), str):
        groups.append(("workflow", top_conc["group"]))
    jobs = doc.get("jobs")
    if isinstance(jobs, dict):
        if job_id is not None:
            job = jobs.get(job_id)
            if isinstance(job, dict):
                job_conc = job.get("concurrency")
                if isinstance(job_conc, dict) and isinstance(job_conc.get("group"), str):
                    groups.append((f"jobs.{job_id}", job_conc["group"]))
        elif all_jobs:
            for cid, cjob in sorted(jobs.items()):
                if not isinstance(cjob, dict):
                    continue
                job_conc = cjob.get("concurrency")
                if isinstance(job_conc, dict) and isinstance(job_conc.get("group"), str):
                    groups.append((f"jobs.{cid}", job_conc["group"]))
    return groups


def _check_reusable_workflow_concurrency_deadlocks(
    docs_by_name: dict[str, dict[str, Any]],
    violations: list[str],
) -> None:
    """Verify caller workflows and jobs never evaluate to the same case-insensitive group as a local reusable callee."""
    probe_envs: tuple[tuple[str, dict[str, Any]], ...] = (
        (
            "push tag",
            {
                "github": {
                    "event_name": "push",
                    "ref": "refs/tags/v2.0.1",
                    "run_id": "1001",
                },
                "inputs": {},
            },
        ),
        (
            "push branch",
            {
                "github": {
                    "event_name": "push",
                    "ref": "refs/heads/main",
                    "run_id": "1002",
                },
                "inputs": {},
            },
        ),
        (
            "pull_request",
            {
                "github": {
                    "event_name": "pull_request",
                    "ref": "refs/pull/42/merge",
                    "run_id": "1003",
                    "event": {"pull_request": {"number": 42}},
                },
                "inputs": {},
            },
        ),
        (
            "workflow_dispatch with tag",
            {
                "github": {
                    "event_name": "workflow_dispatch",
                    "ref": "refs/heads/main",
                    "run_id": "1004",
                    "event": {"inputs": {"tag": "v2.0.1"}},
                },
                "inputs": {"tag": "v2.0.1"},
            },
        ),
        (
            "workflow_dispatch blank tag",
            {
                "github": {
                    "event_name": "workflow_dispatch",
                    "ref": "refs/heads/main",
                    "run_id": "1005",
                    "event": {"inputs": {"tag": ""}},
                },
                "inputs": {"tag": ""},
            },
        ),
    )

    for caller_name, caller_doc in sorted(docs_by_name.items()):
        caller_wf_name = caller_doc.get("name")
        if not isinstance(caller_wf_name, str):
            continue
        jobs = caller_doc.get("jobs")
        if not isinstance(jobs, dict):
            continue
        for job_id, job in jobs.items():
            if not isinstance(job, dict):
                continue
            uses = job.get("uses")
            if not isinstance(uses, str):
                continue
            callee_name = _parse_canonical_local_workflow_name(uses)
            if callee_name is None:
                continue
            callee_doc = docs_by_name.get(callee_name)
            if callee_doc is None:
                continue

            caller_groups = _collect_concurrency_groups(caller_doc, job_id=job_id)
            callee_groups = _collect_concurrency_groups(callee_doc, all_jobs=True)
            if not caller_groups or not callee_groups:
                continue

            for caller_scope, caller_group_tpl in caller_groups:
                for callee_scope, callee_group_tpl in callee_groups:
                    for case_label, base_env in probe_envs:
                        env = {
                            "github": {**base_env["github"], "workflow": caller_wf_name},
                            "inputs": dict(base_env["inputs"]),
                        }
                        try:
                            caller_group = _eval_gha_template(caller_group_tpl, env)
                            callee_group = _eval_gha_template(callee_group_tpl, env)
                        except ValueError as exc:
                            violations.append(
                                f"concurrency-deadlock {caller_name}.jobs.{job_id} "
                                f"({caller_scope} vs {callee_scope}, {case_label}): "
                                f"unable to evaluate concurrency group ({exc})"
                            )
                            continue
                        if caller_group.lower() == callee_group.lower():
                            violations.append(
                                f"concurrency-deadlock {caller_name}.jobs.{job_id} -> {callee_name} "
                                f"({caller_scope} vs {callee_scope}, {case_label}): "
                                f"case-insensitive group collision {caller_group!r} == {callee_group!r}"
                            )


def validate_workflows_directory(workflows_dir: Path) -> list[str]:
    if workflows_dir.parent.is_symlink() or workflows_dir.is_symlink() or not workflows_dir.is_dir():
        return [f"workflow-file-boundary {workflows_dir}: workflows directory is missing or symlink"]

    workflow_files = sorted(
        p for p in workflows_dir.iterdir() if p.suffix.lower() in (".yml", ".yaml")
    )
    if not workflow_files:
        return [f"workflow-file-boundary {workflows_dir}: zero workflow files found"]

    violations: list[str] = []
    docs_by_name: dict[str, dict[str, Any]] = {}
    for wf_path in workflow_files:
        if wf_path.is_symlink() or not wf_path.is_file():
            violations.append(f"workflow-file-boundary {wf_path.name}: workflow must be a regular non-symlink file")
            continue
        try:
            doc = _load_yaml_checked(wf_path)
        except (OSError, ValueError) as exc:
            violations.append(f"workflow-file-boundary {wf_path.name}: invalid YAML ({exc})")
            continue
        violations.extend(validate_workflow_doc(wf_path.name, doc, workflows_dir))
        if isinstance(doc, dict):
            docs_by_name[wf_path.name] = doc

    _check_reusable_workflow_concurrency_deadlocks(docs_by_name, violations)
    return violations


RELEASE_CONCURRENCY_CASES: tuple[tuple[str, dict[str, Any], str], ...] = (
    (
        "tag push v2.0.1 scopes to release-publish-refs/tags/v2.0.1",
        {
            "github": {
                "workflow": "Release",
                "event_name": "push",
                "ref": "refs/tags/v2.0.1",
                "run_id": "2001",
            },
            "inputs": {},
        },
        "release-publish-refs/tags/v2.0.1",
    ),
    (
        "prerelease tag push v2.1.0-rc.1",
        {
            "github": {
                "workflow": "Release",
                "event_name": "push",
                "ref": "refs/tags/v2.1.0-rc.1",
                "run_id": "2002",
            },
            "inputs": {},
        },
        "release-publish-refs/tags/v2.1.0-rc.1",
    ),
    (
        "workflow_dispatch with tag v2.0.1 matches push tag group",
        {
            "github": {
                "workflow": "Release",
                "event_name": "workflow_dispatch",
                "ref": "refs/heads/main",
                "run_id": "2003",
            },
            "inputs": {"tag": "v2.0.1"},
        },
        "release-publish-refs/tags/v2.0.1",
    ),
    (
        "workflow_dispatch with distinct tag v2.0.2 gets distinct group",
        {
            "github": {
                "workflow": "Release",
                "event_name": "workflow_dispatch",
                "ref": "refs/heads/main",
                "run_id": "2004",
            },
            "inputs": {"tag": "v2.0.2"},
        },
        "release-publish-refs/tags/v2.0.2",
    ),
    (
        "workflow_dispatch blank tag falls back to github.ref",
        {
            "github": {
                "workflow": "Release",
                "event_name": "workflow_dispatch",
                "ref": "refs/heads/main",
                "run_id": "2005",
            },
            "inputs": {"tag": ""},
        },
        "release-publish-refs/heads/main",
    ),
    (
        "push with blank ref falls back to run_id",
        {
            "github": {
                "workflow": "Release",
                "event_name": "push",
                "ref": "",
                "run_id": "2006",
            },
            "inputs": {},
        },
        "release-publish-2006",
    ),
    (
        "push event ignores stray inputs.tag value",
        {
            "github": {
                "workflow": "Release",
                "event_name": "push",
                "ref": "refs/tags/v2.0.1",
                "run_id": "2007",
            },
            "inputs": {"tag": "v9.9.9"},
        },
        "release-publish-refs/tags/v2.0.1",
    ),
)

CI_CANCEL_IN_PROGRESS_CASES: tuple[tuple[str, dict[str, Any], bool], ...] = (
    ("pull_request cancels superseded runs", {"github": {"event_name": "pull_request"}}, True),
    ("push on main never cancels", {"github": {"event_name": "push"}}, False),
    ("workflow_call from release never cancels", {"github": {"event_name": "workflow_call"}}, False),
    ("workflow_dispatch never cancels", {"github": {"event_name": "workflow_dispatch"}}, False),
)


class CrossWorkflowSecurityAndConcurrencyTests(unittest.TestCase):
    def _copy_workflows_to_temp(self) -> Path:
        tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(tmpdir.cleanup)
        dest_workflows = Path(tmpdir.name) / ".github" / "workflows"
        shutil.copytree(WORKFLOWS_DIR, dest_workflows)
        return dest_workflows

    def test_all_four_workflows_exist_match_pyyaml_and_pass_security_guards(self) -> None:
        discovered = {p.name for p in WORKFLOWS_DIR.iterdir() if p.suffix.lower() in (".yml", ".yaml")}
        self.assertEqual(discovered, EXPECTED_WORKFLOW_FILES)

        for wf_name in sorted(EXPECTED_WORKFLOW_FILES):
            with self.subTest(workflow=wf_name):
                wf_path = WORKFLOWS_DIR / wf_name
                raw = wf_path.read_text(encoding="utf-8")
                stdlib_doc = _parse_yaml_stdlib(raw)
                self.assertIsInstance(stdlib_doc, dict)
                try:
                    import yaml  # type: ignore[import-not-found]
                except ImportError:
                    continue
                _assert_yaml_parity(stdlib_doc, _normalize_pyyaml_doc(yaml.safe_load(raw)), wf_name)

        violations = validate_workflows_directory(WORKFLOWS_DIR)
        self.assertEqual(violations, [], "\n".join(violations))

    def test_exact_minimal_permissions_across_all_workflows(self) -> None:
        expected_top = {
            "ci.yml": {"contents": "read"},
            "release.yml": {"contents": "read"},
            "pr-review-signal.yml": {},
            "triage-and-review-gate.yml": {},
        }
        expected_jobs: dict[str, dict[str, dict[str, str] | None]] = {
            "ci.yml": {
                "build-and-test-pr": None,
                "verify-tla": {"contents": "read"},
            },
            "release.yml": {
                "resolve-tag": {},
                "ci": None,
                "release": {"contents": "write", "id-token": "write", "attestations": "write"},
            },
            "pr-review-signal.yml": {
                "signal-pr-event": None,
            },
            "triage-and-review-gate.yml": {
                "auto-assign": {"issues": "write", "pull-requests": "write"},
                "evaluate-external-pr-approval": {"pull-requests": "read", "checks": "write"},
            },
        }
        for wf_name, top_perms in expected_top.items():
            with self.subTest(workflow=wf_name):
                doc = load_yaml_file(WORKFLOWS_DIR / wf_name)
                self.assertEqual(doc.get("permissions"), top_perms)
                jobs = doc["jobs"]
                self.assertEqual(set(jobs.keys()), set(expected_jobs[wf_name].keys()))
                for job_id, job_perms in expected_jobs[wf_name].items():
                    self.assertEqual(jobs[job_id].get("permissions"), job_perms)

    def test_release_workflow_concurrency_scoping_non_deadlock_and_mutations(self) -> None:
        release_doc = load_yaml_file(WORKFLOWS_DIR / "release.yml")
        ci_doc = load_yaml_file(WORKFLOWS_DIR / "ci.yml")

        concurrency = release_doc.get("concurrency")
        self.assertIsInstance(concurrency, dict)
        self.assertIs(concurrency.get("cancel-in-progress"), False)
        release_group_template = concurrency["group"]
        ci_group_template = ci_doc["concurrency"]["group"]

        for case_name, env, expected_group in RELEASE_CONCURRENCY_CASES:
            with self.subTest(case=case_name):
                actual = _eval_gha_template(release_group_template, env)
                self.assertEqual(actual, expected_group)
                # Cross-workflow non-deadlock invariant: Release calling reusable ci.yml
                # evaluates ci.yml with github.workflow == 'Release'; groups must never collide.
                ci_group = _eval_gha_template(ci_group_template, env)
                self.assertNotEqual(actual.lower(), ci_group.lower())

        # Deliberate-break sensitivity on every guard term in release.yml concurrency.group.
        mutations = (
            (
                "drop workflow_dispatch guard",
                re.sub(r"github\.event_name == 'workflow_dispatch'\s*&&\s*", "", release_group_template),
            ),
            (
                "drop inputs.tag truthiness guard",
                re.sub(r"inputs\.tag\s*&&\s*", "", release_group_template),
            ),
            (
                "drop ref fallback to run_id",
                release_group_template.replace("github.ref || github.run_id", "github.ref"),
            ),
            (
                "drop github.ref before run_id",
                release_group_template.replace("github.ref || github.run_id", "github.run_id"),
            ),
        )
        for label, mutated in mutations:
            with self.subTest(mutation=label):
                self.assertNotEqual(mutated, release_group_template)
                self.assertTrue(
                    any(_eval_gha_template(mutated, env) != expected for _, env, expected in RELEASE_CONCURRENCY_CASES),
                    f"Mutation {label!r} was not caught by RELEASE_CONCURRENCY_CASES",
                )

    def test_ci_workflow_concurrency_and_guard_step_wiring(self) -> None:
        ci_doc = load_yaml_file(WORKFLOWS_DIR / "ci.yml")
        concurrency = ci_doc["concurrency"]
        for case_name, env, expected_cancel in CI_CANCEL_IN_PROGRESS_CASES:
            with self.subTest(case=case_name):
                self.assertIs(_eval_gha_if(concurrency["cancel-in-progress"], env), expected_cancel)

        steps = ci_doc["jobs"]["build-and-test-pr"]["steps"]
        run_cmds = [step.get("run", "") for step in steps if isinstance(step, dict)]
        required_cmds = (
            "python3 -B -m unittest scripts/test_check_python_hygiene.py",
            "python3 -B scripts/check-python-hygiene.py",
            "python3 -B -m unittest scripts/test_workflows_security.py",
        )
        for cmd in required_cmds:
            self.assertIn(cmd, run_cmds)

    def test_deliberate_break_negative_mutations_across_all_workflow_guards(self) -> None:
        # 1. Drop concurrency from release.yml
        wf_dir = self._copy_workflows_to_temp()
        rel_path = wf_dir / "release.yml"
        rel_text = rel_path.read_text(encoding="utf-8")
        rel_path.write_text(
            re.sub(r"concurrency:\n(?:  .*\n)+", "", rel_text, count=1),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("missing-concurrency release.yml." in v for v in violations), violations)

        # 2. Drop cancel-in-progress from release.yml concurrency
        wf_dir = self._copy_workflows_to_temp()
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            rel_path.read_text(encoding="utf-8").replace("  cancel-in-progress: false\n", ""),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("invalid-concurrency release.yml.concurrency.cancel-in-progress" in v for v in violations), violations)

        # 3. Colliding case-insensitive concurrency group between release.yml and reusable ci.yml
        wf_dir = self._copy_workflows_to_temp()
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            re.sub(
                r"concurrency:\n(?:  .*\n)+",
                "concurrency:\n  group: release-${{ github.ref }}\n  cancel-in-progress: false\n",
                rel_path.read_text(encoding="utf-8"),
                count=1,
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("concurrency-deadlock release.yml.jobs.ci -> ci.yml" in v for v in violations), violations)

        # 4. Untrusted expression in concurrency.group
        wf_dir = self._copy_workflows_to_temp()
        ci_path = wf_dir / "ci.yml"
        ci_path.write_text(
            ci_path.read_text(encoding="utf-8").replace(
                "group: ${{ github.workflow }}-${{ github.ref }}",
                "group: ${{ github.workflow }}-${{ github.head_ref }}",
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("untrusted-concurrency-expr ci.yml.concurrency.group" in v for v in violations), violations)

        # 5. Missing top-level permissions
        wf_dir = self._copy_workflows_to_temp()
        ci_path = wf_dir / "ci.yml"
        ci_path.write_text(
            ci_path.read_text(encoding="utf-8").replace("permissions:\n  contents: read\n", ""),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("missing-permissions ci.yml" in v for v in violations), violations)

        # 6. Excessive top-level write permission
        wf_dir = self._copy_workflows_to_temp()
        ci_path = wf_dir / "ci.yml"
        ci_path.write_text(
            ci_path.read_text(encoding="utf-8").replace("permissions:\n  contents: read", "permissions:\n  contents: write", 1),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("excessive-permissions ci.yml.permissions.contents" in v for v in violations), violations)

        # 7. Excessive write-all string permission at job level
        wf_dir = self._copy_workflows_to_temp()
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            rel_path.read_text(encoding="utf-8").replace("    permissions: {}", "    permissions: write-all", 1),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("excessive-permissions release.yml.jobs.resolve-tag.permissions" in v for v in violations), violations)

        # 8. Missing persist-credentials: false on actions/checkout
        wf_dir = self._copy_workflows_to_temp()
        ci_path = wf_dir / "ci.yml"
        ci_path.write_text(
            ci_path.read_text(encoding="utf-8").replace("          persist-credentials: false\n", "", 1),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("checkout-persist-credentials ci.yml.jobs.build-and-test-pr" in v for v in violations), violations)

        # 9. Unpinned third-party action tag ref
        wf_dir = self._copy_workflows_to_temp()
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            rel_path.read_text(encoding="utf-8").replace(
                "NuGet/login@8d196754b4036150537f80ac539e15c2f1028841 # v1.2.0",
                "NuGet/login@v1.2.0",
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("unpinned-action release.yml.jobs.release" in v for v in violations), violations)

        # 10. Missing local reusable workflow target
        wf_dir = self._copy_workflows_to_temp()
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            rel_path.read_text(encoding="utf-8").replace(
                "uses: ./.github/workflows/ci.yml",
                "uses: ./.github/workflows/nonexistent.yml",
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("invalid-local-uses release.yml.jobs.ci.uses" in v for v in violations), violations)

        # 11. Direct GHA expression interpolation in run: step
        wf_dir = self._copy_workflows_to_temp()
        ci_path = wf_dir / "ci.yml"
        ci_path.write_text(
            ci_path.read_text(encoding="utf-8").replace(
                "run: dotnet restore --locked-mode",
                "run: echo ${{ github.event.pull_request.title }} && dotnet restore --locked-mode",
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("run-expression-interpolation ci.yml.jobs.build-and-test-pr" in v for v in violations), violations)

        # 12. Direct GHA expression interpolation in actions/github-script with.script
        wf_dir = self._copy_workflows_to_temp()
        triage_path = wf_dir / "triage-and-review-gate.yml"
        triage_path.write_text(
            triage_path.read_text(encoding="utf-8").replace(
                "const MAINTAINER = 'richardzip';",
                "const MAINTAINER = '${{ github.actor }}';",
                1,
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("script-expression-interpolation triage-and-review-gate.yml.jobs.auto-assign" in v for v in violations), violations)

        # 13. Forbidden pull_request_target trigger
        wf_dir = self._copy_workflows_to_temp()
        sig_path = wf_dir / "pr-review-signal.yml"
        sig_path.write_text(
            sig_path.read_text(encoding="utf-8").replace("  pull_request:\n", "  pull_request_target:\n", 1),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("forbidden-trigger pr-review-signal.yml" in v for v in violations), violations)

        # 14. Missing job timeout-minutes
        wf_dir = self._copy_workflows_to_temp()
        sig_path = wf_dir / "pr-review-signal.yml"
        sig_path.write_text(
            sig_path.read_text(encoding="utf-8").replace("    timeout-minutes: 5\n", ""),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(any("missing-timeout pr-review-signal.yml.jobs.signal-pr-event" in v for v in violations), violations)

    def test_scope_boundary_negative_probe_rejects_unhardened_new_workflow(self) -> None:
        wf_dir = self._copy_workflows_to_temp()
        (wf_dir / "extra-probe.yml").write_text(
            textwrap.dedent(
                """\
                name: Extra Probe
                on:
                  pull_request:
                jobs:
                  probe:
                    runs-on: ubuntu-24.04
                    steps:
                      - uses: actions/checkout@v4
                      - run: echo "${{ github.event.pull_request.title }}"
                """
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        for expected_code in (
            "missing-permissions extra-probe.yml",
            "missing-concurrency extra-probe.yml.jobs.probe",
            "missing-timeout extra-probe.yml.jobs.probe",
            "unpinned-action extra-probe.yml.jobs.probe.steps[0].uses",
            "checkout-persist-credentials extra-probe.yml.jobs.probe.steps[0]",
            "run-expression-interpolation extra-probe.yml.jobs.probe.steps[1].run",
        ):
            self.assertTrue(
                any(expected_code in v for v in violations),
                f"Expected violation {expected_code!r} in {violations}",
            )

    def test_noncanonical_local_and_remote_uses_rejected(self) -> None:
        bad_job_uses = (
            ("backslash local workflow", r"./.github\workflows\ci.yml"),
            ("internal dot segment local workflow", "./.github/./workflows/ci.yml"),
            ("empty path segment local workflow", "./.github/workflows//ci.yml"),
            ("trailing slash directory", "./.github/workflows/"),
            ("directory without trailing slash", "./.github/workflows"),
        )
        for label, bad_ref in bad_job_uses:
            with self.subTest(case=label):
                wf_dir = self._copy_workflows_to_temp()
                rel_path = wf_dir / "release.yml"
                rel_path.write_text(
                    rel_path.read_text(encoding="utf-8").replace(
                        "uses: ./.github/workflows/ci.yml",
                        f"uses: '{bad_ref}'",
                    ),
                    encoding="utf-8",
                )
                violations = validate_workflows_directory(wf_dir)
                self.assertTrue(
                    any("invalid-local-uses release.yml.jobs.ci.uses" in v for v in violations),
                    violations,
                )

        # Symlink workflow file cannot be used as a job-level reusable workflow.
        wf_dir = self._copy_workflows_to_temp()
        (wf_dir / "ci_link.yml").symlink_to(wf_dir / "ci.yml")
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            rel_path.read_text(encoding="utf-8").replace(
                "uses: ./.github/workflows/ci.yml",
                "uses: ./.github/workflows/ci_link.yml",
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any("invalid-local-uses release.yml.jobs.ci.uses" in v for v in violations),
            violations,
        )

        # Directory named *.yml cannot be used as a job-level reusable workflow.
        wf_dir = self._copy_workflows_to_temp()
        (wf_dir / "dir_wf.yml").mkdir()
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            rel_path.read_text(encoding="utf-8").replace(
                "uses: ./.github/workflows/ci.yml",
                "uses: ./.github/workflows/dir_wf.yml",
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any("invalid-local-uses release.yml.jobs.ci.uses" in v for v in violations),
            violations,
        )

        # Non-workflow local directory is rejected for job-level uses, accepted for step-level uses.
        wf_dir = self._copy_workflows_to_temp()
        local_action = wf_dir.parent / "actions" / "local-act"
        local_action.mkdir(parents=True)
        rel_path = wf_dir / "release.yml"
        rel_path.write_text(
            rel_path.read_text(encoding="utf-8").replace(
                "uses: ./.github/workflows/ci.yml",
                "uses: ./.github/actions/local-act",
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any("invalid-local-uses release.yml.jobs.ci.uses" in v for v in violations),
            violations,
        )

        # Positive: canonical step-level local action directory passes cleanly; intermediate symlink dir fails.
        wf_dir = self._copy_workflows_to_temp()
        real_action_root = wf_dir.parent / "actions" / "real-dir"
        (real_action_root / "sub").mkdir(parents=True)
        link_dir = wf_dir.parent / "actions" / "link-dir"
        link_dir.symlink_to(real_action_root)
        (wf_dir / "local-step.yml").write_text(
            textwrap.dedent(
                """\
                name: Local Step
                on:
                  push:
                    branches: [ main ]
                concurrency:
                  group: local-step-${{ github.ref }}
                  cancel-in-progress: false
                permissions: {}
                jobs:
                  ok:
                    runs-on: ubuntu-24.04
                    timeout-minutes: 5
                    steps:
                      - uses: ./.github/actions/real-dir/sub
                """
            ),
            encoding="utf-8",
        )
        self.assertEqual(validate_workflows_directory(wf_dir), [])

        (wf_dir / "local-step.yml").write_text(
            (wf_dir / "local-step.yml")
            .read_text(encoding="utf-8")
            .replace("./.github/actions/real-dir/sub", "./.github/actions/link-dir/sub"),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any("invalid-local-uses local-step.yml.jobs.ok.steps[0].uses" in v for v in violations),
            violations,
        )

        # Remote action refs with '.' segments must be rejected.
        for bad_remote in (
            "owner/repo/.@3d3c42e5aac5ba805825da76410c181273ba90b1",
            "owner/./repo@3d3c42e5aac5ba805825da76410c181273ba90b1",
        ):
            with self.subTest(remote=bad_remote):
                wf_dir = self._copy_workflows_to_temp()
                ci_path = wf_dir / "ci.yml"
                ci_path.write_text(
                    ci_path.read_text(encoding="utf-8").replace(
                        "actions/setup-dotnet@0f4a354dd5547a28c70b7853dbd95d5b67886e73",
                        bad_remote,
                    ),
                    encoding="utf-8",
                )
                violations = validate_workflows_directory(wf_dir)
                self.assertTrue(
                    any("unpinned-action ci.yml.jobs.build-and-test-pr" in v for v in violations),
                    violations,
                )

    def test_job_level_concurrency_and_pr_branch_push_deadlocks_detected(self) -> None:
        # 1. Caller with ONLY job-level concurrency on reusable call colliding with ci.yml.
        wf_dir = self._copy_workflows_to_temp()
        (wf_dir / "caller-job-conc.yml").write_text(
            textwrap.dedent(
                """\
                name: CallerJob
                on:
                  push:
                    branches: [ main ]
                permissions:
                  contents: read
                jobs:
                  invoke-ci:
                    concurrency:
                      group: callerjob-${{ github.ref }}
                      cancel-in-progress: false
                    uses: ./.github/workflows/ci.yml
                """
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any("concurrency-deadlock caller-job-conc.yml.jobs.invoke-ci -> ci.yml" in v for v in violations),
            violations,
        )

        # 2. Local reusable callee with ONLY job-level concurrency colliding with caller workflow-level concurrency.
        wf_dir = self._copy_workflows_to_temp()
        (wf_dir / "callee-job-conc.yml").write_text(
            textwrap.dedent(
                """\
                name: CalleeJob
                on:
                  workflow_call:
                permissions: {}
                jobs:
                  worker:
                    concurrency:
                      group: shared-lock-${{ github.ref }}
                      cancel-in-progress: false
                    runs-on: ubuntu-24.04
                    timeout-minutes: 5
                    steps:
                      - run: echo ok
                """
            ),
            encoding="utf-8",
        )
        (wf_dir / "caller-wf-conc.yml").write_text(
            textwrap.dedent(
                """\
                name: CallerWf
                on:
                  push:
                    branches: [ main ]
                concurrency:
                  group: SHARED-LOCK-${{ github.ref }}
                  cancel-in-progress: false
                permissions: {}
                jobs:
                  run-callee:
                    uses: ./.github/workflows/callee-job-conc.yml
                """
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any(
                "concurrency-deadlock caller-wf-conc.yml.jobs.run-callee -> callee-job-conc.yml" in v
                for v in violations
            ),
            violations,
        )

        # 3. Caller job-level concurrency colliding with callee job-level concurrency is detected.
        (wf_dir / "caller-wf-conc.yml").write_text(
            textwrap.dedent(
                """\
                name: CallerWf
                on:
                  push:
                    branches: [ main ]
                permissions: {}
                jobs:
                  run-callee:
                    concurrency:
                      group: shared-lock-${{ github.ref }}
                      cancel-in-progress: false
                    uses: ./.github/workflows/callee-job-conc.yml
                """
            ),
            encoding="utf-8",
        )
        violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any(
                "concurrency-deadlock caller-wf-conc.yml.jobs.run-callee -> callee-job-conc.yml" in v
                and "jobs.run-callee vs jobs.worker" in v
                for v in violations
            ),
            violations,
        )

        # 4. Positive: disjoint job-level concurrency between caller job and callee job passes cleanly.
        (wf_dir / "caller-wf-conc.yml").write_text(
            textwrap.dedent(
                """\
                name: CallerWf
                on:
                  push:
                    branches: [ main ]
                permissions: {}
                jobs:
                  run-callee:
                    concurrency:
                      group: distinct-caller-${{ github.ref }}
                      cancel-in-progress: false
                    uses: ./.github/workflows/callee-job-conc.yml
                """
            ),
            encoding="utf-8",
        )
        self.assertEqual(validate_workflows_directory(wf_dir), [])

        # 5. Collisions occurring exclusively on pull_request or branch push triggers are detected.
        trigger_cases = (
            (
                "pull_request",
                "${{ (github.event_name == 'pull_request' && format('{0}-{1}', github.workflow, github.ref)) || format('safe-pr-{0}', github.run_id) }}",
            ),
            (
                "push branch",
                "${{ (github.event_name == 'push' && github.ref == 'refs/heads/main' && format('{0}-{1}', github.workflow, github.ref)) || format('safe-branch-{0}', github.run_id) }}",
            ),
        )
        for expected_probe, group_expr in trigger_cases:
            with self.subTest(probe=expected_probe):
                wf_dir = self._copy_workflows_to_temp()
                (wf_dir / "probe-caller.yml").write_text(
                    textwrap.dedent(
                        f"""\
                        name: ProbeCaller
                        on:
                          pull_request:
                            branches: [ main ]
                          push:
                            branches: [ main ]
                        concurrency:
                          group: "{group_expr}"
                          cancel-in-progress: false
                        permissions:
                          contents: read
                        jobs:
                          call-ci:
                            uses: ./.github/workflows/ci.yml
                        """
                    ),
                    encoding="utf-8",
                )
                violations = validate_workflows_directory(wf_dir)
                self.assertTrue(
                    any(
                        "concurrency-deadlock probe-caller.yml.jobs.call-ci -> ci.yml" in v
                        and expected_probe in v
                        for v in violations
                    ),
                    violations,
                )

    def test_pyyaml_yaml_error_reported_as_workflow_file_boundary(self) -> None:
        wf_dir = self._copy_workflows_to_temp()

        class FakeYAMLError(Exception):
            pass

        def fake_safe_load(_raw: str) -> Any:
            raise FakeYAMLError("simulated YAML syntax error")

        fake_yaml = types.SimpleNamespace(YAMLError=FakeYAMLError, safe_load=fake_safe_load)
        with mock.patch.dict(sys.modules, {"yaml": fake_yaml}):
            violations = validate_workflows_directory(wf_dir)
        self.assertTrue(
            any("workflow-file-boundary ci.yml: invalid YAML" in v for v in violations),
            violations,
        )

        try:
            import yaml  # type: ignore[import-not-found]
        except ImportError:
            yaml = None
        if yaml is not None:
            (wf_dir / "bad-alias.yml").write_text(
                "name: *bad\non:\n  push:\njobs:\n  b:\n    runs-on: ubuntu-24.04\n    timeout-minutes: 5\n    steps:\n      - run: echo ok\n",
                encoding="utf-8",
            )
            violations = validate_workflows_directory(wf_dir)
            self.assertTrue(
                any("workflow-file-boundary bad-alias.yml: invalid YAML" in v for v in violations),
                violations,
            )


if __name__ == "__main__":
    unittest.main()

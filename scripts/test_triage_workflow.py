#!/usr/bin/env python3
"""Static security, configuration, and behavioral tests for RxDBDotNet triage
and external-PR approval gate automation.
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import textwrap
import unittest
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
CODEOWNERS_PATH = REPO_ROOT / ".github" / "CODEOWNERS"
BUG_REPORT_TEMPLATE_PATH = REPO_ROOT / ".github" / "ISSUE_TEMPLATE" / "bug_report.yml"
FEATURE_REQUEST_TEMPLATE_PATH = REPO_ROOT / ".github" / "ISSUE_TEMPLATE" / "feature_request.yml"
DEPENDABOT_PATH = REPO_ROOT / ".github" / "dependabot.yml"
PR_REVIEW_SIGNAL_WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "pr-review-signal.yml"
TRIAGE_WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "triage-and-review-gate.yml"
CI_WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "ci.yml"

MAINTAINER = "richardzip"
EXPECTED_GITHUB_SCRIPT_USES = (
    "actions/github-script@3a2844b7e9c422d3c10d287c895573f7108da1b3"
)
PINNED_ACTION_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_./-]+)?@[0-9a-f]{40}$")
SHA_1 = "1111111111111111111111111111111111111111"
SHA_2 = "2222222222222222222222222222222222222222"


def _strip_yaml_comment(raw: str) -> str:
    """Strip an unquoted trailing YAML comment (# preceded by start or whitespace)."""
    in_single = False
    in_double = False
    escaped = False
    for idx, ch in enumerate(raw):
        if escaped:
            escaped = False
            continue
        if in_double and ch == "\\":
            escaped = True
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == "#" and not in_single and not in_double:
            if idx == 0 or raw[idx - 1].isspace():
                return raw[:idx].rstrip()
    return raw.rstrip()


def _parse_yaml_scalar(value: str) -> Any:
    """Parse a single-line YAML scalar, inline sequence, or empty mapping."""
    cleaned = _strip_yaml_comment(value).strip()
    if cleaned == "{}":
        return {}
    if cleaned == "[]":
        return []
    if cleaned.startswith("[") and cleaned.endswith("]"):
        inner = cleaned[1:-1].strip()
        if not inner:
            return []
        items: list[Any] = []
        current: list[str] = []
        in_single = False
        in_double = False
        for ch in inner:
            if ch == "'" and not in_double:
                in_single = not in_single
                current.append(ch)
            elif ch == '"' and not in_single:
                in_double = not in_double
                current.append(ch)
            elif ch == "," and not in_single and not in_double:
                items.append(_parse_yaml_scalar("".join(current)))
                current = []
            else:
                current.append(ch)
        if current:
            items.append(_parse_yaml_scalar("".join(current)))
        return items
    if (cleaned.startswith('"') and cleaned.endswith('"')) or (
        cleaned.startswith("'") and cleaned.endswith("'")
    ):
        if cleaned[0] == "'":
            return cleaned[1:-1].replace("''", "'")
        return json.loads(cleaned)
    lowered = cleaned.lower()
    if lowered == "true":
        return True
    if lowered == "false":
        return False
    if lowered in ("null", "~"):
        return None
    if re.fullmatch(r"-?[0-9]+", cleaned):
        return int(cleaned)
    return cleaned


def _split_mapping_entry(text: str) -> tuple[str, str]:
    """Split a YAML mapping line into (key, value_part), respecting quotes."""
    in_single = False
    in_double = False
    for idx, ch in enumerate(text):
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == ":" and not in_single and not in_double:
            if idx + 1 == len(text) or text[idx + 1].isspace():
                key = _parse_yaml_scalar(text[:idx].strip())
                return str(key), text[idx + 1 :].strip()
    raise ValueError(f"Expected YAML mapping entry, got: {text!r}")


def _parse_yaml_stdlib(text: str) -> Any:
    """Parse standard GitHub Actions / Dependabot / Issue Form YAML using stdlib only."""
    lines = text.splitlines()
    total = len(lines)

    def next_significant(index: int) -> int:
        while index < total:
            stripped = lines[index].strip()
            if stripped and not stripped.startswith("#"):
                return index
            index += 1
        return total

    def parse_block_scalar(start_index: int, parent_indent: int, header: str) -> tuple[str, int]:
        style = header[0]  # '|' or '>'
        chomp = header[1:] if len(header) > 1 else ""
        raw_block: list[str] = []
        block_indent: int | None = None
        idx = start_index
        while idx < total:
            line = lines[idx]
            if not line.strip():
                raw_block.append("")
                idx += 1
                continue
            indent = len(line) - len(line.lstrip(" "))
            if indent <= parent_indent:
                break
            if block_indent is None:
                block_indent = indent
            raw_block.append(line[block_indent:] if len(line) >= block_indent else "")
            idx += 1

        if style == "|":
            content = "\n".join(raw_block)
        else:
            out_parts: list[str] = []
            prev_kind: str | None = None  # "plain", "more_indented", "blank"
            for entry in raw_block:
                if entry == "":
                    if prev_kind == "plain":
                        out_parts.append("\n")
                    elif prev_kind in ("more_indented", "blank"):
                        out_parts.append("\n")
                    prev_kind = "blank"
                elif entry[0].isspace():
                    if prev_kind is not None:
                        out_parts.append("\n")
                    out_parts.append(entry)
                    prev_kind = "more_indented"
                else:
                    if prev_kind == "plain":
                        out_parts.append(" ")
                    elif prev_kind == "more_indented":
                        out_parts.append("\n")
                    out_parts.append(entry)
                    prev_kind = "plain"
            content = "".join(out_parts)

        if chomp == "-":
            content = content.rstrip("\n")
        elif chomp == "":
            content = content.rstrip("\n") + "\n"
        return content, idx

    def parse_node(index: int, expected_indent: int) -> tuple[Any, int]:
        index = next_significant(index)
        if index >= total:
            return None, index
        line = lines[index]
        indent = len(line) - len(line.lstrip(" "))
        if indent < expected_indent:
            return None, index
        content = line[indent:]
        if content == "-" or content.startswith("- "):
            return parse_sequence(index, indent)
        return parse_mapping(index, indent)

    def parse_sequence(index: int, seq_indent: int) -> tuple[list[Any], int]:
        result: list[Any] = []
        while True:
            index = next_significant(index)
            if index >= total:
                break
            line = lines[index]
            indent = len(line) - len(line.lstrip(" "))
            if indent < seq_indent:
                break
            if indent > seq_indent:
                raise ValueError(f"Unexpected indentation at line {index + 1}: {line!r}")
            content = line[indent:]
            if not (content == "-" or content.startswith("- ")):
                break
            item_text = content[1:].lstrip(" ")
            if not item_text or item_text.startswith("#"):
                child, index = parse_node(index + 1, seq_indent + 1)
                result.append(child)
                continue
            cleaned_item = _strip_yaml_comment(item_text)
            if cleaned_item in ("|", "|-", "|+", ">", ">-", ">+"):
                block, index = parse_block_scalar(index + 1, seq_indent, cleaned_item)
                result.append(block)
                continue
            # Check if the list item begins an inline mapping (e.g. "- name: foo").
            try:
                key, val_part = _split_mapping_entry(item_text)
            except ValueError:
                result.append(_parse_yaml_scalar(item_text))
                index += 1
                continue

            item_indent = indent + 2
            mapping: dict[str, Any] = {}
            val_clean = _strip_yaml_comment(val_part)
            if val_clean in ("|", "|-", "|+", ">", ">-", ">+"):
                mapping[key], index = parse_block_scalar(index + 1, item_indent, val_clean)
            elif val_clean == "":
                next_idx = next_significant(index + 1)
                if next_idx < total and (len(lines[next_idx]) - len(lines[next_idx].lstrip(" "))) > item_indent:
                    mapping[key], index = parse_node(next_idx, item_indent + 1)
                else:
                    mapping[key] = None
                    index += 1
            else:
                mapping[key] = _parse_yaml_scalar(val_part)
                index += 1

            # Merge any subsequent sibling keys belonging to this list-item mapping.
            next_idx = next_significant(index)
            if next_idx < total:
                next_indent = len(lines[next_idx]) - len(lines[next_idx].lstrip(" "))
                if next_indent == item_indent and not lines[next_idx][next_indent:].startswith("- "):
                    extra, index = parse_mapping(next_idx, item_indent)
                    mapping.update(extra)
            result.append(mapping)
        return result, index

    def parse_mapping(index: int, map_indent: int) -> tuple[dict[str, Any], int]:
        result: dict[str, Any] = {}
        while True:
            index = next_significant(index)
            if index >= total:
                break
            line = lines[index]
            indent = len(line) - len(line.lstrip(" "))
            if indent < map_indent:
                break
            if indent > map_indent:
                raise ValueError(f"Unexpected indentation at line {index + 1}: {line!r}")
            content = line[indent:]
            if content == "-" or content.startswith("- "):
                break
            key, val_part = _split_mapping_entry(content)
            val_clean = _strip_yaml_comment(val_part)
            if val_clean in ("|", "|-", "|+", ">", ">-", ">+"):
                result[key], index = parse_block_scalar(index + 1, map_indent, val_clean)
            elif val_clean == "":
                next_idx = next_significant(index + 1)
                if next_idx < total:
                    next_line = lines[next_idx]
                    next_indent = len(next_line) - len(next_line.lstrip(" "))
                    next_content = next_line[next_indent:]
                    if next_indent > map_indent or (
                        next_indent == map_indent
                        and (next_content == "-" or next_content.startswith("- "))
                    ):
                        result[key], index = parse_node(next_idx, next_indent)
                        continue
                result[key] = None
                index += 1
            else:
                result[key] = _parse_yaml_scalar(val_part)
                index += 1
        return result, index

    parsed, _ = parse_node(0, 0)
    return parsed


def load_yaml_file(path: Path) -> Any:
    """Load and validate a YAML file using stdlib (cross-checked with PyYAML when installed)."""
    raw = path.read_text(encoding="utf-8")
    parsed = _parse_yaml_stdlib(raw)
    try:
        import yaml  # type: ignore[import-not-found]
    except ImportError:
        return parsed

    # PyYAML 1.1 treats bare `on` as boolean True; normalize top-level True -> "on".
    pyyaml_loaded = yaml.safe_load(raw)
    if isinstance(pyyaml_loaded, dict) and True in pyyaml_loaded and "on" not in pyyaml_loaded:
        pyyaml_loaded = {("on" if k is True else k): v for k, v in pyyaml_loaded.items()}
    if not isinstance(pyyaml_loaded, type(parsed)):
        raise AssertionError(f"YAML type mismatch for {path}")
    return pyyaml_loaded


def _extract_job_script(workflow_doc: dict[str, Any], job_id: str) -> str:
    jobs = workflow_doc["jobs"]
    steps = jobs[job_id]["steps"]
    scripts = [
        step["with"]["script"]
        for step in steps
        if isinstance(step, dict)
        and isinstance(step.get("with"), dict)
        and isinstance(step["with"].get("script"), str)
    ]
    if len(scripts) != 1:
        raise AssertionError(f"Expected exactly 1 github-script block in job {job_id!r}, found {len(scripts)}")
    return scripts[0]


def _run_workflow_script(
    script_source: str,
    context: dict[str, Any],
    api_fixtures: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Execute the exact inline actions/github-script JS block in Node.js with mock Octokit."""
    node_bin = shutil.which("node")
    if node_bin is None:
        raise AssertionError("node is required on PATH to execute workflow script tests")

    harness = textwrap.dedent(
        """
        const fs = require('node:fs');
        const input = JSON.parse(fs.readFileSync(0, 'utf8'));
        const { scriptSource, context, fixtures } = input;

        const calls = {
          addAssignees: [],
          requestReviewers: [],
          pullsGet: [],
          pullsList: [],
          listReviews: [],
          checksCreate: [],
          logs: [],
        };

        const core = {
          info(msg) { calls.logs.push({ level: 'info', msg: String(msg) }); },
          warning(msg) { calls.logs.push({ level: 'warning', msg: String(msg) }); },
          error(msg) { calls.logs.push({ level: 'error', msg: String(msg) }); },
          setFailed(msg) { calls.logs.push({ level: 'failed', msg: String(msg) }); },
        };

        const pullsByNumber = fixtures.pullsByNumber || {};
        const openPullsPages = fixtures.openPullsPages || [];
        const reviewPagesByPr = fixtures.reviewPagesByPr || {};

        const rest = {
          issues: {
            async addAssignees(params) {
              calls.addAssignees.push(params);
              return { status: 201, data: {} };
            },
          },
          pulls: {
            async get(params) {
              calls.pullsGet.push(params);
              const pr = pullsByNumber[String(params.pull_number)];
              if (!pr) {
                const err = new Error(`PR #${params.pull_number} not found`);
                err.status = 404;
                throw err;
              }
              return { status: 200, data: pr };
            },
            async list(params) {
              calls.pullsList.push(params);
              const page = Number(params.page || 1);
              return { status: 200, data: openPullsPages[page - 1] || [] };
            },
            async listReviews(params) {
              calls.listReviews.push(params);
              const pages = reviewPagesByPr[String(params.pull_number)] || [];
              const page = Number(params.page || 1);
              return { status: 200, data: pages[page - 1] || [] };
            },
            async requestReviewers(params) {
              calls.requestReviewers.push(params);
              return { status: 201, data: {} };
            },
          },
          checks: {
            async create(params) {
              calls.checksCreate.push(params);
              return { status: 201, data: { id: calls.checksCreate.length } };
            },
          },
        };

        const github = {
          rest,
          async paginate(endpointFn, params) {
            const results = [];
            let page = 1;
            while (true) {
              const response = await endpointFn({ ...params, page });
              const items = Array.isArray(response.data) ? response.data : [];
              results.push(...items);
              if (items.length === 0) {
                break;
              }
              page += 1;
            }
            return results;
          },
        };

        (async () => {
          const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
          const fn = new AsyncFunction('github', 'context', 'core', scriptSource);
          try {
            await fn(github, context, core);
            process.stdout.write(JSON.stringify({ ok: true, calls }));
          } catch (err) {
            process.stdout.write(
              JSON.stringify({
                ok: false,
                error: err && err.message ? err.message : String(err),
                calls,
              }),
            );
          }
        })();
        """
    )

    payload = json.dumps(
        {
            "scriptSource": script_source,
            "context": context,
            "fixtures": api_fixtures or {},
        }
    )
    proc = subprocess.run(
        [node_bin, "-e", harness],
        input=payload,
        capture_output=True,
        text=True,
        check=True,
    )
    return json.loads(proc.stdout)


class TriageConfigAndWorkflowSecurityTests(unittest.TestCase):
    def test_codeowners_assigns_default_maintainer(self) -> None:
        self.assertTrue(CODEOWNERS_PATH.is_file(), "Missing .github/CODEOWNERS")
        active_rules = [
            line.strip()
            for line in CODEOWNERS_PATH.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.strip().startswith("#")
        ]
        self.assertEqual(active_rules, [f"* @{MAINTAINER}"])

    def test_issue_templates_preassign_maintainer(self) -> None:
        for template_path in (BUG_REPORT_TEMPLATE_PATH, FEATURE_REQUEST_TEMPLATE_PATH):
            with self.subTest(template=template_path.name):
                doc = load_yaml_file(template_path)
                self.assertIsInstance(doc, dict)
                self.assertEqual(doc.get("assignees"), [MAINTAINER])

    def test_dependabot_assigns_and_requests_maintainer_on_all_ecosystems(self) -> None:
        doc = load_yaml_file(DEPENDABOT_PATH)
        self.assertIsInstance(doc, dict)
        updates = doc.get("updates")
        self.assertIsInstance(updates, list)
        ecosystems = [entry.get("package-ecosystem") for entry in updates]
        self.assertEqual(ecosystems, ["nuget", "npm", "github-actions"])
        for entry in updates:
            with self.subTest(ecosystem=entry.get("package-ecosystem")):
                self.assertEqual(entry.get("assignees"), [MAINTAINER])
                self.assertEqual(entry.get("reviewers"), [MAINTAINER])

    def test_pr_review_signal_workflow_is_zero_privilege_and_hardened(self) -> None:
        raw = PR_REVIEW_SIGNAL_WORKFLOW_PATH.read_text(encoding="utf-8")
        doc = load_yaml_file(PR_REVIEW_SIGNAL_WORKFLOW_PATH)

        self.assertEqual(doc.get("name"), "PR Review Signal")
        self.assertEqual(doc.get("permissions"), {})

        triggers = doc.get("on", {})
        self.assertEqual(set(triggers.keys()), {"pull_request_review"})
        self.assertEqual(triggers["pull_request_review"]["types"], ["submitted", "dismissed"])

        concurrency = doc.get("concurrency", {})
        self.assertIn("group", concurrency)
        self.assertIs(concurrency.get("cancel-in-progress"), False)

        # Must never check out code or interpolate untrusted expressions into shell commands.
        self.assertNotIn("actions/checkout", raw)
        jobs = doc.get("jobs", {})
        self.assertEqual(set(jobs.keys()), {"signal-pr-review"})
        job = jobs["signal-pr-review"]
        self.assertNotIn("permissions", job)
        self.assertIn(MAINTAINER, str(job.get("if", "")))
        self.assertIn("dismissed", str(job.get("if", "")))
        self.assertIn("commented", str(job.get("if", "")))
        for step in job.get("steps", []):
            self.assertNotIn("uses", step)
            run_body = step.get("run", "")
            self.assertNotIn("${{", run_body)

    def test_triage_workflow_structure_permissions_and_pinning(self) -> None:
        raw = TRIAGE_WORKFLOW_PATH.read_text(encoding="utf-8")
        doc = load_yaml_file(TRIAGE_WORKFLOW_PATH)

        # Least-privilege top-level permissions.
        self.assertEqual(doc.get("permissions"), {})

        # Zero actions/checkout anywhere in the workflow.
        self.assertNotIn("actions/checkout", raw)

        # Triggers: all run on trusted default branch (issues, pull_request_target, workflow_run, workflow_dispatch).
        triggers = doc.get("on", {})
        self.assertEqual(
            set(triggers.keys()),
            {"issues", "pull_request_target", "workflow_run", "workflow_dispatch"},
        )
        self.assertEqual(triggers["issues"]["types"], ["opened"])
        self.assertEqual(
            triggers["pull_request_target"]["types"],
            ["opened", "synchronize", "reopened"],
        )
        self.assertEqual(triggers["workflow_run"]["workflows"], ["PR Review Signal"])
        self.assertEqual(triggers["workflow_run"]["types"], ["completed"])
        # Must NOT directly trigger on pull_request_review (fork PRs receive read-only GITHUB_TOKEN).
        self.assertNotIn("pull_request_review", triggers)
        self.assertNotIn("pull_request", triggers)

        # Concurrency must serialize per PR head / issue without cancelling in-progress updates.
        concurrency = doc.get("concurrency", {})
        self.assertIs(concurrency.get("cancel-in-progress"), False)
        group_expr = str(concurrency.get("group", ""))
        self.assertIn("triage-and-review-gate-", group_expr)
        self.assertIn("github.event.pull_request.head.sha", group_expr)
        self.assertIn("github.event.workflow_run.head_sha", group_expr)
        self.assertIn("github.event.issue.number", group_expr)

        # Per-job permissions and action SHA pinning.
        jobs = doc.get("jobs", {})
        self.assertEqual(set(jobs.keys()), {"auto-assign", "evaluate-external-pr-approval"})

        auto_assign = jobs["auto-assign"]
        self.assertEqual(
            auto_assign.get("permissions"),
            {"issues": "write", "pull-requests": "write"},
        )
        eval_job = jobs["evaluate-external-pr-approval"]
        self.assertEqual(
            eval_job.get("permissions"),
            {"pull-requests": "read", "checks": "write"},
        )
        # Job name must remain distinct from published check run name.
        self.assertEqual(eval_job.get("name"), "evaluate-external-pr-approval")
        self.assertNotEqual(eval_job.get("name"), "external-pr-approval")

        for job_id, job in jobs.items():
            for step in job.get("steps", []):
                uses = step.get("uses")
                self.assertIsInstance(uses, str, f"Step in {job_id} must use pinned action")
                self.assertRegex(uses, PINNED_ACTION_RE)
                self.assertEqual(uses, EXPECTED_GITHUB_SCRIPT_USES)
                script_body = step.get("with", {}).get("script", "")
                self.assertNotIn(
                    "${{",
                    script_body,
                    f"Untrusted GitHub expression interpolation found in {job_id} script",
                )
                self.assertNotIn("github.event.", script_body)

    def test_ci_workflow_executes_triage_workflow_tests(self) -> None:
        ci_doc = load_yaml_file(CI_WORKFLOW_PATH)
        steps = ci_doc["jobs"]["build-and-test-pr"]["steps"]
        run_cmds = [step.get("run", "") for step in steps if isinstance(step, dict)]
        self.assertIn("python3 -B -m unittest scripts/test_triage_workflow.py", run_cmds)

        # Ensure triage test runs after actions/setup-node so Node 22.x is guaranteed on PATH.
        node_idx = next(
            i for i, step in enumerate(steps) if str(step.get("uses", "")).startswith("actions/setup-node@")
        )
        triage_idx = next(
            i
            for i, step in enumerate(steps)
            if step.get("run") == "python3 -B -m unittest scripts/test_triage_workflow.py"
        )
        self.assertGreater(triage_idx, node_idx)

    def test_stdlib_yaml_parser_matches_pyyaml_across_managed_files(self) -> None:
        managed_files = (
            BUG_REPORT_TEMPLATE_PATH,
            FEATURE_REQUEST_TEMPLATE_PATH,
            DEPENDABOT_PATH,
            PR_REVIEW_SIGNAL_WORKFLOW_PATH,
            TRIAGE_WORKFLOW_PATH,
            CI_WORKFLOW_PATH,
        )
        for path in managed_files:
            with self.subTest(file=path.name):
                raw = path.read_text(encoding="utf-8")
                stdlib_doc = _parse_yaml_stdlib(raw)
                self.assertIsInstance(stdlib_doc, dict)
                try:
                    import yaml  # type: ignore[import-not-found]
                except ImportError:
                    continue
                pyyaml_doc = yaml.safe_load(raw)
                if isinstance(pyyaml_doc, dict) and True in pyyaml_doc and "on" not in pyyaml_doc:
                    pyyaml_doc = {("on" if k is True else k): v for k, v in pyyaml_doc.items()}
                self.assertEqual(stdlib_doc, pyyaml_doc)


class AutoAssignScriptBehaviorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        doc = load_yaml_file(TRIAGE_WORKFLOW_PATH)
        cls.script = _extract_job_script(doc, "auto-assign")

    def test_issue_opened_assigns_maintainer_without_review_request(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "issues",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "issue": {"number": 201},
                "payload": {"issue": {"number": 201}},
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(
            res["calls"]["addAssignees"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "issue_number": 201, "assignees": [MAINTAINER]}],
        )
        self.assertEqual(res["calls"]["pullsGet"], [])
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_maintainer_pr_assigns_without_requesting_self_review(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "pull_request_target",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "issue": {"number": 202},
                "payload": {"pull_request": {"number": 202}},
            },
            api_fixtures={
                "pullsByNumber": {
                    "202": {
                        "number": 202,
                        "state": "open",
                        "user": {"login": "RichardZip"},
                        "requested_reviewers": [],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(len(res["calls"]["addAssignees"]), 1)
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_external_pr_assigns_and_requests_maintainer_review(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "pull_request_target",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "issue": {"number": 203},
                "payload": {"pull_request": {"number": 203}},
            },
            api_fixtures={
                "pullsByNumber": {
                    "203": {
                        "number": 203,
                        "state": "open",
                        "user": {"login": "external-contributor"},
                        "requested_reviewers": [],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(len(res["calls"]["addAssignees"]), 1)
        self.assertEqual(
            res["calls"]["requestReviewers"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "pull_number": 203, "reviewers": [MAINTAINER]}],
        )

    def test_external_pr_already_requested_skips_duplicate_review_request(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "pull_request_target",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "issue": {"number": 204},
                "payload": {"pull_request": {"number": 204}},
            },
            api_fixtures={
                "pullsByNumber": {
                    "204": {
                        "number": 204,
                        "state": "open",
                        "user": {"login": "dependabot[bot]"},
                        "requested_reviewers": [{"login": "RichardZip"}],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(len(res["calls"]["addAssignees"]), 1)
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_closed_pr_skips_review_request_cleanly(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "pull_request_target",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "issue": {"number": 205},
                "payload": {"pull_request": {"number": 205}},
            },
            api_fixtures={
                "pullsByNumber": {
                    "205": {
                        "number": 205,
                        "state": "closed",
                        "user": {"login": "external-contributor"},
                        "requested_reviewers": [],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(len(res["calls"]["addAssignees"]), 1)
        self.assertEqual(res["calls"]["requestReviewers"], [])


class ExternalPrApprovalGateBehaviorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        doc = load_yaml_file(TRIAGE_WORKFLOW_PATH)
        cls.script = _extract_job_script(doc, "evaluate-external-pr-approval")

    @staticmethod
    def _make_pr(
        number: int = 300,
        *,
        state: str = "open",
        author: str = "external-contributor",
        head_repo: str | None = "external-contributor/RxDBDotNet",
        base_repo: str | None = "Ziptility/RxDBDotNet",
        head_sha: str | None = SHA_1,
        head_ref: str = "feature-branch",
    ) -> dict[str, Any]:
        return {
            "number": number,
            "state": state,
            "user": {"login": author},
            "head": {
                "sha": head_sha,
                "ref": head_ref,
                "repo": None if head_repo is None else {"full_name": head_repo},
            },
            "base": {
                "repo": None if base_repo is None else {"full_name": base_repo},
            },
        }

    def _eval_pr_target(
        self,
        pr: dict[str, Any],
        review_pages: list[list[dict[str, Any]]] | None = None,
    ) -> dict[str, Any]:
        pr_num = pr["number"]
        return _run_workflow_script(
            self.script,
            context={
                "eventName": "pull_request_target",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {"pull_request": {"number": pr_num}},
            },
            api_fixtures={
                "pullsByNumber": {str(pr_num): pr},
                "reviewPagesByPr": {str(pr_num): review_pages or []},
            },
        )

    def test_same_repo_maintainer_pr_is_exempt_and_succeeds(self) -> None:
        pr = self._make_pr(
            author="RichardZip",
            head_repo="ziptility/rxdbdotnet",
            base_repo="Ziptility/RxDBDotNet",
        )
        res = self._eval_pr_target(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["listReviews"], [])
        self.assertEqual(len(res["calls"]["checksCreate"]), 1)
        check = res["calls"]["checksCreate"][0]
        self.assertEqual(check["name"], "external-pr-approval")
        self.assertEqual(check["head_sha"], SHA_1)
        self.assertEqual(check["status"], "completed")
        self.assertEqual(check["conclusion"], "success")
        self.assertIn(MAINTAINER, check["output"]["summary"])

    def test_fork_pr_by_maintainer_is_not_exempt_fail_closed(self) -> None:
        pr = self._make_pr(
            author=MAINTAINER,
            head_repo=f"{MAINTAINER}/RxDBDotNet",
            base_repo="Ziptility/RxDBDotNet",
        )
        res = self._eval_pr_target(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_deleted_fork_pr_by_maintainer_is_not_exempt_fail_closed(self) -> None:
        pr = self._make_pr(author=MAINTAINER, head_repo=None, base_repo="Ziptility/RxDBDotNet")
        res = self._eval_pr_target(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_missing_base_and_head_repo_never_false_matches_fail_closed(self) -> None:
        pr = self._make_pr(author=MAINTAINER, head_repo=None, base_repo=None)
        res = self._eval_pr_target(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_missing_head_sha_fails_closed(self) -> None:
        pr = self._make_pr(author=MAINTAINER, head_repo="Ziptility/RxDBDotNet", head_sha="")
        res = self._eval_pr_target(pr)
        self.assertFalse(res["ok"])
        self.assertIn("head.sha", res["error"])
        self.assertEqual(res["calls"]["checksCreate"], [])

    def test_closed_pr_exits_cleanly_without_check_run(self) -> None:
        pr = self._make_pr(state="closed")
        res = self._eval_pr_target(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"], [])

    def test_external_pr_with_no_reviews_fails(self) -> None:
        res = self._eval_pr_target(self._make_pr())
        self.assertTrue(res["ok"], res)
        check = res["calls"]["checksCreate"][0]
        self.assertEqual(check["conclusion"], "failure")
        self.assertIn(MAINTAINER, check["output"]["summary"])

    def test_dependabot_same_repo_pr_requires_maintainer_approval(self) -> None:
        pr = self._make_pr(
            author="dependabot[bot]",
            head_repo="Ziptility/RxDBDotNet",
            base_repo="Ziptility/RxDBDotNet",
        )
        before = self._eval_pr_target(pr)
        self.assertTrue(before["ok"], before)
        self.assertEqual(before["calls"]["checksCreate"][0]["conclusion"], "failure")

        after = self._eval_pr_target(
            pr,
            review_pages=[
                [
                    {
                        "id": 10,
                        "user": {"login": MAINTAINER},
                        "state": "APPROVED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    }
                ]
            ],
        )
        self.assertTrue(after["ok"], after)
        self.assertEqual(after["calls"]["checksCreate"][0]["conclusion"], "success")

    def test_approval_from_non_maintainer_fails(self) -> None:
        res = self._eval_pr_target(
            self._make_pr(),
            review_pages=[
                [
                    {
                        "id": 11,
                        "user": {"login": "some-other-user"},
                        "state": "APPROVED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    }
                ]
            ],
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_commented_or_pending_review_from_maintainer_fails(self) -> None:
        res = self._eval_pr_target(
            self._make_pr(),
            review_pages=[
                [
                    {
                        "id": 12,
                        "user": {"login": MAINTAINER},
                        "state": "COMMENTED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    },
                    {
                        "id": 13,
                        "user": {"login": MAINTAINER},
                        "state": "PENDING",
                        "commit_id": SHA_1,
                        "submitted_at": None,
                    },
                ]
            ],
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_stale_commit_approval_from_maintainer_fails(self) -> None:
        res = self._eval_pr_target(
            self._make_pr(head_sha=SHA_2),
            review_pages=[
                [
                    {
                        "id": 14,
                        "user": {"login": MAINTAINER},
                        "state": "APPROVED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    }
                ]
            ],
        )
        self.assertTrue(res["ok"], res)
        check = res["calls"]["checksCreate"][0]
        self.assertEqual(check["conclusion"], "failure")
        self.assertIn("stale commit", check["output"]["summary"])

    def test_comment_after_approval_does_not_revoke_approval(self) -> None:
        res = self._eval_pr_target(
            self._make_pr(head_sha=SHA_1),
            review_pages=[
                [
                    {
                        "id": 20,
                        "user": {"login": MAINTAINER},
                        "state": "APPROVED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    },
                    {
                        "id": 21,
                        "user": {"login": MAINTAINER},
                        "state": "COMMENTED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:05:00Z",
                    },
                ]
            ],
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "success")

    def test_changes_requested_or_dismissed_after_approval_fails(self) -> None:
        for later_state in ("CHANGES_REQUESTED", "DISMISSED"):
            with self.subTest(later_state=later_state):
                res = self._eval_pr_target(
                    self._make_pr(head_sha=SHA_1),
                    review_pages=[
                        [
                            {
                                "id": 30,
                                "user": {"login": MAINTAINER},
                                "state": "APPROVED",
                                "commit_id": SHA_1,
                                "submitted_at": "2026-12-13T10:00:00Z",
                            },
                            {
                                "id": 31,
                                "user": {"login": MAINTAINER},
                                "state": later_state,
                                "commit_id": SHA_1,
                                "submitted_at": "2026-12-13T10:05:00Z",
                            },
                        ]
                    ],
                )
                self.assertTrue(res["ok"], res)
                self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_chronological_sort_breaks_same_second_ties_by_numeric_id_and_handles_missing_timestamps(
        self,
    ) -> None:
        # Newer numeric id on same timestamp is APPROVED -> success.
        res_pass = self._eval_pr_target(
            self._make_pr(head_sha=SHA_1),
            review_pages=[
                [
                    {
                        "id": 100,
                        "user": {"login": MAINTAINER},
                        "state": "APPROVED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    },
                    {
                        "id": 99,
                        "user": {"login": MAINTAINER},
                        "state": "CHANGES_REQUESTED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    },
                    {
                        "id": 50,
                        "user": {"login": MAINTAINER},
                        "state": "DISMISSED",
                        "commit_id": SHA_1,
                        "submitted_at": None,
                    },
                    {
                        "id": 49,
                        "user": {"login": MAINTAINER},
                        "state": "CHANGES_REQUESTED",
                        "commit_id": SHA_1,
                        "submitted_at": None,
                    },
                ]
            ],
        )
        self.assertTrue(res_pass["ok"], res_pass)
        self.assertEqual(res_pass["calls"]["checksCreate"][0]["conclusion"], "success")

        # Newer numeric id on same timestamp is CHANGES_REQUESTED -> failure.
        res_fail = self._eval_pr_target(
            self._make_pr(head_sha=SHA_1),
            review_pages=[
                [
                    {
                        "id": 101,
                        "user": {"login": MAINTAINER},
                        "state": "CHANGES_REQUESTED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    },
                    {
                        "id": 100,
                        "user": {"login": MAINTAINER},
                        "state": "APPROVED",
                        "commit_id": SHA_1,
                        "submitted_at": "2026-12-13T10:00:00Z",
                    },
                ]
            ],
        )
        self.assertTrue(res_fail["ok"], res_fail)
        self.assertEqual(res_fail["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_paginates_all_reviews_across_multiple_pages(self) -> None:
        page1 = [
            {
                "id": i,
                "user": {"login": "other-reviewer"},
                "state": "COMMENTED",
                "commit_id": SHA_1,
                "submitted_at": f"2026-12-13T09:{i % 60:02d}:00Z",
            }
            for i in range(1, 5)
        ]
        page2 = [
            {
                "id": 500,
                "user": {"login": MAINTAINER},
                "state": "APPROVED",
                "commit_id": SHA_1,
                "submitted_at": "2026-12-13T11:00:00Z",
            }
        ]
        res = self._eval_pr_target(self._make_pr(head_sha=SHA_1), review_pages=[page1, page2])
        self.assertTrue(res["ok"], res)
        self.assertEqual(len(res["calls"]["listReviews"]), 3)  # page 1, page 2, empty page 3
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "success")

    def test_workflow_run_uses_direct_pull_requests_for_same_repo_pr(self) -> None:
        dependabot_pr = self._make_pr(
            number=405,
            author="dependabot[bot]",
            head_repo="Ziptility/RxDBDotNet",
            head_sha=SHA_1,
            head_ref="dependabot/nuget/minor",
        )
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request_review",
                        "conclusion": "success",
                        "pull_requests": [{"number": 405}, {"number": 405}],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={
                "pullsByNumber": {"405": dependabot_pr},
                "reviewPagesByPr": {
                    "405": [
                        [
                            {
                                "id": 599,
                                "user": {"login": MAINTAINER},
                                "state": "APPROVED",
                                "commit_id": SHA_1,
                                "submitted_at": "2026-12-13T11:55:00Z",
                            }
                        ]
                    ]
                },
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["pullsList"], [])
        self.assertEqual([call["pull_number"] for call in res["calls"]["pullsGet"]], [405])
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "success")

    def test_workflow_run_resolves_fork_pr_with_redacted_pull_requests_array(self) -> None:
        fork_pr = self._make_pr(
            number=410,
            author="fork-contributor",
            head_repo="fork-contributor/RxDBDotNet",
            head_sha=SHA_1,
            head_ref="fix-docs",
        )
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request_review",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": SHA_1,
                        "head_branch": "fix-docs",
                        "head_repository": {"full_name": "fork-contributor/RxDBDotNet"},
                    }
                },
            },
            api_fixtures={
                "openPullsPages": [[self._make_pr(number=409, head_sha=SHA_2)], [fork_pr]],
                "pullsByNumber": {"410": fork_pr},
                "reviewPagesByPr": {
                    "410": [
                        [
                            {
                                "id": 600,
                                "user": {"login": MAINTAINER},
                                "state": "APPROVED",
                                "commit_id": SHA_1,
                                "submitted_at": "2026-12-13T12:00:00Z",
                            }
                        ]
                    ]
                },
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(len(res["calls"]["checksCreate"]), 1)
        self.assertEqual(res["calls"]["checksCreate"][0]["head_sha"], SHA_1)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "success")

    def test_workflow_run_disambiguates_multiple_prs_sharing_same_head_sha(self) -> None:
        pr_a = self._make_pr(
            number=420,
            author="fork-a",
            head_repo="fork-a/RxDBDotNet",
            head_sha=SHA_1,
            head_ref="patch-1",
        )
        pr_b = self._make_pr(
            number=421,
            author="fork-b",
            head_repo="fork-b/RxDBDotNet",
            head_sha=SHA_1,
            head_ref="patch-2",
        )
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request_review",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": SHA_1,
                        "head_branch": "patch-2",
                        "head_repository": {"full_name": "fork-b/RxDBDotNet"},
                    }
                },
            },
            api_fixtures={
                "openPullsPages": [[pr_a, pr_b]],
                "pullsByNumber": {"420": pr_a, "421": pr_b},
                "reviewPagesByPr": {
                    "421": [
                        [
                            {
                                "id": 601,
                                "user": {"login": MAINTAINER},
                                "state": "APPROVED",
                                "commit_id": SHA_1,
                                "submitted_at": "2026-12-13T12:00:00Z",
                            }
                        ]
                    ]
                },
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual([call["pull_number"] for call in res["calls"]["pullsGet"]], [421])
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "success")

    def test_workflow_run_with_no_matching_open_pr_exits_cleanly(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request_review",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={"openPullsPages": [[self._make_pr(number=430, head_sha=SHA_2)]]},
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"], [])

    def test_workflow_dispatch_validates_pull_number_and_evaluates_open_prs(self) -> None:
        for bad_input in ("abc", "0", "-5", "42; echo hi", "1.5", "999999999999999999999"):
            with self.subTest(bad_input=bad_input):
                res = _run_workflow_script(
                    self.script,
                    context={
                        "eventName": "workflow_dispatch",
                        "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                        "payload": {"inputs": {"pull_number": bad_input}},
                    },
                )
                self.assertFalse(res["ok"])
                self.assertIn("Invalid pull_number input", res["error"])
                self.assertEqual(res["calls"]["checksCreate"], [])

        # Explicit valid PR number.
        pr = self._make_pr(number=440, head_sha=SHA_1)
        res_single = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_dispatch",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {"inputs": {"pull_number": "440"}},
            },
            api_fixtures={"pullsByNumber": {"440": pr}},
        )
        self.assertTrue(res_single["ok"], res_single)
        self.assertEqual([call["pull_number"] for call in res_single["calls"]["pullsGet"]], [440])
        self.assertEqual(res_single["calls"]["checksCreate"][0]["conclusion"], "failure")

        # Blank input evaluates all open PRs.
        pr_other = self._make_pr(
            number=441,
            author=MAINTAINER,
            head_repo="Ziptility/RxDBDotNet",
            head_sha=SHA_2,
        )
        res_all = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_dispatch",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {"inputs": {"pull_number": ""}},
            },
            api_fixtures={
                "openPullsPages": [[pr, pr_other]],
                "pullsByNumber": {"440": pr, "441": pr_other},
            },
        )
        self.assertTrue(res_all["ok"], res_all)
        self.assertEqual(
            [(c["head_sha"], c["conclusion"]) for c in res_all["calls"]["checksCreate"]],
            [(SHA_1, "failure"), (SHA_2, "success")],
        )


if __name__ == "__main__":
    unittest.main()

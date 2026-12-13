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

    def line_indent(index: int) -> tuple[int, str]:
        line = lines[index]
        indent = len(line) - len(line.lstrip(" "))
        content = line[indent:]
        if content.startswith("\t"):
            raise ValueError(f"Tab indentation is not allowed in YAML at line {index + 1}: {line!r}")
        return indent, content

    def parse_block_scalar(start_index: int, parent_indent: int, header: str) -> tuple[str, int]:
        style = header[0]  # '|' or '>'
        chomp = header[1:] if len(header) > 1 else ""
        raw_block: list[str] = []
        block_indent: int | None = None
        max_leading_blank_spaces = 0
        idx = start_index
        while idx < total:
            line = lines[idx]
            if not line.strip():
                if block_indent is None:
                    max_leading_blank_spaces = max(max_leading_blank_spaces, len(line))
                    raw_block.append("")
                elif style == "|" and len(line) > block_indent:
                    raw_block.append(line[block_indent:])
                else:
                    raw_block.append("")
                idx += 1
                continue
            indent = len(line) - len(line.lstrip(" "))
            if indent <= parent_indent:
                if line[indent:].startswith("\t"):
                    raise ValueError(f"Tab indentation is not allowed in YAML at line {idx + 1}: {line!r}")
                break
            if block_indent is None:
                if max_leading_blank_spaces > indent:
                    raise ValueError(
                        f"Leading blank line exceeds block scalar indentation at line {idx + 1}: {line!r}"
                    )
                block_indent = indent
            elif indent < block_indent:
                raise ValueError(
                    f"Malformed block scalar dedent at line {idx + 1}: "
                    f"indent {indent} is less than block indent {block_indent}"
                )
            raw_block.append(line[block_indent:])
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
        elif chomp == "+":
            if raw_block:
                content = content + "\n"
        else:
            stripped = content.rstrip("\n")
            content = f"{stripped}\n" if stripped else ""
        return content, idx

    def parse_mapping_value(index: int, parent_indent: int, val_part: str) -> tuple[Any, int]:
        val_clean = _strip_yaml_comment(val_part)
        if val_clean in ("|", "|-", "|+", ">", ">-", ">+"):
            return parse_block_scalar(index + 1, parent_indent, val_clean)
        if val_clean == "":
            next_idx = next_significant(index + 1)
            if next_idx < total:
                next_indent, next_content = line_indent(next_idx)
                if next_indent > parent_indent or (
                    next_indent == parent_indent
                    and (next_content == "-" or next_content.startswith("- "))
                ):
                    return parse_node(next_idx, next_indent)
            return None, index + 1
        return _parse_yaml_scalar(val_part), index + 1

    def parse_node(index: int, expected_indent: int) -> tuple[Any, int]:
        index = next_significant(index)
        if index >= total:
            return None, index
        indent, content = line_indent(index)
        if indent < expected_indent:
            return None, index
        if content == "-" or content.startswith("- "):
            return parse_sequence(index, indent)
        return parse_mapping(index, indent)

    def parse_sequence(index: int, seq_indent: int) -> tuple[list[Any], int]:
        result: list[Any] = []
        while True:
            index = next_significant(index)
            if index >= total:
                break
            indent, content = line_indent(index)
            if indent < seq_indent:
                break
            if indent > seq_indent:
                raise ValueError(f"Unexpected indentation at line {index + 1}: {lines[index]!r}")
            if not (content == "-" or content.startswith("- ")):
                break
            after_dash = content[1:]
            item_text = after_dash.lstrip(" ")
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

            item_indent = indent + 1 + (len(after_dash) - len(item_text))
            mapping: dict[str, Any] = {}
            mapping[key], index = parse_mapping_value(index, item_indent, val_part)

            # Merge any subsequent sibling keys belonging to this list-item mapping.
            next_idx = next_significant(index)
            if next_idx < total:
                next_indent, next_content = line_indent(next_idx)
                if next_indent == item_indent and not (
                    next_content == "-" or next_content.startswith("- ")
                ):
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
            indent, content = line_indent(index)
            if indent < map_indent:
                break
            if indent > map_indent:
                raise ValueError(f"Unexpected indentation at line {index + 1}: {lines[index]!r}")
            if content == "-" or content.startswith("- "):
                break
            key, val_part = _split_mapping_entry(content)
            result[key], index = parse_mapping_value(index, map_indent, val_part)
        return result, index

    parsed, end_idx = parse_node(0, 0)
    remaining = next_significant(end_idx)
    if remaining < total:
        raise ValueError(f"Unexpected trailing YAML at line {remaining + 1}: {lines[remaining]!r}")
    return parsed


def _normalize_pyyaml_doc(doc: Any) -> Any:
    """Normalize PyYAML 1.1 top-level boolean True key from bare `on:` back to 'on'."""
    if isinstance(doc, dict) and True in doc and "on" not in doc:
        return {("on" if k is True else k): v for k, v in doc.items()}
    return doc


def _strict_equal(left: Any, right: Any) -> bool:
    if type(left) is not type(right):
        return False
    if isinstance(left, dict):
        return left.keys() == right.keys() and all(_strict_equal(left[k], right[k]) for k in left)
    if isinstance(left, list):
        return len(left) == len(right) and all(_strict_equal(a, b) for a, b in zip(left, right))
    return left == right


def _assert_yaml_parity(stdlib_doc: Any, pyyaml_doc: Any, label: str) -> None:
    if not _strict_equal(stdlib_doc, pyyaml_doc):
        raise AssertionError(
            f"YAML stdlib/PyYAML mismatch for {label}: stdlib={stdlib_doc!r} != pyyaml={pyyaml_doc!r}"
        )


def load_yaml_file(path: Path) -> Any:
    """Load and validate a YAML file using stdlib (cross-checked with PyYAML when installed)."""
    raw = path.read_text(encoding="utf-8")
    parsed = _parse_yaml_stdlib(raw)
    try:
        import yaml  # type: ignore[import-not-found]
    except ImportError:
        return parsed

    pyyaml_loaded = _normalize_pyyaml_doc(yaml.safe_load(raw))
    _assert_yaml_parity(parsed, pyyaml_loaded, str(path))
    return pyyaml_loaded


_GHA_TOKEN_RE = re.compile(
    r"""
      (?P<LPAREN>\()
    | (?P<RPAREN>\))
    | (?P<COMMA>,)
    | (?P<OR>\|\|)
    | (?P<AND>&&)
    | (?P<EQ>==)
    | (?P<NEQ>!=)
    | (?P<NOT>!)
    | (?P<DOT>\.)
    | (?P<STRING>'(?:''|[^'])*')
    | (?P<NUMBER>-?[0-9]+(?:\.[0-9]+)?)
    | (?P<IDENT>[A-Za-z_][A-Za-z0-9_-]*)
    """,
    re.VERBOSE,
)


def _tokenize_gha_expr(expr: str) -> list[tuple[str, str]]:
    tokens: list[tuple[str, str]] = []
    pos = 0
    length = len(expr)
    while pos < length:
        if expr[pos].isspace():
            pos += 1
            continue
        match = _GHA_TOKEN_RE.match(expr, pos)
        if match is None:
            raise ValueError(f"Unsupported or invalid GHA expression syntax at offset {pos}: {expr[pos:]!r}")
        kind = match.lastgroup
        assert kind is not None
        tokens.append((kind, match.group(kind)))
        pos = match.end()
    return tokens


def _gha_truthy(value: Any) -> bool:
    if value is None:
        return False
    if isinstance(value, bool):
        return value
    if isinstance(value, (int, float)):
        return value != 0 and value == value
    if isinstance(value, str):
        return len(value) > 0
    return True


def _gha_to_number(value: Any) -> float:
    if value is None:
        return 0.0
    if isinstance(value, bool):
        return 1.0 if value else 0.0
    if isinstance(value, (int, float)):
        return float(value)
    if isinstance(value, str):
        stripped = value.strip()
        if stripped == "":
            return 0.0
        try:
            return float(stripped)
        except ValueError:
            return float("nan")
    return float("nan")


def _gha_equal(left: Any, right: Any) -> bool:
    if type(left) is type(right):
        if isinstance(left, str):
            return left.lower() == right.lower()
        if isinstance(left, (dict, list)):
            return left is right
        return left == right
    if (
        isinstance(left, (int, float))
        and not isinstance(left, bool)
        and isinstance(right, (int, float))
        and not isinstance(right, bool)
    ):
        return left == right
    return _gha_to_number(left) == _gha_to_number(right)


def _gha_lookup(env: dict[str, Any], parts: list[str]) -> Any:
    current: Any = env
    for part in parts:
        if not isinstance(current, dict):
            return None
        if part in current:
            current = current[part]
            continue
        target = part.lower()
        found = False
        for key, value in current.items():
            if isinstance(key, str) and key.lower() == target:
                current = value
                found = True
                break
        if not found:
            return None
    return current


def _eval_gha_expr(expr: str, env: dict[str, Any]) -> Any:
    tokens = _tokenize_gha_expr(expr)
    if not tokens:
        raise ValueError("Empty GitHub Actions expression")
    pos = 0

    def peek() -> tuple[str, str] | None:
        return tokens[pos] if pos < len(tokens) else None

    def consume(expected_kind: str | None = None) -> tuple[str, str]:
        nonlocal pos
        if pos >= len(tokens):
            raise ValueError(f"Unexpected end of GHA expression: {expr!r}")
        tok = tokens[pos]
        if expected_kind is not None and tok[0] != expected_kind:
            raise ValueError(f"Expected {expected_kind}, got {tok!r} in {expr!r}")
        pos += 1
        return tok

    def parse_or() -> Any:
        val = parse_and()
        while (tok := peek()) is not None and tok[0] == "OR":
            consume("OR")
            rhs = parse_and()
            if not _gha_truthy(val):
                val = rhs
        return val

    def parse_and() -> Any:
        val = parse_equality()
        while (tok := peek()) is not None and tok[0] == "AND":
            consume("AND")
            rhs = parse_equality()
            if _gha_truthy(val):
                val = rhs
        return val

    def parse_equality() -> Any:
        val = parse_unary()
        while (tok := peek()) is not None and tok[0] in ("EQ", "NEQ"):
            op, _ = consume()
            rhs = parse_unary()
            eq = _gha_equal(val, rhs)
            val = eq if op == "EQ" else not eq
        return val

    def parse_unary() -> Any:
        tok = peek()
        if tok is not None and tok[0] == "NOT":
            consume("NOT")
            return not _gha_truthy(parse_unary())
        return parse_primary()

    def parse_primary() -> Any:
        tok = peek()
        if tok is None:
            raise ValueError(f"Unexpected end of GHA expression: {expr!r}")
        kind, text = tok
        if kind == "LPAREN":
            consume("LPAREN")
            val = parse_or()
            consume("RPAREN")
            return val
        if kind == "STRING":
            consume("STRING")
            return text[1:-1].replace("''", "'")
        if kind == "NUMBER":
            consume("NUMBER")
            return float(text) if "." in text else int(text)
        if kind == "IDENT":
            consume("IDENT")
            if (nxt := peek()) is not None and nxt[0] == "LPAREN":
                consume("LPAREN")
                args: list[Any] = []
                if (after_open := peek()) is None or after_open[0] != "RPAREN":
                    args.append(parse_or())
                    while (sep := peek()) is not None and sep[0] == "COMMA":
                        consume("COMMA")
                        args.append(parse_or())
                consume("RPAREN")
                if text.lower() != "format":
                    raise ValueError(f"Unsupported GHA function {text!r} in {expr!r}")
                if not args:
                    raise ValueError(f"format() requires a format string in {expr!r}")
                return _gha_format(_gha_to_string(args[0]), args[1:])
            parts = [text]
            while (nxt := peek()) is not None and nxt[0] == "DOT":
                consume("DOT")
                _, prop = consume("IDENT")
                parts.append(prop)
            if len(parts) == 1:
                lowered = text.lower()
                if lowered == "true":
                    return True
                if lowered == "false":
                    return False
                if lowered == "null":
                    return None
            return _gha_lookup(env, parts)
        raise ValueError(f"Unexpected token {tok!r} in GHA expression: {expr!r}")

    result = parse_or()
    if pos != len(tokens):
        raise ValueError(f"Unexpected trailing token {tokens[pos]!r} in GHA expression: {expr!r}")
    return result


def _find_gha_expr_end(text: str, start: int) -> int:
    idx = start
    length = len(text)
    in_single = False
    while idx < length:
        ch = text[idx]
        if ch == "'":
            if in_single and idx + 1 < length and text[idx + 1] == "'":
                idx += 2
                continue
            in_single = not in_single
            idx += 1
            continue
        if not in_single and text[idx : idx + 2] == "}}":
            return idx
        idx += 1
    return -1


def _eval_gha_if(raw_expr: Any, env: dict[str, Any]) -> bool:
    """Evaluate a GitHub Actions `if:` condition expression to a boolean."""
    if not isinstance(raw_expr, str) or not raw_expr.strip():
        raise ValueError(f"Expected non-empty GHA if expression, got {raw_expr!r}")
    text = raw_expr.strip()
    if text.startswith("${{"):
        end = _find_gha_expr_end(text, 3)
        if end != len(text) - 2:
            raise ValueError(f"Invalid '${{{{' wrapper in GHA if expression: {raw_expr!r}")
        text = text[3:end].strip()
    return _gha_truthy(_eval_gha_expr(text, env))


def _gha_to_string(value: Any) -> str:
    if value is None:
        return ""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, float):
        return str(int(value)) if value.is_integer() else str(value)
    if isinstance(value, str):
        return value
    raise ValueError(f"Cannot coerce {type(value).__name__} to GHA template string")


def _gha_format(template: str, values: list[Any]) -> str:
    out: list[str] = []
    idx = 0
    length = len(template)
    while idx < length:
        ch = template[idx]
        if ch == "{":
            if idx + 1 < length and template[idx + 1] == "{":
                out.append("{")
                idx += 2
                continue
            close = template.find("}", idx + 1)
            if close == -1:
                raise ValueError(f"Unclosed placeholder in format string: {template!r}")
            slot = template[idx + 1 : close]
            if not slot.isdigit():
                raise ValueError(f"Invalid format placeholder {{{slot}}} in {template!r}")
            arg_idx = int(slot)
            if arg_idx >= len(values):
                raise ValueError(f"Format placeholder {{{arg_idx}}} out of range in {template!r}")
            out.append(_gha_to_string(values[arg_idx]))
            idx = close + 1
            continue
        if ch == "}":
            if idx + 1 < length and template[idx + 1] == "}":
                out.append("}")
                idx += 2
                continue
            raise ValueError(f"Unmatched '}}' in format string: {template!r}")
        out.append(ch)
        idx += 1
    return "".join(out)


def _eval_gha_template(template: Any, env: dict[str, Any]) -> str:
    """Evaluate a GitHub Actions string template containing `${{ ... }}` expressions."""
    if not isinstance(template, str):
        raise ValueError(f"Expected string GHA template, got {template!r}")
    parts: list[str] = []
    pos = 0
    length = len(template)
    while pos < length:
        start = template.find("${{", pos)
        if start == -1:
            parts.append(template[pos:])
            break
        parts.append(template[pos:start])
        end = _find_gha_expr_end(template, start + 3)
        if end == -1:
            raise ValueError(f"Unclosed '${{{{' in GHA template: {template!r}")
        inner_expr = template[start + 3 : end]
        parts.append(_gha_to_string(_eval_gha_expr(inner_expr, env)))
        pos = end + 2
    return "".join(parts)


def _assert_no_gha_expressions(value: Any, location: str) -> None:
    """Recursively verify no `${{` GitHub Actions expression interpolation appears in parsed YAML."""
    if isinstance(value, str):
        if "${{" in value:
            raise AssertionError(f"Disallowed GitHub Actions expression interpolation in {location}")
        return
    if isinstance(value, list):
        for idx, item in enumerate(value):
            _assert_no_gha_expressions(item, f"{location}[{idx}]")
        return
    if isinstance(value, dict):
        for key, item in value.items():
            _assert_no_gha_expressions(key, f"{location}.<key:{key}>")
            _assert_no_gha_expressions(item, f"{location}.{key}")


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


PR_REVIEW_SIGNAL_CONCURRENCY_CASES: tuple[tuple[str, dict[str, Any], str], ...] = (
    (
        "pull_request on pr 42",
        {
            "github": {
                "run_id": "1001",
                "event_name": "pull_request",
                "event": {"action": "opened", "pull_request": {"number": 42}},
            }
        },
        "pr-signal-pull_request-42",
    ),
    (
        "decisive maintainer pull_request_review on same pr 42",
        {
            "github": {
                "run_id": "1002",
                "event_name": "pull_request_review",
                "event": {
                    "action": "submitted",
                    "pull_request": {"number": 42},
                    "review": {"state": "approved", "user": {"login": MAINTAINER}},
                },
            }
        },
        "pr-signal-pull_request_review-42",
    ),
    (
        "decisive maintainer pull_request_review on pr 999",
        {
            "github": {
                "run_id": "1003",
                "event_name": "pull_request_review",
                "event": {
                    "action": "submitted",
                    "pull_request": {"number": 999},
                    "review": {"state": "changes_requested", "user": {"login": "RichardZip"}},
                },
            }
        },
        "pr-signal-pull_request_review-999",
    ),
    (
        "maintainer dismissed review with commented state on pr 42",
        {
            "github": {
                "run_id": "1004",
                "event_name": "pull_request_review",
                "event": {
                    "action": "dismissed",
                    "pull_request": {"number": 42},
                    "review": {"state": "commented", "user": {"login": MAINTAINER}},
                },
            }
        },
        "pr-signal-pull_request_review-42",
    ),
    (
        "maintainer commented review is isolated to run-unique skipped group",
        {
            "github": {
                "run_id": "1005",
                "event_name": "pull_request_review",
                "event": {
                    "action": "submitted",
                    "pull_request": {"number": 42},
                    "review": {"state": "commented", "user": {"login": MAINTAINER}},
                },
            }
        },
        "pr-signal-skipped-1005",
    ),
    (
        "external contributor review is isolated to run-unique skipped group",
        {
            "github": {
                "run_id": "1006",
                "event_name": "pull_request_review",
                "event": {
                    "action": "submitted",
                    "pull_request": {"number": 42},
                    "review": {"state": "approved", "user": {"login": "external-contributor"}},
                },
            }
        },
        "pr-signal-skipped-1006",
    ),
    (
        "external contributor dismissed review is isolated to run-unique skipped group",
        {
            "github": {
                "run_id": "1007",
                "event_name": "pull_request_review",
                "event": {
                    "action": "dismissed",
                    "pull_request": {"number": 42},
                    "review": {"state": "dismissed", "user": {"login": "external-contributor"}},
                },
            }
        },
        "pr-signal-skipped-1007",
    ),
    (
        "unrelated event with maintainer review payload is isolated to skipped group",
        {
            "github": {
                "run_id": "1008",
                "event_name": "push",
                "event": {
                    "action": "submitted",
                    "pull_request": {"number": 42},
                    "review": {"state": "approved", "user": {"login": MAINTAINER}},
                },
            }
        },
        "pr-signal-skipped-1008",
    ),
)

PR_REVIEW_SIGNAL_IF_CASES: tuple[tuple[str, dict[str, Any], bool], ...] = (
    (
        "pull_request opened by external contributor",
        {"github": {"event_name": "pull_request", "event": {"action": "opened"}}},
        True,
    ),
    (
        "pull_request synchronize",
        {"github": {"event_name": "pull_request", "event": {"action": "synchronize"}}},
        True,
    ),
    (
        "pull_request reopened",
        {"github": {"event_name": "pull_request", "event": {"action": "reopened"}}},
        True,
    ),
    (
        "maintainer submitted approved",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "approved", "user": {"login": MAINTAINER}}},
            }
        },
        True,
    ),
    (
        "maintainer submitted uppercase APPROVED mixed-case login",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "APPROVED", "user": {"login": "RichardZip"}}},
            }
        },
        True,
    ),
    (
        "maintainer submitted changes_requested",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "changes_requested", "user": {"login": MAINTAINER}}},
            }
        },
        True,
    ),
    (
        "maintainer dismissed with dismissed state",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "dismissed", "review": {"state": "dismissed", "user": {"login": MAINTAINER}}},
            }
        },
        True,
    ),
    (
        "maintainer dismissed even if review state is commented",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "dismissed", "review": {"state": "commented", "user": {"login": MAINTAINER}}},
            }
        },
        True,
    ),
    (
        "maintainer submitted commented is skipped",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "commented", "user": {"login": MAINTAINER}}},
            }
        },
        False,
    ),
    (
        "maintainer submitted uppercase COMMENTED is skipped",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "COMMENTED", "user": {"login": MAINTAINER}}},
            }
        },
        False,
    ),
    (
        "external submitted approved is skipped",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "approved", "user": {"login": "external-contributor"}}},
            }
        },
        False,
    ),
    (
        "external dismissed is skipped",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "dismissed", "review": {"state": "dismissed", "user": {"login": "external-contributor"}}},
            }
        },
        False,
    ),
    (
        "bot submitted changes_requested is skipped",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "changes_requested", "user": {"login": "dependabot[bot]"}}},
            }
        },
        False,
    ),
    (
        "missing reviewer login is skipped",
        {
            "github": {
                "event_name": "pull_request_review",
                "event": {"action": "submitted", "review": {"state": "approved", "user": {}}},
            }
        },
        False,
    ),
    (
        "unrelated event with maintainer review payload is skipped",
        {
            "github": {
                "event_name": "push",
                "event": {"action": "submitted", "review": {"state": "approved", "user": {"login": MAINTAINER}}},
            }
        },
        False,
    ),
)

AUTO_ASSIGN_CONCURRENCY_CASES: tuple[tuple[str, dict[str, Any], str], ...] = (
    (
        "issues opened uses issue number",
        {
            "github": {
                "run_id": "901",
                "event_name": "issues",
                "event": {"issue": {"number": 77}},
            }
        },
        "auto-assign-issue-77",
    ),
    (
        "issues opened ignores unrelated workflow_run payload",
        {
            "github": {
                "run_id": "902",
                "event_name": "issues",
                "event": {
                    "issue": {"number": 77},
                    "workflow_run": {"event": "pull_request", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        "auto-assign-issue-77",
    ),
    (
        "issues opened falls back to run_id when issue number absent",
        {
            "github": {
                "run_id": "903",
                "event_name": "issues",
                "event": {},
            }
        },
        "auto-assign-issue-903",
    ),
    (
        "workflow_run pull_request success uses head_sha",
        {
            "github": {
                "run_id": "904",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        f"auto-assign-pr-{SHA_2}",
    ),
    (
        "workflow_run pull_request failure uses head_sha",
        {
            "github": {
                "run_id": "905",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request", "conclusion": "failure", "head_sha": SHA_2},
                },
            }
        },
        f"auto-assign-pr-{SHA_2}",
    ),
    (
        "workflow_run pull_request falls back to run_id when head_sha absent",
        {
            "github": {
                "run_id": "906",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request", "conclusion": "success", "head_sha": ""},
                },
            }
        },
        "auto-assign-pr-906",
    ),
    (
        "workflow_run pull_request skipped is isolated to run-unique skipped group",
        {
            "github": {
                "run_id": "907",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request", "conclusion": "skipped", "head_sha": SHA_2},
                },
            }
        },
        "auto-assign-skipped-907",
    ),
    (
        "workflow_run pull_request_review is isolated from pull_request auto-assign",
        {
            "github": {
                "run_id": "908",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request_review", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        "auto-assign-skipped-908",
    ),
    (
        "workflow_run push is isolated to skipped group",
        {
            "github": {
                "run_id": "909",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "push", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        "auto-assign-skipped-909",
    ),
    (
        "workflow_dispatch is isolated to skipped group",
        {
            "github": {
                "run_id": "910",
                "event_name": "workflow_dispatch",
                "event": {"inputs": {"pull_number": "88"}},
            }
        },
        "auto-assign-skipped-910",
    ),
    (
        "non-workflow_run event carrying workflow_run payload is isolated to skipped group",
        {
            "github": {
                "run_id": "911",
                "event_name": "pull_request",
                "event": {
                    "workflow_run": {"event": "pull_request", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        "auto-assign-skipped-911",
    ),
)

EVAL_APPROVAL_CONCURRENCY_CASES: tuple[tuple[str, dict[str, Any], str], ...] = (
    (
        "workflow_dispatch targeted uses pull_number input",
        {
            "github": {
                "run_id": "801",
                "event_name": "workflow_dispatch",
                "event": {"inputs": {"pull_number": "88"}},
            }
        },
        "external-pr-approval-dispatch-88",
    ),
    (
        "workflow_dispatch ignores unrelated workflow_run payload",
        {
            "github": {
                "run_id": "802",
                "event_name": "workflow_dispatch",
                "event": {
                    "inputs": {"pull_number": "88"},
                    "workflow_run": {"event": "pull_request_review", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        "external-pr-approval-dispatch-88",
    ),
    (
        "workflow_dispatch blank pull_number falls back to run_id",
        {
            "github": {
                "run_id": "803",
                "event_name": "workflow_dispatch",
                "event": {"inputs": {"pull_number": ""}},
            }
        },
        "external-pr-approval-dispatch-803",
    ),
    (
        "workflow_run pull_request success uses head_sha",
        {
            "github": {
                "run_id": "804",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        f"external-pr-approval-sha-{SHA_2}",
    ),
    (
        "workflow_run pull_request_review success shares head_sha group with pull_request",
        {
            "github": {
                "run_id": "805",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request_review", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        f"external-pr-approval-sha-{SHA_2}",
    ),
    (
        "workflow_run pull_request_review failure uses head_sha",
        {
            "github": {
                "run_id": "806",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request_review", "conclusion": "failure", "head_sha": SHA_2},
                },
            }
        },
        f"external-pr-approval-sha-{SHA_2}",
    ),
    (
        "workflow_run pull_request_review falls back to run_id when head_sha absent",
        {
            "github": {
                "run_id": "807",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request_review", "conclusion": "success", "head_sha": ""},
                },
            }
        },
        "external-pr-approval-sha-807",
    ),
    (
        "workflow_run pull_request skipped is isolated to run-unique skipped group",
        {
            "github": {
                "run_id": "808",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request", "conclusion": "skipped", "head_sha": SHA_2},
                },
            }
        },
        "external-pr-approval-skipped-808",
    ),
    (
        "workflow_run pull_request_review skipped is isolated to run-unique skipped group",
        {
            "github": {
                "run_id": "809",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "pull_request_review", "conclusion": "skipped", "head_sha": SHA_2},
                },
            }
        },
        "external-pr-approval-skipped-809",
    ),
    (
        "workflow_run push success is isolated to skipped group",
        {
            "github": {
                "run_id": "810",
                "event_name": "workflow_run",
                "event": {
                    "workflow_run": {"event": "push", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        "external-pr-approval-skipped-810",
    ),
    (
        "issues opened is isolated to skipped group",
        {
            "github": {
                "run_id": "811",
                "event_name": "issues",
                "event": {"issue": {"number": 77}},
            }
        },
        "external-pr-approval-skipped-811",
    ),
    (
        "non-workflow_run event carrying workflow_run payload is isolated to skipped group",
        {
            "github": {
                "run_id": "812",
                "event_name": "issues",
                "event": {
                    "workflow_run": {"event": "pull_request_review", "conclusion": "success", "head_sha": SHA_2},
                },
            }
        },
        "external-pr-approval-skipped-812",
    ),
)

AUTO_ASSIGN_IF_CASES: tuple[tuple[str, dict[str, Any], bool], ...] = (
    ("issues opened", {"github": {"event_name": "issues", "event": {"action": "opened"}}}, True),
    (
        "workflow_run pull_request success",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request", "conclusion": "success"}}}},
        True,
    ),
    (
        "workflow_run pull_request failure",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request", "conclusion": "failure"}}}},
        True,
    ),
    (
        "workflow_run pull_request skipped is rejected",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request", "conclusion": "skipped"}}}},
        False,
    ),
    (
        "workflow_run pull_request_review is rejected",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request_review", "conclusion": "success"}}}},
        False,
    ),
    (
        "workflow_run push is rejected",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "push", "conclusion": "success"}}}},
        False,
    ),
    ("workflow_dispatch skipped", {"github": {"event_name": "workflow_dispatch", "event": {}}}, False),
    ("pull_request direct skipped", {"github": {"event_name": "pull_request", "event": {"action": "opened"}}}, False),
    (
        "non-workflow_run event with pull_request workflow_run payload is rejected",
        {"github": {"event_name": "pull_request", "event": {"workflow_run": {"event": "pull_request", "conclusion": "success"}}}},
        False,
    ),
)

EVAL_APPROVAL_IF_CASES: tuple[tuple[str, dict[str, Any], bool], ...] = (
    ("workflow_dispatch", {"github": {"event_name": "workflow_dispatch", "event": {}}}, True),
    (
        "workflow_run pull_request success",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request", "conclusion": "success"}}}},
        True,
    ),
    (
        "workflow_run pull_request failure",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request", "conclusion": "failure"}}}},
        True,
    ),
    (
        "workflow_run pull_request skipped is rejected",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request", "conclusion": "skipped"}}}},
        False,
    ),
    (
        "workflow_run pull_request_review success",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request_review", "conclusion": "success"}}}},
        True,
    ),
    (
        "workflow_run pull_request_review failure",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request_review", "conclusion": "failure"}}}},
        True,
    ),
    (
        "workflow_run pull_request_review skipped is rejected",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "pull_request_review", "conclusion": "skipped"}}}},
        False,
    ),
    (
        "workflow_run push success is rejected",
        {"github": {"event_name": "workflow_run", "event": {"workflow_run": {"event": "push", "conclusion": "success"}}}},
        False,
    ),
    ("issues opened is rejected", {"github": {"event_name": "issues", "event": {"action": "opened"}}}, False),
    ("pull_request opened is rejected", {"github": {"event_name": "pull_request", "event": {"action": "opened"}}}, False),
    (
        "non-workflow_run event with workflow_run payload is rejected",
        {"github": {"event_name": "issues", "event": {"workflow_run": {"event": "pull_request_review", "conclusion": "success"}}}},
        False,
    ),
)


class TriageConfigAndWorkflowSecurityTests(unittest.TestCase):
    def _assert_if_guard_matches_table(
        self,
        expr: Any,
        cases: tuple[tuple[str, dict[str, Any], bool], ...],
        label: str,
    ) -> None:
        self.assertIsInstance(expr, str, f"{label} must define a string if: expression")
        for case_name, env, expected in cases:
            with self.subTest(guard=label, case=case_name):
                self.assertIs(_eval_gha_if(expr, env), expected)

    def _assert_template_matches_table(
        self,
        template: Any,
        cases: tuple[tuple[str, dict[str, Any], str], ...],
        label: str,
    ) -> None:
        self.assertIsInstance(template, str, f"{label} must define a string template")
        for case_name, env, expected in cases:
            with self.subTest(template=label, case=case_name):
                self.assertEqual(_eval_gha_template(template, env), expected)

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
        doc = load_yaml_file(PR_REVIEW_SIGNAL_WORKFLOW_PATH)

        self.assertEqual(doc.get("name"), "PR Signal")
        self.assertEqual(doc.get("permissions"), {})
        _assert_no_gha_expressions(doc.get("env"), "pr-review-signal.env")

        triggers = doc.get("on", {})
        self.assertEqual(set(triggers.keys()), {"pull_request", "pull_request_review"})
        self.assertEqual(triggers["pull_request"]["types"], ["opened", "synchronize", "reopened"])
        self.assertEqual(triggers["pull_request_review"]["types"], ["submitted", "dismissed"])
        self.assertNotIn("pull_request_target", triggers)

        concurrency = doc.get("concurrency", {})
        self.assertIs(concurrency.get("cancel-in-progress"), False)
        self._assert_template_matches_table(
            concurrency.get("group"),
            PR_REVIEW_SIGNAL_CONCURRENCY_CASES,
            "pr-review-signal.concurrency.group",
        )

        jobs = doc.get("jobs", {})
        self.assertEqual(set(jobs.keys()), {"signal-pr-event"})
        job = jobs["signal-pr-event"]
        self.assertNotIn("uses", job)
        self.assertNotIn("permissions", job)
        _assert_no_gha_expressions(job.get("env"), "signal-pr-event.env")
        self._assert_if_guard_matches_table(
            job.get("if"),
            PR_REVIEW_SIGNAL_IF_CASES,
            "signal-pr-event.if",
        )
        for case_name, base_env, expected_run in PR_REVIEW_SIGNAL_IF_CASES:
            with self.subTest(invariant="signal-if-concurrency-alignment", case=case_name):
                env_a = json.loads(json.dumps(base_env))
                env_a["github"]["run_id"] = "5001"
                env_a["github"].setdefault("event", {})["pull_request"] = {"number": 42}
                env_b = json.loads(json.dumps(env_a))
                env_b["github"]["run_id"] = "5002"
                group_a = _eval_gha_template(concurrency.get("group"), env_a)
                group_b = _eval_gha_template(concurrency.get("group"), env_b)
                if expected_run:
                    self.assertEqual(group_a, group_b)
                    self.assertFalse(group_a.startswith("pr-signal-skipped-"))
                else:
                    self.assertEqual(group_a, "pr-signal-skipped-5001")
                    self.assertEqual(group_b, "pr-signal-skipped-5002")

        steps = job.get("steps")
        self.assertIsInstance(steps, list)
        self.assertGreater(len(steps), 0)
        for idx, step in enumerate(steps):
            self.assertIsInstance(step, dict)
            self.assertNotIn("uses", step)
            run_body = step.get("run")
            self.assertIsInstance(run_body, str)
            self.assertTrue(run_body.strip())
            _assert_no_gha_expressions(run_body, f"signal-pr-event.steps[{idx}].run")
            _assert_no_gha_expressions(step.get("with"), f"signal-pr-event.steps[{idx}].with")
            _assert_no_gha_expressions(step.get("env"), f"signal-pr-event.steps[{idx}].env")

    def test_triage_workflow_structure_permissions_and_pinning(self) -> None:
        doc = load_yaml_file(TRIAGE_WORKFLOW_PATH)

        # Least-privilege top-level permissions.
        self.assertEqual(doc.get("permissions"), {})
        _assert_no_gha_expressions(doc.get("env"), "triage-and-review-gate.env")

        # Triggers: all run on trusted default branch without pull_request_target
        # (blocked by default on public repositories).
        triggers = doc.get("on", {})
        self.assertEqual(
            set(triggers.keys()),
            {"issues", "workflow_run", "workflow_dispatch"},
        )
        self.assertEqual(triggers["issues"]["types"], ["opened"])
        self.assertEqual(triggers["workflow_run"]["workflows"], ["PR Signal"])
        self.assertEqual(triggers["workflow_run"]["types"], ["completed"])
        self.assertNotIn("pull_request_target", triggers)
        self.assertNotIn("pull_request_review", triggers)
        self.assertNotIn("pull_request", triggers)

        # Workflow-level concurrency must not exist so unrelated or skipped jobs
        # cannot cancel pending runs of another job; each job owns its concurrency group.
        self.assertNotIn("concurrency", doc)

        # Per-job permissions, concurrency, event guards, and action SHA pinning.
        jobs = doc.get("jobs", {})
        self.assertEqual(set(jobs.keys()), {"auto-assign", "evaluate-external-pr-approval"})

        auto_assign = jobs["auto-assign"]
        self.assertEqual(
            auto_assign.get("permissions"),
            {"issues": "write", "pull-requests": "write"},
        )
        auto_assign_concurrency = auto_assign.get("concurrency", {})
        self.assertIs(auto_assign_concurrency.get("cancel-in-progress"), False)
        self._assert_template_matches_table(
            auto_assign_concurrency.get("group"),
            AUTO_ASSIGN_CONCURRENCY_CASES,
            "auto-assign.concurrency.group",
        )
        self._assert_if_guard_matches_table(
            auto_assign.get("if"),
            AUTO_ASSIGN_IF_CASES,
            "auto-assign.if",
        )
        for case_name, base_env, expected_run in AUTO_ASSIGN_IF_CASES:
            with self.subTest(invariant="auto-assign-if-concurrency-alignment", case=case_name):
                env_a = json.loads(json.dumps(base_env))
                env_a["github"]["run_id"] = "6001"
                event_obj = env_a["github"].setdefault("event", {})
                if env_a["github"].get("event_name") == "issues":
                    event_obj.setdefault("issue", {"number": 77})
                if isinstance(event_obj.get("workflow_run"), dict):
                    event_obj["workflow_run"].setdefault("head_sha", SHA_1)
                env_b = json.loads(json.dumps(env_a))
                env_b["github"]["run_id"] = "6002"
                group_a = _eval_gha_template(auto_assign_concurrency.get("group"), env_a)
                group_b = _eval_gha_template(auto_assign_concurrency.get("group"), env_b)
                if expected_run:
                    self.assertEqual(group_a, group_b)
                    self.assertFalse(group_a.startswith("auto-assign-skipped-"))
                else:
                    self.assertEqual(group_a, "auto-assign-skipped-6001")
                    self.assertEqual(group_b, "auto-assign-skipped-6002")

        eval_job = jobs["evaluate-external-pr-approval"]
        self.assertEqual(
            eval_job.get("permissions"),
            {"pull-requests": "read", "checks": "write"},
        )
        # Job name must remain distinct from published check run name.
        self.assertEqual(eval_job.get("name"), "evaluate-external-pr-approval")
        self.assertNotEqual(eval_job.get("name"), "external-pr-approval")
        eval_concurrency = eval_job.get("concurrency", {})
        self.assertIs(eval_concurrency.get("cancel-in-progress"), False)
        self._assert_template_matches_table(
            eval_concurrency.get("group"),
            EVAL_APPROVAL_CONCURRENCY_CASES,
            "evaluate-external-pr-approval.concurrency.group",
        )
        self._assert_if_guard_matches_table(
            eval_job.get("if"),
            EVAL_APPROVAL_IF_CASES,
            "evaluate-external-pr-approval.if",
        )
        for case_name, base_env, expected_run in EVAL_APPROVAL_IF_CASES:
            with self.subTest(invariant="eval-if-concurrency-alignment", case=case_name):
                env_a = json.loads(json.dumps(base_env))
                env_a["github"]["run_id"] = "7001"
                event_obj = env_a["github"].setdefault("event", {})
                if env_a["github"].get("event_name") == "workflow_dispatch":
                    event_obj.setdefault("inputs", {"pull_number": "88"})
                if isinstance(event_obj.get("workflow_run"), dict):
                    event_obj["workflow_run"].setdefault("head_sha", SHA_1)
                env_b = json.loads(json.dumps(env_a))
                env_b["github"]["run_id"] = "7002"
                group_a = _eval_gha_template(eval_concurrency.get("group"), env_a)
                group_b = _eval_gha_template(eval_concurrency.get("group"), env_b)
                if expected_run:
                    self.assertEqual(group_a, group_b)
                    self.assertFalse(group_a.startswith("external-pr-approval-skipped-"))
                else:
                    self.assertEqual(group_a, "external-pr-approval-skipped-7001")
                    self.assertEqual(group_b, "external-pr-approval-skipped-7002")

        for job_id, job in jobs.items():
            self.assertNotIn("uses", job)
            _assert_no_gha_expressions(job.get("env"), f"{job_id}.env")
            steps = job.get("steps")
            self.assertIsInstance(steps, list)
            self.assertGreater(len(steps), 0)
            for idx, step in enumerate(steps):
                self.assertIsInstance(step, dict)
                self.assertNotIn("run", step)
                uses = step.get("uses")
                self.assertIsInstance(uses, str, f"Step in {job_id} must use pinned action")
                self.assertRegex(uses, PINNED_ACTION_RE)
                self.assertEqual(uses, EXPECTED_GITHUB_SCRIPT_USES)
                step_with = step.get("with")
                self.assertIsInstance(step_with, dict)
                script_body = step_with.get("script")
                self.assertIsInstance(script_body, str)
                self.assertTrue(script_body.strip())
                _assert_no_gha_expressions(step.get("run"), f"{job_id}.steps[{idx}].run")
                _assert_no_gha_expressions(step_with, f"{job_id}.steps[{idx}].with")
                _assert_no_gha_expressions(step.get("env"), f"{job_id}.steps[{idx}].env")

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
                pyyaml_doc = _normalize_pyyaml_doc(yaml.safe_load(raw))
                self.assertEqual(stdlib_doc, pyyaml_doc)
                _assert_yaml_parity(stdlib_doc, pyyaml_doc, path.name)

    def test_concurrency_isolates_skipped_runs_and_cross_job_events(self) -> None:
        signal_doc = load_yaml_file(PR_REVIEW_SIGNAL_WORKFLOW_PATH)
        triage_doc = load_yaml_file(TRIAGE_WORKFLOW_PATH)
        signal_group = signal_doc["concurrency"]["group"]
        auto_assign_group = triage_doc["jobs"]["auto-assign"]["concurrency"]["group"]
        eval_group = triage_doc["jobs"]["evaluate-external-pr-approval"]["concurrency"]["group"]

        # Same PR #42: pull_request vs decisive maintainer review vs unprivileged/commented review.
        pr_signal_pr_group = _eval_gha_template(
            signal_group,
            {
                "github": {
                    "run_id": "11",
                    "event_name": "pull_request",
                    "event": {"action": "synchronize", "pull_request": {"number": 42}},
                }
            },
        )
        pr_signal_revocation_group = _eval_gha_template(
            signal_group,
            {
                "github": {
                    "run_id": "12",
                    "event_name": "pull_request_review",
                    "event": {
                        "action": "submitted",
                        "pull_request": {"number": 42},
                        "review": {"state": "changes_requested", "user": {"login": MAINTAINER}},
                    },
                }
            },
        )
        pr_signal_unprivileged_group = _eval_gha_template(
            signal_group,
            {
                "github": {
                    "run_id": "13",
                    "event_name": "pull_request_review",
                    "event": {
                        "action": "submitted",
                        "pull_request": {"number": 42},
                        "review": {"state": "approved", "user": {"login": "unprivileged-user"}},
                    },
                }
            },
        )
        pr_signal_commented_group = _eval_gha_template(
            signal_group,
            {
                "github": {
                    "run_id": "14",
                    "event_name": "pull_request_review",
                    "event": {
                        "action": "submitted",
                        "pull_request": {"number": 42},
                        "review": {"state": "commented", "user": {"login": MAINTAINER}},
                    },
                }
            },
        )
        self.assertEqual(
            len(
                {
                    pr_signal_pr_group,
                    pr_signal_revocation_group,
                    pr_signal_unprivileged_group,
                    pr_signal_commented_group,
                }
            ),
            4,
        )

        # Downstream triage-and-review-gate on SHA_1:
        # 1) Skipped PR Signal workflow_run cannot share evaluate-external-pr-approval group with revocation.
        revocation_eval_group = _eval_gha_template(
            eval_group,
            {
                "github": {
                    "run_id": "21",
                    "event_name": "workflow_run",
                    "event": {
                        "workflow_run": {
                            "event": "pull_request_review",
                            "conclusion": "success",
                            "head_sha": SHA_1,
                        }
                    },
                }
            },
        )
        skipped_eval_group = _eval_gha_template(
            eval_group,
            {
                "github": {
                    "run_id": "22",
                    "event_name": "workflow_run",
                    "event": {
                        "workflow_run": {
                            "event": "pull_request_review",
                            "conclusion": "skipped",
                            "head_sha": SHA_1,
                        }
                    },
                }
            },
        )
        self.assertNotEqual(revocation_eval_group, skipped_eval_group)

        # 2) pull_request_review workflow_run cannot share auto-assign group with pending pull_request auto-assign.
        pr_auto_assign_group = _eval_gha_template(
            auto_assign_group,
            {
                "github": {
                    "run_id": "31",
                    "event_name": "workflow_run",
                    "event": {
                        "workflow_run": {
                            "event": "pull_request",
                            "conclusion": "success",
                            "head_sha": SHA_1,
                        }
                    },
                }
            },
        )
        review_auto_assign_group = _eval_gha_template(
            auto_assign_group,
            {
                "github": {
                    "run_id": "32",
                    "event_name": "workflow_run",
                    "event": {
                        "workflow_run": {
                            "event": "pull_request_review",
                            "conclusion": "success",
                            "head_sha": SHA_1,
                        }
                    },
                }
            },
        )
        self.assertNotEqual(pr_auto_assign_group, review_auto_assign_group)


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
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [{"number": 202}],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={
                "pullsByNumber": {
                    "202": {
                        "number": 202,
                        "state": "open",
                        "user": {"login": "RichardZip"},
                        "assignees": [],
                        "requested_reviewers": [],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(
            res["calls"]["addAssignees"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "issue_number": 202, "assignees": [MAINTAINER]}],
        )
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_external_fork_pr_resolves_redacted_pull_requests_assigns_and_requests_review(self) -> None:
        fork_pr = {
            "number": 203,
            "state": "open",
            "user": {"login": "external-contributor"},
            "assignees": [],
            "requested_reviewers": [],
            "head": {"sha": SHA_1, "ref": "patch-1", "repo": {"full_name": "external-contributor/RxDBDotNet"}},
        }
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": SHA_1,
                        "head_branch": "patch-1",
                        "head_repository": {"full_name": "external-contributor/RxDBDotNet"},
                    }
                },
            },
            api_fixtures={
                "openPullsPages": [[fork_pr]],
                "pullsByNumber": {"203": fork_pr},
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(
            res["calls"]["addAssignees"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "issue_number": 203, "assignees": [MAINTAINER]}],
        )
        self.assertEqual(
            res["calls"]["requestReviewers"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "pull_number": 203, "reviewers": [MAINTAINER]}],
        )

    def test_external_pr_already_assigned_and_requested_skips_duplicate_writes(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [{"number": 204}],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={
                "pullsByNumber": {
                    "204": {
                        "number": 204,
                        "state": "open",
                        "user": {"login": "dependabot[bot]"},
                        "assignees": [{"login": "RichardZip"}],
                        "requested_reviewers": [{"login": "RichardZip"}],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["addAssignees"], [])
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_closed_pr_skips_review_request_cleanly(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [{"number": 205}],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={
                "pullsByNumber": {
                    "205": {
                        "number": 205,
                        "state": "closed",
                        "user": {"login": "external-contributor"},
                        "assignees": [],
                        "requested_reviewers": [],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["addAssignees"], [])
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_external_pr_already_assigned_still_requests_review(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [{"number": 206}],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={
                "pullsByNumber": {
                    "206": {
                        "number": 206,
                        "state": "open",
                        "user": {"login": "external-contributor"},
                        "assignees": [{"login": "RichardZip"}],
                        "requested_reviewers": [],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["addAssignees"], [])
        self.assertEqual(
            res["calls"]["requestReviewers"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "pull_number": 206, "reviewers": [MAINTAINER]}],
        )

    def test_external_pr_already_requested_still_assigns_maintainer(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [{"number": 207}, {"number": 207}],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={
                "pullsByNumber": {
                    "207": {
                        "number": 207,
                        "state": "open",
                        "user": {"login": "external-contributor"},
                        "assignees": [],
                        "requested_reviewers": [{"login": "RichardZip"}],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual([call["pull_number"] for call in res["calls"]["pullsGet"]], [207])
        self.assertEqual(
            res["calls"]["addAssignees"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "issue_number": 207, "assignees": [MAINTAINER]}],
        )
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_maintainer_pr_already_assigned_skips_duplicate_writes(self) -> None:
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [{"number": 208}],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={
                "pullsByNumber": {
                    "208": {
                        "number": 208,
                        "state": "open",
                        "user": {"login": "RichardZip"},
                        "assignees": [{"login": MAINTAINER}],
                        "requested_reviewers": [],
                    }
                }
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["addAssignees"], [])
        self.assertEqual(res["calls"]["requestReviewers"], [])

    def test_workflow_run_disambiguates_multiple_prs_sharing_same_head_sha(self) -> None:
        pr_same_repo_diff_branch = {
            "number": 210,
            "state": "open",
            "user": {"login": "fork-b"},
            "assignees": [],
            "requested_reviewers": [],
            "head": {"sha": SHA_1, "ref": "patch-1", "repo": {"full_name": "Fork-B/RxDBDotNet"}},
        }
        pr_target = {
            "number": 211,
            "state": "open",
            "user": {"login": "fork-b"},
            "assignees": [],
            "requested_reviewers": [],
            "head": {"sha": SHA_1, "ref": "patch-2", "repo": {"full_name": "Fork-B/RxDBDotNet"}},
        }
        pr_diff_repo_same_branch = {
            "number": 212,
            "state": "open",
            "user": {"login": "fork-a"},
            "assignees": [],
            "requested_reviewers": [],
            "head": {"sha": SHA_1, "ref": "patch-2", "repo": {"full_name": "Fork-A/RxDBDotNet"}},
        }
        res = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": SHA_1,
                        "head_branch": "patch-2",
                        "head_repository": {"full_name": "fork-b/rxdbdotnet"},
                    }
                },
            },
            api_fixtures={
                "openPullsPages": [[pr_same_repo_diff_branch, pr_diff_repo_same_branch], [pr_target]],
                "pullsByNumber": {
                    "210": pr_same_repo_diff_branch,
                    "211": pr_target,
                    "212": pr_diff_repo_same_branch,
                },
            },
        )
        self.assertTrue(res["ok"], res)
        self.assertEqual([call["pull_number"] for call in res["calls"]["pullsGet"]], [211])
        self.assertEqual(
            res["calls"]["addAssignees"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "issue_number": 211, "assignees": [MAINTAINER]}],
        )
        self.assertEqual(
            res["calls"]["requestReviewers"],
            [{"owner": "Ziptility", "repo": "RxDBDotNet", "pull_number": 211, "reviewers": [MAINTAINER]}],
        )

        # When narrowing metadata matches none of the shared-SHA PRs, fall back to all shaMatches.
        res_fallback = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": SHA_1,
                        "head_branch": "renamed-branch",
                        "head_repository": {"full_name": "deleted-fork/RxDBDotNet"},
                    }
                },
            },
            api_fixtures={
                "openPullsPages": [[pr_same_repo_diff_branch, pr_target, pr_diff_repo_same_branch]],
                "pullsByNumber": {
                    "210": pr_same_repo_diff_branch,
                    "211": pr_target,
                    "212": pr_diff_repo_same_branch,
                },
            },
        )
        self.assertTrue(res_fallback["ok"], res_fallback)
        self.assertEqual([call["pull_number"] for call in res_fallback["calls"]["pullsGet"]], [210, 211, 212])

    def test_workflow_run_missing_head_sha_and_no_matching_open_pr_exit_cleanly(self) -> None:
        res_missing = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": "",
                    }
                },
            },
            api_fixtures={"openPullsPages": [[{"number": 212, "head": {"sha": SHA_1}}]]},
        )
        self.assertTrue(res_missing["ok"], res_missing)
        self.assertEqual(res_missing["calls"]["pullsList"], [])
        self.assertEqual(res_missing["calls"]["pullsGet"], [])
        self.assertEqual(res_missing["calls"]["addAssignees"], [])
        self.assertEqual(res_missing["calls"]["requestReviewers"], [])

        res_no_match = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": SHA_1,
                    }
                },
            },
            api_fixtures={"openPullsPages": [[{"number": 213, "head": {"sha": SHA_2}}]]},
        )
        self.assertTrue(res_no_match["ok"], res_no_match)
        self.assertEqual(len(res_no_match["calls"]["pullsList"]), 2)
        self.assertEqual(res_no_match["calls"]["pullsGet"], [])
        self.assertEqual(res_no_match["calls"]["addAssignees"], [])
        self.assertEqual(res_no_match["calls"]["requestReviewers"], [])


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

    def _eval_pr_signal(
        self,
        pr: dict[str, Any],
        review_pages: list[list[dict[str, Any]]] | None = None,
        *,
        trigger_event: str = "pull_request",
    ) -> dict[str, Any]:
        pr_num = pr["number"]
        head_sha = (pr.get("head") or {}).get("sha") or SHA_1
        return _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": trigger_event,
                        "conclusion": "success",
                        "pull_requests": [{"number": pr_num}],
                        "head_sha": head_sha,
                    }
                },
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
        res = self._eval_pr_signal(pr)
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
        res = self._eval_pr_signal(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_deleted_fork_pr_by_maintainer_is_not_exempt_fail_closed(self) -> None:
        pr = self._make_pr(author=MAINTAINER, head_repo=None, base_repo="Ziptility/RxDBDotNet")
        res = self._eval_pr_signal(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_missing_base_and_head_repo_never_false_matches_fail_closed(self) -> None:
        pr = self._make_pr(author=MAINTAINER, head_repo=None, base_repo=None)
        res = self._eval_pr_signal(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"][0]["conclusion"], "failure")

    def test_missing_head_sha_fails_closed(self) -> None:
        pr = self._make_pr(author=MAINTAINER, head_repo="Ziptility/RxDBDotNet", head_sha="")
        res = self._eval_pr_signal(pr)
        self.assertFalse(res["ok"])
        self.assertIn("head.sha", res["error"])
        self.assertEqual(res["calls"]["checksCreate"], [])

    def test_closed_pr_exits_cleanly_without_check_run(self) -> None:
        pr = self._make_pr(state="closed")
        res = self._eval_pr_signal(pr)
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["calls"]["checksCreate"], [])

    def test_external_pr_with_no_reviews_fails(self) -> None:
        res = self._eval_pr_signal(self._make_pr())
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
        before = self._eval_pr_signal(pr, trigger_event="pull_request")
        self.assertTrue(before["ok"], before)
        self.assertEqual(before["calls"]["checksCreate"][0]["conclusion"], "failure")

        after = self._eval_pr_signal(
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
            trigger_event="pull_request_review",
        )
        self.assertTrue(after["ok"], after)
        self.assertEqual(after["calls"]["checksCreate"][0]["conclusion"], "success")

    def test_approval_from_non_maintainer_fails(self) -> None:
        res = self._eval_pr_signal(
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
        res = self._eval_pr_signal(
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
        res = self._eval_pr_signal(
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
        res = self._eval_pr_signal(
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
                res = self._eval_pr_signal(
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
        res_pass = self._eval_pr_signal(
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
        res_fail = self._eval_pr_signal(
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
        res = self._eval_pr_signal(self._make_pr(head_sha=SHA_1), review_pages=[page1, page2])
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
        pr_same_repo_diff_branch = self._make_pr(
            number=420,
            author="fork-b",
            head_repo="fork-b/RxDBDotNet",
            head_sha=SHA_1,
            head_ref="patch-1",
        )
        pr_target = self._make_pr(
            number=421,
            author="fork-b",
            head_repo="fork-b/RxDBDotNet",
            head_sha=SHA_1,
            head_ref="patch-2",
        )
        pr_diff_repo_same_branch = self._make_pr(
            number=422,
            author="fork-a",
            head_repo="fork-a/RxDBDotNet",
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
                        "head_repository": {"full_name": "Fork-B/RxDBDotNet"},
                    }
                },
            },
            api_fixtures={
                "openPullsPages": [[pr_same_repo_diff_branch, pr_target, pr_diff_repo_same_branch]],
                "pullsByNumber": {
                    "420": pr_same_repo_diff_branch,
                    "421": pr_target,
                    "422": pr_diff_repo_same_branch,
                },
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
        res_missing_sha = _run_workflow_script(
            self.script,
            context={
                "eventName": "workflow_run",
                "repo": {"owner": "Ziptility", "repo": "RxDBDotNet"},
                "payload": {
                    "workflow_run": {
                        "event": "pull_request_review",
                        "conclusion": "success",
                        "pull_requests": [],
                        "head_sha": "",
                    }
                },
            },
            api_fixtures={"openPullsPages": [[self._make_pr(number=430, head_sha=SHA_2)]]},
        )
        self.assertTrue(res_missing_sha["ok"], res_missing_sha)
        self.assertEqual(res_missing_sha["calls"]["pullsList"], [])
        self.assertEqual(res_missing_sha["calls"]["checksCreate"], [])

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


class StdlibYamlParserTests(unittest.TestCase):
    def test_malformed_block_scalar_dedent_raises_value_error(self) -> None:
        cases = (
            ("literal long dedent", "script: |\n    line1\n  truncated_line\n"),
            ("literal short dedent", "script: |-\n      line1\n  hi\n"),
            ("folded dedent", "expr: >-\n    part1\n  part2\n"),
            ("nested mapping dedent", "job:\n  script: |\n      line1\n    bad_dedent\n"),
        )
        for name, malformed in cases:
            with self.subTest(case=name):
                with self.assertRaises(ValueError):
                    _parse_yaml_stdlib(malformed)

    def test_leading_blank_line_exceeding_block_indent_raises_value_error(self) -> None:
        with self.assertRaises(ValueError):
            _parse_yaml_stdlib("script: |\n      \n  line1\n")

    def test_tab_indentation_raises_value_error(self) -> None:
        for sample in ("a:\n\tb: 1\n", "items:\n\t- a\n", "script: |\n\tline1\n"):
            with self.subTest(sample=sample):
                with self.assertRaises(ValueError):
                    _parse_yaml_stdlib(sample)

    def test_sequence_mapping_supports_zero_extra_indent_nested_sequence(self) -> None:
        sample = textwrap.dedent(
            """\
            outer:
              - items:
                - alpha
                - beta
                name: first
              - items:
              - items:
                name: third
            """
        )
        expected = {
            "outer": [
                {"items": ["alpha", "beta"], "name": "first"},
                {"items": None},
                {"items": None, "name": "third"},
            ]
        }
        parsed = _parse_yaml_stdlib(sample)
        self.assertEqual(parsed, expected)
        try:
            import yaml  # type: ignore[import-not-found]
        except ImportError:
            return
        _assert_yaml_parity(parsed, _normalize_pyyaml_doc(yaml.safe_load(sample)), "nested-seq")

    def test_trailing_unexpected_yaml_raises_value_error(self) -> None:
        with self.assertRaises(ValueError):
            _parse_yaml_stdlib("a: 1\n- stray\n")

    def test_yaml_parity_check_rejects_structural_and_type_mismatches(self) -> None:
        _assert_yaml_parity({"a": [True, {"b": "x"}]}, {"a": [True, {"b": "x"}]}, "match")
        for left, right in (
            ({"a": 1}, {"a": 2}),
            ({"a": True}, {"a": 1}),
            ({"a": 1}, {"a": 1, "b": 2}),
            ({"nested": [1, 2]}, {"nested": [1, 3]}),
        ):
            with self.subTest(left=left, right=right):
                with self.assertRaises(AssertionError):
                    _assert_yaml_parity(left, right, "mismatch")


class GitHubActionsExpressionEvaluatorTests(unittest.TestCase):
    def test_operator_precedence_coercion_and_short_circuit_values(self) -> None:
        self.assertIs(_eval_gha_if("false && false || true", {}), True)
        self.assertIs(_eval_gha_if("true || false && false", {}), True)
        self.assertIs(_eval_gha_if("!false && true", {}), True)
        self.assertIs(_eval_gha_if("'RichardZip' == 'richardzip'", {}), True)
        self.assertIs(_eval_gha_if("'commented' != 'COMMENTED'", {}), False)
        self.assertIs(_eval_gha_if("'it''s' == 'IT''S'", {}), True)
        self.assertIs(
            _eval_gha_if("${{ github.event_name == 'issues' }}", {"github": {"event_name": "issues"}}),
            True,
        )
        self.assertEqual(
            _eval_gha_expr("a || b || c || 'fallback' || 'ignored'", {"a": "", "b": None, "c": 0}),
            "fallback",
        )
        self.assertEqual(
            _eval_gha_template("prefix-${{ a || '}}' }}", {"a": ""}),
            "prefix-}}",
        )
        self.assertEqual(
            _eval_gha_template("${{ format('{{literal}}-{0}-{1}-}}', a, b || 7) }}", {"a": "ok", "b": ""}),
            "{literal}-ok-7-}",
        )

    def test_evaluator_fails_closed_on_malformed_or_unsupported_syntax(self) -> None:
        for bad_if in (
            "",
            "   ",
            None,
            "github.event_name = 'issues'",
            "github.event_name == \"issues\"",
            "true | false",
            "true & false",
            "always()",
            "format()",
            "format('a-{0}')",
            "format('a-{x}', '1')",
            "format('a-{0', '1')",
            "format('a-}', '1')",
            "format('a-{0}', )",
            "(true",
            "true false",
            "${{ true }} && false",
            "${{ true",
        ):
            with self.subTest(bad_if=bad_if):
                with self.assertRaises(ValueError):
                    _eval_gha_if(bad_if, {})

        with self.assertRaises(ValueError):
            _eval_gha_template("prefix-${{ github.event.pull_request", {})
        with self.assertRaises(ValueError):
            _eval_gha_template("prefix-${{ github.event }}", {"github": {"event": {"a": 1}}})
        with self.assertRaises(ValueError):
            _eval_gha_template("${{ format('a-{0}', github.event) }}", {"github": {"event": {"a": 1}}})

    def test_assert_no_gha_expressions_detects_nested_interpolations(self) -> None:
        _assert_no_gha_expressions({"a": "plain", "b": [1, "ok"]}, "clean")
        for bad_obj in (
            "${{ github.event.issue.title }}",
            ["safe", "${{ inputs.x }}"],
            {"nested": {"env_var": "prefix-${{ github.actor }}"}},
            {"${{ github.actor }}": "value"},
        ):
            with self.subTest(bad_obj=bad_obj):
                with self.assertRaises(AssertionError):
                    _assert_no_gha_expressions(bad_obj, "probe")

    def test_deliberate_break_mutations_are_rejected_by_guard_event_tables(self) -> None:
        signal_doc = load_yaml_file(PR_REVIEW_SIGNAL_WORKFLOW_PATH)
        triage_doc = load_yaml_file(TRIAGE_WORKFLOW_PATH)

        signal_if = signal_doc["jobs"]["signal-pr-event"]["if"]
        signal_if_mutations = (
            ("drop pull_request branch", re.sub(r"github\.event_name == 'pull_request'\s*\|\|\s*", "", signal_if)),
            ("drop pull_request_review event_name check", re.sub(r"github\.event_name == 'pull_request_review'\s*&&\s*", "", signal_if)),
            ("invert maintainer login check", signal_if.replace("== 'richardzip'", "!= 'richardzip'")),
            ("invert commented check", signal_if.replace("!= 'commented'", "== 'commented'")),
            ("invert dismissed check", signal_if.replace("== 'dismissed'", "!= 'dismissed'")),
            ("drop maintainer check", re.sub(r"\s*&&\s*github\.event\.review\.user\.login == 'richardzip'", "", signal_if)),
            ("drop dismissed check", signal_if.replace("github.event.action == 'dismissed' || ", "")),
        )
        for label, mutated in signal_if_mutations:
            with self.subTest(guard="signal-pr-event.if", mutation=label):
                self.assertNotEqual(mutated, signal_if)
                self.assertTrue(
                    any(_eval_gha_if(mutated, env) is not expected for _, env, expected in PR_REVIEW_SIGNAL_IF_CASES),
                    f"Mutation {label!r} was not caught by PR_REVIEW_SIGNAL_IF_CASES",
                )

        auto_assign_if = triage_doc["jobs"]["auto-assign"]["if"]
        auto_assign_mutations = (
            ("drop issues branch", re.sub(r"github\.event_name == 'issues'\s*\|\|\s*", "", auto_assign_if)),
            ("drop workflow_run event_name check", re.sub(r"github\.event_name == 'workflow_run'\s*&&\s*", "", auto_assign_if)),
            ("drop workflow_run pull_request check", re.sub(r"github\.event\.workflow_run\.event == 'pull_request'\s*&&\s*", "", auto_assign_if)),
            ("drop conclusion != skipped", re.sub(r"&&\s*github\.event\.workflow_run\.conclusion != 'skipped'", "", auto_assign_if)),
            ("invert conclusion != skipped", auto_assign_if.replace("!= 'skipped'", "== 'skipped'")),
            ("replace AND with OR", auto_assign_if.replace("&&", "||")),
        )
        for label, mutated in auto_assign_mutations:
            with self.subTest(guard="auto-assign.if", mutation=label):
                self.assertNotEqual(mutated, auto_assign_if)
                self.assertTrue(
                    any(_eval_gha_if(mutated, env) is not expected for _, env, expected in AUTO_ASSIGN_IF_CASES),
                    f"Mutation {label!r} was not caught by AUTO_ASSIGN_IF_CASES",
                )

        eval_if = triage_doc["jobs"]["evaluate-external-pr-approval"]["if"]
        eval_if_mutations = (
            ("drop workflow_dispatch", eval_if.replace("github.event_name == 'workflow_dispatch' || ", "")),
            ("drop workflow_run branch", "github.event_name == 'workflow_dispatch'"),
            ("drop workflow_run event_name check", re.sub(r"github\.event_name == 'workflow_run'\s*&&\s*", "", eval_if)),
            ("drop pull_request check", re.sub(r"github\.event\.workflow_run\.event == 'pull_request'\s*\|\|\s*", "", eval_if)),
            ("drop pull_request_review check", re.sub(r"\|\|\s*github\.event\.workflow_run\.event == 'pull_request_review'", "", eval_if)),
            ("drop conclusion != skipped", re.sub(r"&&\s*github\.event\.workflow_run\.conclusion != 'skipped'", "", eval_if)),
            ("invert conclusion != skipped", eval_if.replace("!= 'skipped'", "== 'skipped'")),
        )
        for label, mutated in eval_if_mutations:
            with self.subTest(guard="evaluate-external-pr-approval.if", mutation=label):
                self.assertNotEqual(mutated, eval_if)
                self.assertTrue(
                    any(_eval_gha_if(mutated, env) is not expected for _, env, expected in EVAL_APPROVAL_IF_CASES),
                    f"Mutation {label!r} was not caught by EVAL_APPROVAL_IF_CASES",
                )

        signal_group = signal_doc["concurrency"]["group"]
        signal_group_mutations = (
            (
                "drop pull_request branch",
                re.sub(r"github\.event_name == 'pull_request'\s*\|\|\s*", "", signal_group),
            ),
            (
                "drop pull_request_review event_name check",
                re.sub(r"github\.event_name == 'pull_request_review'\s*&&\s*", "", signal_group),
            ),
            (
                "drop dismissed check",
                signal_group.replace("github.event.action == 'dismissed' || ", ""),
            ),
            (
                "invert commented check",
                signal_group.replace("!= 'commented'", "== 'commented'"),
            ),
            (
                "drop maintainer login check",
                re.sub(r"\s*&&\s*github\.event\.review\.user\.login == 'richardzip'", "", signal_group),
            ),
            (
                "invert maintainer login check",
                signal_group.replace("== 'richardzip'", "!= 'richardzip'"),
            ),
            (
                "drop github.event_name from active group",
                signal_group.replace(
                    "format('pr-signal-{0}-{1}', github.event_name, github.event.pull_request.number)",
                    "format('pr-signal-{0}', github.event.pull_request.number)",
                ),
            ),
            (
                "drop pull_request.number from active group",
                signal_group.replace(
                    "format('pr-signal-{0}-{1}', github.event_name, github.event.pull_request.number)",
                    "format('pr-signal-{0}', github.event_name)",
                ),
            ),
            (
                "drop skipped-run isolation guard",
                re.sub(
                    r"\(\s*github\.event_name == 'pull_request'.*?== 'richardzip'\s*\)\s*\)",
                    "true",
                    signal_group,
                    flags=re.DOTALL,
                ),
            ),
            (
                "replace run-unique skipped group with static group",
                signal_group.replace("format('pr-signal-skipped-{0}', github.run_id)", "'pr-signal-skipped'"),
            ),
        )
        for label, mutated in signal_group_mutations:
            with self.subTest(guard="pr-review-signal.concurrency.group", mutation=label):
                self.assertNotEqual(mutated, signal_group)
                mismatches = [
                    _eval_gha_template(mutated, env) != expected
                    for _, env, expected in PR_REVIEW_SIGNAL_CONCURRENCY_CASES
                ]
                self.assertTrue(
                    any(mismatches),
                    f"Mutation {label!r} was not caught by PR_REVIEW_SIGNAL_CONCURRENCY_CASES",
                )

        auto_assign_group = triage_doc["jobs"]["auto-assign"]["concurrency"]["group"]
        auto_assign_group_mutations = (
            (
                "drop issues event_name check",
                re.sub(r"github\.event_name == 'issues'\s*&&\s*", "", auto_assign_group),
            ),
            (
                "drop issue.number before run_id",
                auto_assign_group.replace("github.event.issue.number || ", ""),
            ),
            (
                "drop run_id fallback on issues",
                auto_assign_group.replace("github.event.issue.number || github.run_id", "github.event.issue.number"),
            ),
            (
                "drop workflow_run event_name check",
                re.sub(r"github\.event_name == 'workflow_run'\s*&&\s*", "", auto_assign_group),
            ),
            (
                "drop workflow_run pull_request check",
                re.sub(r"github\.event\.workflow_run\.event == 'pull_request'\s*&&\s*", "", auto_assign_group),
            ),
            (
                "drop conclusion != skipped check",
                re.sub(r"github\.event\.workflow_run\.conclusion != 'skipped'\s*&&\s*", "", auto_assign_group),
            ),
            (
                "invert conclusion != skipped",
                auto_assign_group.replace("!= 'skipped'", "== 'skipped'"),
            ),
            (
                "drop head_sha before run_id",
                auto_assign_group.replace("github.event.workflow_run.head_sha || ", ""),
            ),
            (
                "drop run_id fallback on workflow_run",
                auto_assign_group.replace(
                    "github.event.workflow_run.head_sha || github.run_id",
                    "github.event.workflow_run.head_sha",
                ),
            ),
            (
                "replace run-unique skipped group with static group",
                auto_assign_group.replace("format('auto-assign-skipped-{0}', github.run_id)", "'auto-assign-skipped'"),
            ),
        )
        for label, mutated in auto_assign_group_mutations:
            with self.subTest(guard="auto-assign.concurrency.group", mutation=label):
                self.assertNotEqual(mutated, auto_assign_group)
                mismatches = [
                    _eval_gha_template(mutated, env) != expected
                    for _, env, expected in AUTO_ASSIGN_CONCURRENCY_CASES
                ]
                self.assertTrue(
                    any(mismatches),
                    f"Mutation {label!r} was not caught by AUTO_ASSIGN_CONCURRENCY_CASES",
                )

        eval_group = triage_doc["jobs"]["evaluate-external-pr-approval"]["concurrency"]["group"]
        eval_group_mutations = (
            (
                "drop workflow_dispatch event_name check",
                re.sub(r"github\.event_name == 'workflow_dispatch'\s*&&\s*", "", eval_group),
            ),
            (
                "drop inputs.pull_number before run_id",
                eval_group.replace("github.event.inputs.pull_number || ", ""),
            ),
            (
                "drop run_id fallback on workflow_dispatch",
                eval_group.replace(
                    "github.event.inputs.pull_number || github.run_id",
                    "github.event.inputs.pull_number",
                ),
            ),
            (
                "drop workflow_run event_name check",
                re.sub(r"github\.event_name == 'workflow_run'\s*&&\s*", "", eval_group),
            ),
            (
                "drop pull_request branch",
                re.sub(r"github\.event\.workflow_run\.event == 'pull_request'\s*\|\|\s*", "", eval_group),
            ),
            (
                "drop pull_request_review branch",
                re.sub(r"\s*\|\|\s*github\.event\.workflow_run\.event == 'pull_request_review'", "", eval_group),
            ),
            (
                "drop conclusion != skipped check",
                re.sub(r"github\.event\.workflow_run\.conclusion != 'skipped'\s*&&\s*", "", eval_group),
            ),
            (
                "invert conclusion != skipped",
                eval_group.replace("!= 'skipped'", "== 'skipped'"),
            ),
            (
                "drop head_sha before run_id",
                eval_group.replace("github.event.workflow_run.head_sha || ", ""),
            ),
            (
                "drop run_id fallback on workflow_run",
                eval_group.replace(
                    "github.event.workflow_run.head_sha || github.run_id",
                    "github.event.workflow_run.head_sha",
                ),
            ),
            (
                "replace run-unique skipped group with static group",
                eval_group.replace(
                    "format('external-pr-approval-skipped-{0}', github.run_id)",
                    "'external-pr-approval-skipped'",
                ),
            ),
        )
        for label, mutated in eval_group_mutations:
            with self.subTest(guard="evaluate-external-pr-approval.concurrency.group", mutation=label):
                self.assertNotEqual(mutated, eval_group)
                mismatches = [
                    _eval_gha_template(mutated, env) != expected
                    for _, env, expected in EVAL_APPROVAL_CONCURRENCY_CASES
                ]
                self.assertTrue(
                    any(mismatches),
                    f"Mutation {label!r} was not caught by EVAL_APPROVAL_CONCURRENCY_CASES",
                )


if __name__ == "__main__":
    unittest.main()

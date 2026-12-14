#!/usr/bin/env python3
"""Fail-closed Python 3.10+ stdlib-only AST & compilation hygiene gate for scripts/."""

from __future__ import annotations

import ast
import os
import py_compile
import stat
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

MAX_SCRIPT_BYTES = 10 * 1024 * 1024
USAGE_TEXT = (
    "Usage: check-python-hygiene.py [--repo-root DIR]\n"
    "Validate all Python files under <repo-root>/scripts for syntax, vacuous assertions,\n"
    "swallowed AssertionError, unseeded random.* calls, and importlib sys.modules registration."
)

# Two-argument unittest.TestCase comparison methods where comparing an identical pure
# expression against itself is either trivially tautological or trivially contradictory.
SELF_COMPARE_UNITTEST_METHODS: dict[str, tuple[str, str]] = {
    "assertEqual": ("first", "second"),
    "assertEquals": ("first", "second"),
    "assertNotEqual": ("first", "second"),
    "assertNotEquals": ("first", "second"),
    "assertIs": ("expr1", "expr2"),
    "assertIsNot": ("expr1", "expr2"),
    "assertAlmostEqual": ("first", "second"),
    "assertAlmostEquals": ("first", "second"),
    "assertNotAlmostEqual": ("first", "second"),
    "assertNotAlmostEquals": ("first", "second"),
    "assertLess": ("a", "b"),
    "assertLessEqual": ("a", "b"),
    "assertGreater": ("a", "b"),
    "assertGreaterEqual": ("a", "b"),
    "assertCountEqual": ("first", "second"),
    "assertSequenceEqual": ("seq1", "seq2"),
    "assertListEqual": ("list1", "list2"),
    "assertTupleEqual": ("tuple1", "tuple2"),
    "assertSetEqual": ("set1", "set2"),
    "assertDictEqual": ("d1", "d2"),
    "assertMultiLineEqual": ("first", "second"),
}

REFLEXIVE_COMPARE_OPS = (ast.Eq, ast.NotEq, ast.Is, ast.IsNot, ast.Lt, ast.LtE, ast.Gt, ast.GtE)
BROAD_EXCEPTION_NAMES = frozenset({"Exception", "BaseException"})
TRY_NODE_TYPES: tuple[type[ast.AST], ...] = (
    (ast.Try, ast.TryStar) if hasattr(ast, "TryStar") else (ast.Try,)
)


@dataclass(frozen=True)
class Finding:
    rule_id: str
    rel_path: str
    lineno: int
    detail: str

    def format_line(self) -> str:
        return f"{self.rule_id} {self.rel_path}:{self.lineno} {self.detail}"


class GuardError(Exception):
    """Fail-closed CLI, filesystem, or boundary validation error (exit code 2)."""


def _has_control_or_nul(value: str) -> bool:
    return any(ord(ch) < 0x20 or ord(ch) == 0x7F for ch in value)


def _validate_path_arg(raw: str, label: str) -> Path:
    if not raw or not raw.strip():
        raise GuardError(f"{label} must not be empty or whitespace")
    if raw != raw.strip():
        raise GuardError(f"{label} must not have leading or trailing whitespace")
    if "\x00" in raw or _has_control_or_nul(raw):
        raise GuardError(f"{label} contains control or NUL characters")
    normalized = raw.replace("\\", "/")
    if "//" in normalized:
        raise GuardError(f"{label} must not contain empty path segments")
    segments = normalized.split("/")
    if any(seg == ".." for seg in segments):
        raise GuardError(f"{label} must not contain '..' traversal segments")
    if normalized != "." and any(seg == "." for seg in segments):
        raise GuardError(f"{label} must not contain non-canonical '.' path segments")
    return Path(raw)


def _parse_args(argv: list[str]) -> tuple[Path | None, bool]:
    repo_root: Path | None = None
    idx = 0
    total = len(argv)
    while idx < total:
        arg = argv[idx]
        if "\x00" in arg or _has_control_or_nul(arg):
            raise GuardError("CLI argument contains control or NUL characters")
        if arg in ("-h", "--help"):
            if total != 1:
                raise GuardError("unexpected arguments combined with --help")
            return None, True
        if arg == "--repo-root":
            if repo_root is not None:
                raise GuardError("duplicate --repo-root argument")
            if idx + 1 >= total:
                raise GuardError("--repo-root requires a directory path")
            repo_root = _validate_path_arg(argv[idx + 1], "--repo-root")
            idx += 2
            continue
        if arg.startswith("--repo-root="):
            if repo_root is not None:
                raise GuardError("duplicate --repo-root argument")
            repo_root = _validate_path_arg(arg.split("=", 1)[1], "--repo-root")
            idx += 1
            continue
        raise GuardError(f"unexpected CLI argument: {arg!r}")
    return repo_root, False


def _strip_single_line_ending(raw: bytes) -> bytes:
    if raw.endswith(b"\r\n"):
        return raw[:-2]
    if raw.endswith(b"\n"):
        return raw[:-1]
    return raw


def _find_repo_root() -> Path:
    try:
        completed = subprocess.run(
            ["git", "rev-parse", "--show-toplevel"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
    except OSError as exc:
        raise GuardError(f"failed to invoke git: {exc}") from exc
    if completed.returncode != 0:
        raise GuardError("unable to determine repository root via git rev-parse --show-toplevel")
    raw_root = _strip_single_line_ending(completed.stdout)
    if not raw_root or b"\x00" in raw_root:
        raise GuardError("git rev-parse returned an empty or NUL-containing path")
    try:
        decoded = os.fsdecode(raw_root)
    except ValueError as exc:
        raise GuardError(f"invalid repository root path: {exc}") from exc
    return _validate_path_arg(decoded, "repository root")


def _open_dir_nofollow(path: str | Path, *, dir_fd: int | None = None, label: str) -> int:
    flags = os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0)
    try:
        meta = os.lstat(path, dir_fd=dir_fd)
    except (OSError, ValueError) as exc:
        raise GuardError(f"{label} does not exist or cannot be inspected") from exc
    if stat.S_ISLNK(meta.st_mode):
        raise GuardError(f"symlink directory is not permitted: {label}")
    if not stat.S_ISDIR(meta.st_mode):
        raise GuardError(f"expected directory, found non-directory: {label}")
    try:
        fd = os.open(path, flags, dir_fd=dir_fd)
    except (OSError, ValueError) as exc:
        raise GuardError(f"unable to open directory safely: {label}") from exc
    try:
        fmeta = os.fstat(fd)
        if not stat.S_ISDIR(fmeta.st_mode):
            raise GuardError(f"expected directory, found non-directory: {label}")
    except Exception:
        os.close(fd)
        raise
    return fd


def _read_regular_file_nofollow(name: str, *, dir_fd: int, rel_posix: str) -> bytes:
    try:
        meta = os.lstat(name, dir_fd=dir_fd)
    except (OSError, ValueError) as exc:
        raise GuardError(f"cannot inspect script file: {rel_posix}") from exc
    if stat.S_ISLNK(meta.st_mode):
        raise GuardError(f"symlink is not permitted in scripts/: {rel_posix}")
    if not stat.S_ISREG(meta.st_mode):
        raise GuardError(f"non-regular file is not permitted for Python script: {rel_posix}")
    if meta.st_size > MAX_SCRIPT_BYTES:
        raise GuardError(f"script exceeds {MAX_SCRIPT_BYTES} byte limit: {rel_posix}")

    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
    try:
        fd = os.open(name, flags, dir_fd=dir_fd)
    except (OSError, ValueError) as exc:
        raise GuardError(f"unable to open script safely: {rel_posix}") from exc
    try:
        fmeta = os.fstat(fd)
        if not stat.S_ISREG(fmeta.st_mode):
            raise GuardError(f"non-regular file is not permitted for Python script: {rel_posix}")
        if fmeta.st_size > MAX_SCRIPT_BYTES:
            raise GuardError(f"script exceeds {MAX_SCRIPT_BYTES} byte limit: {rel_posix}")
        with os.fdopen(fd, "rb", closefd=False) as handle:
            data = handle.read(MAX_SCRIPT_BYTES + 1)
    except GuardError:
        raise
    except (OSError, ValueError) as exc:
        raise GuardError(f"unable to read script: {rel_posix}") from exc
    finally:
        os.close(fd)

    if len(data) > MAX_SCRIPT_BYTES:
        raise GuardError(f"script exceeds {MAX_SCRIPT_BYTES} byte limit: {rel_posix}")
    return data


def _collect_scripts(repo_root: Path) -> list[tuple[str, bytes]]:
    root_fd = _open_dir_nofollow(repo_root, label=str(repo_root))
    try:
        scripts_fd = _open_dir_nofollow("scripts", dir_fd=root_fd, label="scripts")
    finally:
        os.close(root_fd)

    collected: list[tuple[str, bytes]] = []

    def walk_dir(dir_fd: int, rel_prefix: str) -> None:
        try:
            entries = sorted(os.listdir(dir_fd))
        except (OSError, ValueError) as exc:
            raise GuardError(f"unable to list directory: {rel_prefix}") from exc

        for entry in entries:
            if not entry or entry in (".", "..") or "/" in entry or "\x00" in entry:
                raise GuardError(f"invalid directory entry under {rel_prefix}")
            rel_posix = f"{rel_prefix}/{entry}"
            try:
                meta = os.lstat(entry, dir_fd=dir_fd)
            except (OSError, ValueError) as exc:
                raise GuardError(f"cannot inspect entry: {rel_posix}") from exc

            if stat.S_ISLNK(meta.st_mode):
                raise GuardError(f"symlink is not permitted under scripts/: {rel_posix}")
            if stat.S_ISDIR(meta.st_mode):
                if entry.endswith(".py"):
                    raise GuardError(f"non-regular file is not permitted for Python script: {rel_posix}")
                child_fd = _open_dir_nofollow(entry, dir_fd=dir_fd, label=rel_posix)
                try:
                    walk_dir(child_fd, rel_posix)
                finally:
                    os.close(child_fd)
                continue
            if entry.endswith(".py"):
                if not stat.S_ISREG(meta.st_mode):
                    raise GuardError(f"non-regular file is not permitted for Python script: {rel_posix}")
                data = _read_regular_file_nofollow(entry, dir_fd=dir_fd, rel_posix=rel_posix)
                collected.append((rel_posix, data))

    try:
        walk_dir(scripts_fd, "scripts")
    finally:
        os.close(scripts_fd)

    if not collected:
        raise GuardError("no Python scripts found under scripts/")
    return collected


def _check_py_compile(rel_posix: str, raw_bytes: bytes, tmp_dir: Path) -> tuple[ast.Module | None, Finding | None]:
    src_tmp = tmp_dir / "source.py"
    pyc_tmp = tmp_dir / "source.pyc"
    src_tmp.write_bytes(raw_bytes)
    try:
        py_compile.compile(str(src_tmp), cfile=str(pyc_tmp), dfile=rel_posix, doraise=True)
    except py_compile.PyCompileError as exc:
        lineno = 1
        cause = exc.exc_value
        if isinstance(cause, SyntaxError) and cause.lineno:
            lineno = cause.lineno
        message = exc.msg.splitlines()[0] if exc.msg else str(exc)
        return None, Finding("syntax-error", rel_posix, lineno, message)
    except (SyntaxError, ValueError) as exc:
        lineno = exc.lineno if isinstance(exc, SyntaxError) and exc.lineno else 1
        return None, Finding("syntax-error", rel_posix, lineno, str(exc))
    finally:
        src_tmp.unlink(missing_ok=True)
        pyc_tmp.unlink(missing_ok=True)

    try:
        tree = ast.parse(raw_bytes, filename=rel_posix)
    except (SyntaxError, ValueError) as exc:
        lineno = exc.lineno if isinstance(exc, SyntaxError) and exc.lineno else 1
        return None, Finding("syntax-error", rel_posix, lineno, str(exc))
    return tree, None


def _is_pure_expr(node: ast.AST) -> bool:
    """Return True if expression contains no calls, awaits, yields, or assignments."""
    for child in ast.walk(node):
        if isinstance(child, (ast.Call, ast.Await, ast.Yield, ast.YieldFrom, ast.NamedExpr)):
            return False
    return True


def _canonical_ast(node: ast.AST) -> str:
    """Serialize an AST node canonically, ignoring source locations and Load/Store/Del ctx."""
    if isinstance(node, ast.AST):
        parts: list[str] = []
        for field_name, value in ast.iter_fields(node):
            if field_name == "ctx":
                continue
            parts.append(f"{field_name}={_canonical_ast(value)}")
        return f"{type(node).__name__}({', '.join(parts)})"
    if isinstance(node, list):
        return "[" + ", ".join(_canonical_ast(item) for item in node) + "]"
    return repr(node)


def _static_truthiness(node: ast.expr) -> bool | None:
    """Return True if statically always truthy, False if statically always falsy, else None."""
    if isinstance(node, ast.Constant):
        return bool(node.value)
    if isinstance(node, (ast.Tuple, ast.List, ast.Set)):
        if len(node.elts) == 0:
            return False
        if any(not isinstance(elt, ast.Starred) for elt in node.elts):
            return True
        return None
    if isinstance(node, ast.Dict):
        if len(node.keys) == 0:
            return False
        if any(key is not None for key in node.keys):
            return True
        return None
    if isinstance(node, ast.Lambda):
        return True
    if isinstance(node, ast.JoinedStr):
        for value in node.values:
            if isinstance(value, ast.Constant) and isinstance(value.value, str) and value.value:
                return True
        if not node.values:
            return False
        return None
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.Not):
        operand_truth = _static_truthiness(node.operand)
        return None if operand_truth is None else (not operand_truth)
    if isinstance(node, ast.BoolOp):
        child_truths = [_static_truthiness(val) for val in node.values]
        if isinstance(node.op, ast.Or):
            if any(truth is True for truth in child_truths):
                return True
            if all(truth is False for truth in child_truths):
                return False
            return None
        if isinstance(node.op, ast.And):
            if any(truth is False for truth in child_truths):
                return False
            if all(truth is True for truth in child_truths):
                return True
            return None
    return None


def _is_static_non_none(node: ast.expr) -> bool:
    if isinstance(node, ast.Constant):
        return node.value is not None
    if isinstance(node, (ast.Tuple, ast.List, ast.Set, ast.Dict, ast.Lambda, ast.JoinedStr)):
        return True
    return False


def _is_empty_container_literal(node: ast.expr) -> bool:
    if isinstance(node, (ast.Tuple, ast.List, ast.Set)):
        return len(node.elts) == 0
    if isinstance(node, ast.Dict):
        return len(node.keys) == 0
    if isinstance(node, ast.Constant) and isinstance(node.value, (str, bytes)):
        return len(node.value) == 0
    return False


def _is_self_comparison(node: ast.expr) -> bool:
    if not isinstance(node, ast.Compare):
        return False
    if len(node.ops) != 1 or len(node.comparators) != 1:
        return False
    if not isinstance(node.ops[0], REFLEXIVE_COMPARE_OPS):
        return False
    left = node.left
    right = node.comparators[0]
    return _is_pure_expr(left) and _is_pure_expr(right) and _canonical_ast(left) == _canonical_ast(right)


def _get_call_arg(call: ast.Call, pos_index: int, kw_name: str) -> ast.expr | None:
    if len(call.args) > pos_index and not any(
        isinstance(arg, ast.Starred) for arg in call.args[: pos_index + 1]
    ):
        return call.args[pos_index]
    for kw in call.keywords:
        if kw.arg == kw_name:
            return kw.value
    return None


def _is_none_constant(node: ast.expr) -> bool:
    return isinstance(node, ast.Constant) and node.value is None


def _has_escaping_non_raising_exit(stmts: list[ast.stmt], *, in_loop: bool = False) -> bool:
    """Return True if any statement can exit via return/break/continue outside nested scopes."""
    for stmt in stmts:
        if isinstance(stmt, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            continue
        if isinstance(stmt, ast.Return):
            return True
        if isinstance(stmt, (ast.Break, ast.Continue)):
            if not in_loop:
                return True
            continue
        if isinstance(stmt, ast.If):
            if _has_escaping_non_raising_exit(stmt.body, in_loop=in_loop) or _has_escaping_non_raising_exit(
                stmt.orelse, in_loop=in_loop
            ):
                return True
        elif isinstance(stmt, (ast.For, ast.AsyncFor, ast.While)):
            if _has_escaping_non_raising_exit(stmt.body, in_loop=True) or _has_escaping_non_raising_exit(
                stmt.orelse, in_loop=in_loop
            ):
                return True
        elif isinstance(stmt, (ast.With, ast.AsyncWith)):
            if _has_escaping_non_raising_exit(stmt.body, in_loop=in_loop):
                return True
        elif isinstance(stmt, TRY_NODE_TYPES):
            if (
                _has_escaping_non_raising_exit(stmt.body, in_loop=in_loop)
                or any(_has_escaping_non_raising_exit(h.body, in_loop=in_loop) for h in stmt.handlers)
                or _has_escaping_non_raising_exit(stmt.orelse, in_loop=in_loop)
                or _has_escaping_non_raising_exit(stmt.finalbody, in_loop=in_loop)
            ):
                return True
        elif hasattr(ast, "Match") and isinstance(stmt, ast.Match):
            if any(_has_escaping_non_raising_exit(case.body, in_loop=in_loop) for case in stmt.cases):
                return True
    return False


def _always_raises(stmts: list[ast.stmt]) -> bool:
    """Conservatively return True only when every path terminates by raising an exception."""
    for stmt in stmts:
        if isinstance(stmt, ast.Raise):
            return True
        if isinstance(stmt, (ast.Return, ast.Break, ast.Continue)):
            return False
        if isinstance(stmt, ast.If):
            if stmt.orelse and _always_raises(stmt.body) and _always_raises(stmt.orelse):
                return True
            if _has_escaping_non_raising_exit([stmt]):
                return False
        elif isinstance(stmt, TRY_NODE_TYPES):
            if stmt.finalbody:
                if _always_raises(stmt.finalbody):
                    return True
                if _has_escaping_non_raising_exit(stmt.finalbody):
                    return False
            body_raises = _always_raises(stmt.body)
            else_raises = (
                bool(stmt.orelse)
                and not _has_escaping_non_raising_exit(stmt.body)
                and _always_raises(stmt.orelse)
            )
            if (body_raises or else_raises) and all(_always_raises(h.body) for h in stmt.handlers):
                return True
            if _has_escaping_non_raising_exit([stmt]):
                return False
        elif _has_escaping_non_raising_exit([stmt]):
            return False
    return False


def _extract_caught_exception_names(exc_type: ast.expr | None) -> set[str]:
    if exc_type is None:
        return {"BaseException"}
    if isinstance(exc_type, ast.Name):
        return {exc_type.id}
    if isinstance(exc_type, ast.Attribute):
        return {exc_type.attr}
    if isinstance(exc_type, ast.Tuple):
        names: set[str] = set()
        for elt in exc_type.elts:
            names.update(_extract_caught_exception_names(elt))
        return names
    return set()


def _body_contains_assertion_shallow(stmts: list[ast.stmt]) -> bool:
    """Return True if statements contain an assert or assert* call outside nested defs/classes."""
    stack: list[ast.AST] = list(stmts)
    while stack:
        current = stack.pop()
        if isinstance(current, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Lambda)):
            continue
        if isinstance(current, ast.Assert):
            return True
        if isinstance(current, ast.Call) and isinstance(current.func, ast.Attribute):
            if current.func.attr.startswith("assert"):
                return True
        stack.extend(ast.iter_child_nodes(current))
    return False


def _check_assertions_and_handlers(tree: ast.Module, rel_posix: str) -> list[Finding]:
    findings: list[Finding] = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Assert):
            if isinstance(node.test, ast.Tuple) and any(
                not isinstance(elt, ast.Starred) for elt in node.test.elts
            ):
                findings.append(
                    Finding(
                        "vacuous-assert-tuple",
                        rel_posix,
                        node.lineno,
                        "non-empty tuple in assert is always truthy",
                    )
                )
            elif _static_truthiness(node.test) is True:
                findings.append(
                    Finding(
                        "vacuous-assert-const",
                        rel_posix,
                        node.lineno,
                        "assert condition is statically always truthy",
                    )
                )
            elif _is_self_comparison(node.test):
                findings.append(
                    Finding(
                        "vacuous-assert-const",
                        rel_posix,
                        node.lineno,
                        "assert compares an identical pure expression to itself",
                    )
                )
            continue

        if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute):
            method = node.func.attr
            if method == "assertTrue":
                expr = _get_call_arg(node, 0, "expr")
                if expr is not None and (_static_truthiness(expr) is True or _is_self_comparison(expr)):
                    findings.append(
                        Finding(
                            "vacuous-unittest-assert",
                            rel_posix,
                            node.lineno,
                            "assertTrue() receives a statically truthy or self-comparing expression",
                        )
                    )
            elif method == "assertFalse":
                expr = _get_call_arg(node, 0, "expr")
                if expr is not None and (_static_truthiness(expr) is False or _is_self_comparison(expr)):
                    findings.append(
                        Finding(
                            "vacuous-unittest-assert",
                            rel_posix,
                            node.lineno,
                            "assertFalse() receives a statically falsy or self-comparing expression",
                        )
                    )
            elif method == "assertIsNone":
                expr = _get_call_arg(node, 0, "obj")
                if expr is not None and _is_none_constant(expr):
                    findings.append(
                        Finding(
                            "vacuous-unittest-assert",
                            rel_posix,
                            node.lineno,
                            "assertIsNone(None) is vacuous",
                        )
                    )
            elif method == "assertIsNotNone":
                expr = _get_call_arg(node, 0, "obj")
                if expr is not None and _is_static_non_none(expr):
                    findings.append(
                        Finding(
                            "vacuous-unittest-assert",
                            rel_posix,
                            node.lineno,
                            "assertIsNotNone() receives a statically non-None literal",
                        )
                    )
            elif method == "assertIn":
                member = _get_call_arg(node, 0, "member")
                container = _get_call_arg(node, 1, "container")
                if member is not None and container is not None and _is_pure_expr(member):
                    member_canon = _canonical_ast(member)
                    if _is_pure_expr(container) and member_canon == _canonical_ast(container):
                        findings.append(
                            Finding(
                                "vacuous-unittest-assert",
                                rel_posix,
                                node.lineno,
                                "assertIn() checks membership of an expression in itself",
                            )
                        )
                    elif isinstance(container, (ast.List, ast.Tuple, ast.Set)) and any(
                        not isinstance(elt, ast.Starred)
                        and _is_pure_expr(elt)
                        and _canonical_ast(elt) == member_canon
                        for elt in container.elts
                    ):
                        findings.append(
                            Finding(
                                "vacuous-unittest-assert",
                                rel_posix,
                                node.lineno,
                                "assertIn() checks membership in a literal container that explicitly includes the same expression",
                            )
                        )
            elif method == "assertNotIn":
                container = _get_call_arg(node, 1, "container")
                if container is not None and _is_empty_container_literal(container):
                    findings.append(
                        Finding(
                            "vacuous-unittest-assert",
                            rel_posix,
                            node.lineno,
                            "assertNotIn() against an empty literal container is vacuous",
                        )
                    )
            elif method in SELF_COMPARE_UNITTEST_METHODS:
                kw1, kw2 = SELF_COMPARE_UNITTEST_METHODS[method]
                left = _get_call_arg(node, 0, kw1)
                right = _get_call_arg(node, 1, kw2)
                if (
                    left is not None
                    and right is not None
                    and _is_pure_expr(left)
                    and _is_pure_expr(right)
                    and _canonical_ast(left) == _canonical_ast(right)
                ):
                    findings.append(
                        Finding(
                            "vacuous-unittest-assert",
                            rel_posix,
                            node.lineno,
                            f"{method}() compares an identical pure expression to itself",
                        )
                    )
            continue

        if isinstance(node, TRY_NODE_TYPES):
            has_assertion_in_try = _body_contains_assertion_shallow(node.body)
            prior_assertion_reraised = False
            for handler in node.handlers:
                caught = _extract_caught_exception_names(handler.type)
                catches_assertion = "AssertionError" in caught
                catches_broad = bool(caught & BROAD_EXCEPTION_NAMES)
                if catches_assertion:
                    if _always_raises(handler.body):
                        prior_assertion_reraised = True
                    else:
                        findings.append(
                            Finding(
                                "swallowed-assertion-error",
                                rel_posix,
                                handler.lineno,
                                "except AssertionError swallows failure without unconditionally re-raising",
                            )
                        )
                elif catches_broad:
                    if _always_raises(handler.body):
                        prior_assertion_reraised = True
                    elif has_assertion_in_try and not prior_assertion_reraised:
                        findings.append(
                            Finding(
                                "swallowed-assertion-error",
                                rel_posix,
                                handler.lineno,
                                "broad except handler around assertions does not unconditionally re-raise",
                            )
                        )
    return findings


@dataclass
class _ImportBindings:
    random_modules: set[str]
    random_funcs: dict[str, str]  # local_name -> original attr in random
    importlib_modules: set[str]
    importlib_util_modules: set[str]
    module_from_spec_names: set[str]
    sys_modules: set[str]
    sys_modules_dict_names: set[str]

    def copy(self) -> _ImportBindings:
        return _ImportBindings(
            random_modules=set(self.random_modules),
            random_funcs=dict(self.random_funcs),
            importlib_modules=set(self.importlib_modules),
            importlib_util_modules=set(self.importlib_util_modules),
            module_from_spec_names=set(self.module_from_spec_names),
            sys_modules=set(self.sys_modules),
            sys_modules_dict_names=set(self.sys_modules_dict_names),
        )

    def merge_from(self, other: _ImportBindings) -> None:
        self.random_modules.update(other.random_modules)
        self.random_funcs.update(other.random_funcs)
        self.importlib_modules.update(other.importlib_modules)
        self.importlib_util_modules.update(other.importlib_util_modules)
        self.module_from_spec_names.update(other.module_from_spec_names)
        self.sys_modules.update(other.sys_modules)
        self.sys_modules_dict_names.update(other.sys_modules_dict_names)

    def discard_name(self, name: str) -> None:
        self.random_modules.discard(name)
        self.random_funcs.pop(name, None)
        self.importlib_modules.discard(name)
        self.importlib_util_modules.discard(name)
        self.module_from_spec_names.discard(name)
        self.sys_modules.discard(name)
        self.sys_modules_dict_names.discard(name)


def _apply_import_stmt(
    stmt: ast.Import | ast.ImportFrom,
    bindings: _ImportBindings,
    rel_posix: str,
    findings: list[Finding],
) -> None:
    if isinstance(stmt, ast.Import):
        for alias in stmt.names:
            if alias.asname:
                local = alias.asname
                bindings.discard_name(local)
                if alias.name == "random":
                    bindings.random_modules.add(local)
                elif alias.name == "importlib":
                    bindings.importlib_modules.add(local)
                elif alias.name == "importlib.util":
                    bindings.importlib_util_modules.add(local)
                elif alias.name == "sys":
                    bindings.sys_modules.add(local)
            else:
                top_pkg = alias.name.split(".", 1)[0]
                bindings.discard_name(top_pkg)
                if top_pkg == "random":
                    bindings.random_modules.add(top_pkg)
                elif top_pkg == "importlib":
                    bindings.importlib_modules.add(top_pkg)
                elif top_pkg == "sys":
                    bindings.sys_modules.add(top_pkg)
    else:
        if stmt.level != 0 or stmt.module is None:
            return
        for alias in stmt.names:
            if alias.name == "*":
                if stmt.module == "random":
                    findings.append(
                        Finding(
                            "unseeded-random",
                            rel_posix,
                            stmt.lineno,
                            "wildcard import from random is forbidden; use explicit random.Random(seed)",
                        )
                    )
                continue
            local = alias.asname or alias.name
            bindings.discard_name(local)
            if stmt.module == "random":
                bindings.random_funcs[local] = alias.name
            elif stmt.module == "importlib" and alias.name == "util":
                bindings.importlib_util_modules.add(local)
            elif stmt.module == "importlib.util" and alias.name == "module_from_spec":
                bindings.module_from_spec_names.add(local)
            elif stmt.module == "sys" and alias.name == "modules":
                bindings.sys_modules_dict_names.add(local)


def _has_explicit_non_none_seed(call: ast.Call, kw_name: str) -> bool:
    seed_arg = _get_call_arg(call, 0, kw_name)
    if seed_arg is None or _is_none_constant(seed_arg):
        return False
    return True


def _is_module_from_spec_call(node: ast.AST, bindings: _ImportBindings) -> bool:
    if not isinstance(node, ast.Call):
        return False
    func = node.func
    if isinstance(func, ast.Name) and func.id in bindings.module_from_spec_names:
        return True
    if isinstance(func, ast.Attribute) and func.attr == "module_from_spec":
        owner = func.value
        if isinstance(owner, ast.Name) and owner.id in bindings.importlib_util_modules:
            return True
        if (
            isinstance(owner, ast.Attribute)
            and owner.attr == "util"
            and isinstance(owner.value, ast.Name)
            and owner.value.id in bindings.importlib_modules
        ):
            return True
    return False


def _is_sys_modules_expr(node: ast.expr, bindings: _ImportBindings) -> bool:
    if isinstance(node, ast.Name) and node.id in bindings.sys_modules_dict_names:
        return True
    if (
        isinstance(node, ast.Attribute)
        and node.attr == "modules"
        and isinstance(node.value, ast.Name)
        and node.value.id in bindings.sys_modules
    ):
        return True
    return False


def _registered_sys_module_targets(stmt: ast.stmt, bindings: _ImportBindings) -> set[str]:
    """Return canonical AST strings of expressions registered into sys.modules by `stmt`."""
    registered: set[str] = set()
    if isinstance(stmt, ast.Assign):
        assigns_to_sys_modules = any(
            isinstance(target, ast.Subscript) and _is_sys_modules_expr(target.value, bindings)
            for target in stmt.targets
        )
        if assigns_to_sys_modules:
            if _is_pure_expr(stmt.value):
                registered.add(_canonical_ast(stmt.value))
            for target in stmt.targets:
                if not (isinstance(target, ast.Subscript) and _is_sys_modules_expr(target.value, bindings)):
                    if _is_pure_expr(target):
                        registered.add(_canonical_ast(target))
    elif isinstance(stmt, ast.Expr) and isinstance(stmt.value, ast.Call):
        call = stmt.value
        if isinstance(call.func, ast.Attribute) and _is_sys_modules_expr(call.func.value, bindings):
            if call.func.attr == "setdefault":
                val = _get_call_arg(call, 1, "default")
                if val is not None and _is_pure_expr(val):
                    registered.add(_canonical_ast(val))
            elif call.func.attr == "update" and len(call.args) == 1 and isinstance(call.args[0], ast.Dict):
                for key, val in zip(call.args[0].keys, call.args[0].values):
                    if key is not None and val is not None and _is_pure_expr(val):
                        registered.add(_canonical_ast(val))
    return registered


def _classify_binding_value(value: ast.expr, bindings: _ImportBindings) -> tuple[str, str | None] | None:
    if isinstance(value, ast.Name):
        name = value.id
        if name in bindings.random_modules:
            return ("random_module", None)
        if name in bindings.random_funcs:
            return ("random_func", bindings.random_funcs[name])
        if name in bindings.importlib_modules:
            return ("importlib_module", None)
        if name in bindings.importlib_util_modules:
            return ("importlib_util_module", None)
        if name in bindings.module_from_spec_names:
            return ("module_from_spec", None)
        if name in bindings.sys_modules:
            return ("sys_module", None)
        if name in bindings.sys_modules_dict_names:
            return ("sys_modules_dict", None)
        return None
    if isinstance(value, ast.Attribute):
        owner = value.value
        if isinstance(owner, ast.Name):
            if owner.id in bindings.random_modules:
                return ("random_func", value.attr)
            if owner.id in bindings.importlib_modules and value.attr == "util":
                return ("importlib_util_module", None)
            if owner.id in bindings.importlib_util_modules and value.attr == "module_from_spec":
                return ("module_from_spec", None)
            if owner.id in bindings.sys_modules and value.attr == "modules":
                return ("sys_modules_dict", None)
        elif (
            isinstance(owner, ast.Attribute)
            and owner.attr == "util"
            and isinstance(owner.value, ast.Name)
            and owner.value.id in bindings.importlib_modules
            and value.attr == "module_from_spec"
        ):
            return ("module_from_spec", None)
    return None


def _apply_binding_alias(
    name: str,
    kind_info: tuple[str, str | None] | None,
    bindings: _ImportBindings,
) -> None:
    bindings.discard_name(name)
    if kind_info is None:
        return
    kind, detail = kind_info
    if kind == "random_module":
        bindings.random_modules.add(name)
    elif kind == "random_func" and detail is not None:
        bindings.random_funcs[name] = detail
    elif kind == "importlib_module":
        bindings.importlib_modules.add(name)
    elif kind == "importlib_util_module":
        bindings.importlib_util_modules.add(name)
    elif kind == "module_from_spec":
        bindings.module_from_spec_names.add(name)
    elif kind == "sys_module":
        bindings.sys_modules.add(name)
    elif kind == "sys_modules_dict":
        bindings.sys_modules_dict_names.add(name)


def _apply_assignment(
    targets: list[ast.expr],
    value: ast.expr,
    bindings: _ImportBindings,
    current_unreg: set[str],
) -> None:
    creates_unreg = _is_module_from_spec_call(value, bindings) or (
        _is_pure_expr(value) and _canonical_ast(value) in current_unreg
    )
    alias_info = _classify_binding_value(value, bindings)
    for target in targets:
        if isinstance(target, ast.Subscript) and _is_sys_modules_expr(target.value, bindings):
            continue
        if isinstance(target, ast.Name):
            _apply_binding_alias(target.id, alias_info, bindings)
        if _is_pure_expr(target):
            target_canon = _canonical_ast(target)
            if creates_unreg:
                current_unreg.add(target_canon)
            else:
                current_unreg.discard(target_canon)


def _check_random_in_expr(node: ast.AST, bindings: _ImportBindings, rel_posix: str, findings: list[Finding]) -> None:
    """Scan expressions (without descending into nested def/class scopes) for unseeded random usage."""
    stack: list[ast.AST] = [node]
    while stack:
        current = stack.pop()
        if isinstance(current, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            continue
        if isinstance(current, ast.Call):
            func = current.func
            if isinstance(func, ast.Attribute) and isinstance(func.value, ast.Name):
                if func.value.id in bindings.random_modules:
                    attr = func.attr
                    if attr == "Random":
                        if not _has_explicit_non_none_seed(current, "x"):
                            findings.append(
                                Finding(
                                    "unseeded-random",
                                    rel_posix,
                                    current.lineno,
                                    "random.Random() requires an explicit non-None seed",
                                )
                            )
                    elif attr == "seed":
                        if not _has_explicit_non_none_seed(current, "a"):
                            findings.append(
                                Finding(
                                    "unseeded-random",
                                    rel_posix,
                                    current.lineno,
                                    "random.seed() requires an explicit non-None seed",
                                )
                            )
                    else:
                        findings.append(
                            Finding(
                                "unseeded-random",
                                rel_posix,
                                current.lineno,
                                f"unseeded global random.{attr}() call; use an explicit random.Random(seed) instance",
                            )
                        )
            elif isinstance(func, ast.Name) and func.id in bindings.random_funcs:
                orig = bindings.random_funcs[func.id]
                if orig == "Random":
                    if not _has_explicit_non_none_seed(current, "x"):
                        findings.append(
                            Finding(
                                "unseeded-random",
                                rel_posix,
                                current.lineno,
                                "Random() requires an explicit non-None seed",
                            )
                        )
                elif orig == "seed":
                    if not _has_explicit_non_none_seed(current, "a"):
                        findings.append(
                            Finding(
                                "unseeded-random",
                                rel_posix,
                                current.lineno,
                                "seed() requires an explicit non-None seed",
                            )
                        )
                else:
                    findings.append(
                        Finding(
                            "unseeded-random",
                            rel_posix,
                            current.lineno,
                            f"unseeded random.{orig}() call; use an explicit random.Random(seed) instance",
                        )
                    )
        stack.extend(ast.iter_child_nodes(current))


def _check_exec_module_in_expr(
    node: ast.AST,
    bindings: _ImportBindings,
    unregistered: set[str],
    rel_posix: str,
    findings: list[Finding],
) -> None:
    stack: list[ast.AST] = [node]
    while stack:
        current = stack.pop()
        if isinstance(current, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            continue
        if isinstance(current, ast.Call) and isinstance(current.func, ast.Attribute) and current.func.attr == "exec_module":
            mod_arg = _get_call_arg(current, 0, "module")
            if mod_arg is not None:
                if _is_module_from_spec_call(mod_arg, bindings):
                    findings.append(
                        Finding(
                            "importlib-missing-sys-modules",
                            rel_posix,
                            current.lineno,
                            "module_from_spec() passed directly to exec_module() without sys.modules registration",
                        )
                    )
                elif _is_pure_expr(mod_arg) and _canonical_ast(mod_arg) in unregistered:
                    findings.append(
                        Finding(
                            "importlib-missing-sys-modules",
                            rel_posix,
                            current.lineno,
                            "exec_module() called before registering module_from_spec() result in sys.modules",
                        )
                    )
        stack.extend(ast.iter_child_nodes(current))


def _collect_param_names(args: ast.arguments) -> set[str]:
    names: set[str] = set()
    for arg in (*args.posonlyargs, *args.args, *args.kwonlyargs):
        names.add(arg.arg)
    if args.vararg is not None:
        names.add(args.vararg.arg)
    if args.kwarg is not None:
        names.add(args.kwarg.arg)
    return names


@dataclass
class _FlowResult:
    fallthrough_unreg: set[str]
    may_throw_unreg: set[str]
    break_unreg: set[str]
    continue_unreg: set[str]
    can_fallthrough: bool
    has_break: bool


def _append_unique_findings(dst: list[Finding], extra: list[Finding]) -> None:
    if not extra:
        return
    seen = set(dst)
    for item in extra:
        if item not in seen:
            dst.append(item)
            seen.add(item)


def _analyze_block(
    stmts: list[ast.stmt],
    bindings: _ImportBindings,
    unregistered: set[str],
    rel_posix: str,
    findings: list[Finding],
) -> _FlowResult:
    """Flow-sensitively analyze statements for unseeded random and importlib sys.modules order."""
    current_unreg = set(unregistered)
    may_throw_unreg = set(unregistered)
    break_unreg: set[str] = set()
    continue_unreg: set[str] = set()
    can_fallthrough = True
    has_break = False

    for idx, stmt in enumerate(stmts):
        if not can_fallthrough:
            _analyze_block(stmts[idx:], bindings.copy(), set(), rel_posix, findings)
            break

        if isinstance(stmt, (ast.Import, ast.ImportFrom)):
            _apply_import_stmt(stmt, bindings, rel_posix, findings)
            continue

        if isinstance(stmt, (ast.FunctionDef, ast.AsyncFunctionDef)):
            for dec in stmt.decorator_list:
                _check_random_in_expr(dec, bindings, rel_posix, findings)
                _check_exec_module_in_expr(dec, bindings, current_unreg, rel_posix, findings)
            for default in (*stmt.args.defaults, *(d for d in stmt.args.kw_defaults if d is not None)):
                _check_random_in_expr(default, bindings, rel_posix, findings)
                _check_exec_module_in_expr(default, bindings, current_unreg, rel_posix, findings)
            child_bindings = bindings.copy()
            param_names = _collect_param_names(stmt.args)
            param_canons = {_canonical_ast(ast.Name(id=p, ctx=ast.Load())) for p in param_names}
            for param in param_names:
                child_bindings.discard_name(param)
            child_unreg = {u for u in current_unreg if u not in param_canons}
            _analyze_block(stmt.body, child_bindings, child_unreg, rel_posix, findings)
            bindings.discard_name(stmt.name)
            current_unreg.discard(_canonical_ast(ast.Name(id=stmt.name, ctx=ast.Load())))
            may_throw_unreg |= current_unreg
            continue

        if isinstance(stmt, ast.ClassDef):
            for node in (*stmt.decorator_list, *stmt.bases, *(kw.value for kw in stmt.keywords)):
                _check_random_in_expr(node, bindings, rel_posix, findings)
                _check_exec_module_in_expr(node, bindings, current_unreg, rel_posix, findings)
            _analyze_block(stmt.body, bindings.copy(), set(current_unreg), rel_posix, findings)
            bindings.discard_name(stmt.name)
            current_unreg.discard(_canonical_ast(ast.Name(id=stmt.name, ctx=ast.Load())))
            may_throw_unreg |= current_unreg
            continue

        if isinstance(stmt, (ast.Return, ast.Raise)):
            _check_random_in_expr(stmt, bindings, rel_posix, findings)
            _check_exec_module_in_expr(stmt, bindings, current_unreg, rel_posix, findings)
            may_throw_unreg |= current_unreg
            can_fallthrough = False
            current_unreg = set()
            continue

        if isinstance(stmt, ast.Break):
            break_unreg |= current_unreg
            has_break = True
            can_fallthrough = False
            current_unreg = set()
            continue

        if isinstance(stmt, ast.Continue):
            continue_unreg |= current_unreg
            can_fallthrough = False
            current_unreg = set()
            continue

        if isinstance(stmt, ast.If):
            _check_random_in_expr(stmt.test, bindings, rel_posix, findings)
            _check_exec_module_in_expr(stmt.test, bindings, current_unreg, rel_posix, findings)
            then_bindings = bindings.copy()
            else_bindings = bindings.copy()
            then_res = _analyze_block(stmt.body, then_bindings, current_unreg, rel_posix, findings)
            else_res = _analyze_block(stmt.orelse, else_bindings, current_unreg, rel_posix, findings)
            bindings.merge_from(then_bindings)
            bindings.merge_from(else_bindings)
            may_throw_unreg |= then_res.may_throw_unreg | else_res.may_throw_unreg
            break_unreg |= then_res.break_unreg | else_res.break_unreg
            has_break = has_break or then_res.has_break or else_res.has_break
            continue_unreg |= then_res.continue_unreg | else_res.continue_unreg
            next_unreg: set[str] = set()
            if then_res.can_fallthrough:
                next_unreg |= then_res.fallthrough_unreg
            if else_res.can_fallthrough:
                next_unreg |= else_res.fallthrough_unreg
            can_fallthrough = then_res.can_fallthrough or else_res.can_fallthrough
            current_unreg = next_unreg
            continue

        if isinstance(stmt, (ast.For, ast.AsyncFor, ast.While)):
            loop_header = stmt.test if isinstance(stmt, ast.While) else stmt.iter
            _check_random_in_expr(loop_header, bindings, rel_posix, findings)
            _check_exec_module_in_expr(loop_header, bindings, current_unreg, rel_posix, findings)
            loop_target_name = (
                stmt.target.id
                if isinstance(stmt, (ast.For, ast.AsyncFor)) and isinstance(stmt.target, ast.Name)
                else None
            )
            loop_in = set(current_unreg)
            body_bindings = bindings.copy()
            if loop_target_name is not None:
                body_bindings.discard_name(loop_target_name)
                loop_in.discard(_canonical_ast(ast.Name(id=loop_target_name, ctx=ast.Load())))
            body_res = _analyze_block(stmt.body, body_bindings, loop_in, rel_posix, findings)
            iter_next = set(current_unreg)
            if body_res.can_fallthrough:
                iter_next |= body_res.fallthrough_unreg
            iter_next |= body_res.continue_unreg
            pass2_in = set(iter_next)
            if loop_target_name is not None:
                pass2_in.discard(_canonical_ast(ast.Name(id=loop_target_name, ctx=ast.Load())))
            if pass2_in - loop_in:
                pass2_bindings = body_bindings.copy()
                if loop_target_name is not None:
                    pass2_bindings.discard_name(loop_target_name)
                pass2_findings: list[Finding] = []
                if isinstance(stmt, ast.While):
                    _check_exec_module_in_expr(stmt.test, pass2_bindings, pass2_in, rel_posix, pass2_findings)
                pass2_res = _analyze_block(stmt.body, pass2_bindings, pass2_in, rel_posix, pass2_findings)
                _append_unique_findings(findings, pass2_findings)
                body_bindings.merge_from(pass2_bindings)
                body_res = _FlowResult(
                    fallthrough_unreg=body_res.fallthrough_unreg | pass2_res.fallthrough_unreg,
                    may_throw_unreg=body_res.may_throw_unreg | pass2_res.may_throw_unreg,
                    break_unreg=body_res.break_unreg | pass2_res.break_unreg,
                    continue_unreg=body_res.continue_unreg | pass2_res.continue_unreg,
                    can_fallthrough=body_res.can_fallthrough or pass2_res.can_fallthrough,
                    has_break=body_res.has_break or pass2_res.has_break,
                )
                if body_res.can_fallthrough:
                    iter_next |= body_res.fallthrough_unreg
                iter_next |= body_res.continue_unreg
            bindings.merge_from(body_bindings)
            else_bindings = bindings.copy()
            else_res = _analyze_block(stmt.orelse, else_bindings, iter_next, rel_posix, findings)
            bindings.merge_from(else_bindings)
            may_throw_unreg |= body_res.may_throw_unreg | else_res.may_throw_unreg
            break_unreg |= else_res.break_unreg
            has_break = has_break or else_res.has_break
            continue_unreg |= else_res.continue_unreg
            can_fallthrough = else_res.can_fallthrough or body_res.has_break
            current_unreg = (
                else_res.fallthrough_unreg if else_res.can_fallthrough else set()
            ) | body_res.break_unreg
            continue

        if isinstance(stmt, (ast.With, ast.AsyncWith)):
            for item in stmt.items:
                _check_random_in_expr(item.context_expr, bindings, rel_posix, findings)
                _check_exec_module_in_expr(item.context_expr, bindings, current_unreg, rel_posix, findings)
                if isinstance(item.optional_vars, ast.Name):
                    bindings.discard_name(item.optional_vars.id)
                    current_unreg.discard(_canonical_ast(item.optional_vars))
            with_res = _analyze_block(stmt.body, bindings, current_unreg, rel_posix, findings)
            may_throw_unreg |= with_res.may_throw_unreg
            break_unreg |= with_res.break_unreg
            has_break = has_break or with_res.has_break
            continue_unreg |= with_res.continue_unreg
            can_fallthrough = with_res.can_fallthrough
            current_unreg = with_res.fallthrough_unreg if can_fallthrough else set()
            continue

        if isinstance(stmt, TRY_NODE_TYPES):
            body_bindings = bindings.copy()
            body_res = _analyze_block(stmt.body, body_bindings, current_unreg, rel_posix, findings)
            bindings.merge_from(body_bindings)
            else_bindings = bindings.copy()
            else_in = body_res.fallthrough_unreg if body_res.can_fallthrough else set()
            else_res = _analyze_block(stmt.orelse, else_bindings, else_in, rel_posix, findings)
            if body_res.can_fallthrough:
                bindings.merge_from(else_bindings)
            if stmt.orelse:
                merged_can_fall = body_res.can_fallthrough and else_res.can_fallthrough
                merged_unreg = set(else_res.fallthrough_unreg) if merged_can_fall else set()
            else:
                merged_can_fall = body_res.can_fallthrough
                merged_unreg = set(body_res.fallthrough_unreg) if merged_can_fall else set()

            try_may_throw = set(body_res.may_throw_unreg)
            try_break_unreg = set(body_res.break_unreg)
            try_has_break = body_res.has_break
            try_continue_unreg = set(body_res.continue_unreg)
            if body_res.can_fallthrough:
                try_may_throw |= else_res.may_throw_unreg
                try_break_unreg |= else_res.break_unreg
                try_has_break = try_has_break or else_res.has_break
                try_continue_unreg |= else_res.continue_unreg

            for handler in stmt.handlers:
                handler_bindings = bindings.copy()
                handler_in = set(body_res.may_throw_unreg)
                if handler.name:
                    handler_bindings.discard_name(handler.name)
                    handler_in.discard(_canonical_ast(ast.Name(id=handler.name, ctx=ast.Load())))
                handler_res = _analyze_block(handler.body, handler_bindings, handler_in, rel_posix, findings)
                bindings.merge_from(handler_bindings)
                try_may_throw |= handler_res.may_throw_unreg
                try_break_unreg |= handler_res.break_unreg
                try_has_break = try_has_break or handler_res.has_break
                try_continue_unreg |= handler_res.continue_unreg
                if handler_res.can_fallthrough:
                    merged_can_fall = True
                    merged_unreg |= handler_res.fallthrough_unreg

            if not stmt.finalbody:
                may_throw_unreg |= try_may_throw
                break_unreg |= try_break_unreg
                has_break = has_break or try_has_break
                continue_unreg |= try_continue_unreg
                can_fallthrough = merged_can_fall
                current_unreg = merged_unreg if merged_can_fall else set()
            else:
                pre_final_bindings = bindings.copy()
                final_bindings = bindings.copy()
                final_res = _analyze_block(stmt.finalbody, final_bindings, merged_unreg, rel_posix, findings)
                bindings.merge_from(final_bindings)
                non_normal_in = (try_may_throw | try_break_unreg | try_continue_unreg) - merged_unreg
                if non_normal_in:
                    extra_findings: list[Finding] = []
                    final_exc_res = _analyze_block(
                        stmt.finalbody,
                        pre_final_bindings,
                        merged_unreg | non_normal_in,
                        rel_posix,
                        extra_findings,
                    )
                    _append_unique_findings(findings, extra_findings)
                    may_throw_unreg |= final_exc_res.may_throw_unreg
                    break_unreg |= final_exc_res.break_unreg
                    has_break = has_break or final_exc_res.has_break
                    continue_unreg |= final_exc_res.continue_unreg
                may_throw_unreg |= final_res.may_throw_unreg
                if final_res.can_fallthrough:
                    may_throw_unreg |= try_may_throw
                    break_unreg |= try_break_unreg
                    has_break = has_break or try_has_break
                    continue_unreg |= try_continue_unreg
                break_unreg |= final_res.break_unreg
                has_break = has_break or final_res.has_break
                continue_unreg |= final_res.continue_unreg
                can_fallthrough = merged_can_fall and final_res.can_fallthrough
                current_unreg = final_res.fallthrough_unreg if can_fallthrough else set()
            continue

        if hasattr(ast, "Match") and isinstance(stmt, ast.Match):
            _check_random_in_expr(stmt.subject, bindings, rel_posix, findings)
            _check_exec_module_in_expr(stmt.subject, bindings, current_unreg, rel_posix, findings)
            merged_cases = set(current_unreg)
            for case in stmt.cases:
                if case.guard is not None:
                    _check_random_in_expr(case.guard, bindings, rel_posix, findings)
                    _check_exec_module_in_expr(case.guard, bindings, current_unreg, rel_posix, findings)
                case_bindings = bindings.copy()
                case_res = _analyze_block(case.body, case_bindings, current_unreg, rel_posix, findings)
                bindings.merge_from(case_bindings)
                may_throw_unreg |= case_res.may_throw_unreg
                break_unreg |= case_res.break_unreg
                has_break = has_break or case_res.has_break
                continue_unreg |= case_res.continue_unreg
                if case_res.can_fallthrough:
                    merged_cases |= case_res.fallthrough_unreg
            current_unreg = merged_cases
            continue

        # Ordinary statement: inspect expressions first, then update module registration state.
        _check_random_in_expr(stmt, bindings, rel_posix, findings)
        _check_exec_module_in_expr(stmt, bindings, current_unreg, rel_posix, findings)

        registered_now = _registered_sys_module_targets(stmt, bindings)
        if isinstance(stmt, ast.Assign):
            _apply_assignment(stmt.targets, stmt.value, bindings, current_unreg)
        elif isinstance(stmt, ast.AnnAssign) and stmt.value is not None:
            _apply_assignment([stmt.target], stmt.value, bindings, current_unreg)

        if registered_now:
            current_unreg.difference_update(registered_now)
        may_throw_unreg |= current_unreg

    return _FlowResult(
        fallthrough_unreg=current_unreg if can_fallthrough else set(),
        may_throw_unreg=may_throw_unreg,
        break_unreg=break_unreg,
        continue_unreg=continue_unreg,
        can_fallthrough=can_fallthrough,
        has_break=has_break,
    )


def check_script_bytes(rel_posix: str, raw_bytes: bytes, tmp_dir: Path) -> list[Finding]:
    tree, compile_finding = _check_py_compile(rel_posix, raw_bytes, tmp_dir)
    if compile_finding is not None or tree is None:
        return [compile_finding] if compile_finding is not None else []

    findings: list[Finding] = []
    findings.extend(_check_assertions_and_handlers(tree, rel_posix))

    initial_bindings = _ImportBindings(
        random_modules=set(),
        random_funcs={},
        importlib_modules=set(),
        importlib_util_modules=set(),
        module_from_spec_names=set(),
        sys_modules=set(),
        sys_modules_dict_names=set(),
    )
    _analyze_block(tree.body, initial_bindings, set(), rel_posix, findings)
    return findings


def main(argv: list[str] | None = None) -> int:
    arguments = sys.argv[1:] if argv is None else argv
    try:
        repo_root_arg, show_help = _parse_args(arguments)
        if show_help:
            print(USAGE_TEXT)
            return 0
        repo_root = _find_repo_root() if repo_root_arg is None else repo_root_arg
        scripts = _collect_scripts(repo_root)
    except GuardError as exc:
        print(f"python-hygiene-error: {exc}", file=sys.stderr)
        return 2

    findings: list[Finding] = []
    try:
        with tempfile.TemporaryDirectory(prefix="rxdbdotnet-py-hygiene-") as tmp_name:
            tmp_dir = Path(tmp_name)
            for rel_posix, raw_bytes in scripts:
                findings.extend(check_script_bytes(rel_posix, raw_bytes, tmp_dir))
    except (OSError, ValueError) as exc:
        print(f"python-hygiene-error: {exc}", file=sys.stderr)
        return 2

    if findings:
        unique_lines = sorted({finding.format_line() for finding in findings})
        print(
            f"FAIL: Python script hygiene gate found {len(unique_lines)} violation(s):",
            file=sys.stderr,
        )
        for line in unique_lines:
            print(f"  - {line}", file=sys.stderr)
        return 1

    print(f"OK: checked {len(scripts)} Python script(s) under scripts/ with 0 hygiene violations.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

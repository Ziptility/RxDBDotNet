#!/usr/bin/env python3
"""Self-tests for scripts/check-tracked-secrets.py and repository .gitignore coverage."""

from __future__ import annotations

import base64
import os
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SCANNER_PATH = Path(__file__).with_name("check-tracked-secrets.py")
STRIPPED_GIT_ENV_VARS = frozenset(
    {
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_INDEX_FILE",
        "GIT_COMMON_DIR",
        "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES",
        "GIT_CONFIG",
        "GIT_CONFIG_PARAMETERS",
        "GIT_CONFIG_COUNT",
        "GIT_PREFIX",
        "GIT_NAMESPACE",
        "GIT_CEILING_DIRECTORIES",
    }
)


def _isolated_git_env(overrides: dict[str, str] | None = None) -> dict[str, str]:
    env = {
        key: value
        for key, value in os.environ.items()
        if key not in STRIPPED_GIT_ENV_VARS
        and not key.startswith(("GIT_CONFIG_KEY_", "GIT_CONFIG_VALUE_"))
    }
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    env["GIT_CONFIG_GLOBAL"] = os.devnull
    if overrides:
        env.update(overrides)
    return env


class TrackedSecretsScannerTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmpdir.cleanup)
        self.repo = Path(self._tmpdir.name)
        self._init_isolated_repo(self.repo)
        self._git("config", "user.email", "scanner-test@example.invalid")
        self._git("config", "user.name", "Scanner Test")

        target = self.repo / "check-tracked-secrets.py"
        shutil.copy2(SCANNER_PATH, target)
        self._git("add", "check-tracked-secrets.py")

    def _init_isolated_repo(self, repo_path: Path) -> None:
        self._git("init", "--quiet", cwd=repo_path)
        info_exclude = repo_path / ".git" / "info" / "exclude"
        if info_exclude.exists():
            info_exclude.write_text("", encoding="utf-8")

    def _git(
        self,
        *args: str,
        cwd: Path | None = None,
        check: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["git", "-c", f"core.excludesFile={os.devnull}", *args],
            cwd=cwd or self.repo,
            env=_isolated_git_env(),
            capture_output=True,
            text=True,
            check=check,
        )

    def _run_scanner(
        self,
        *args: str,
        cwd: Path | None = None,
        env: dict[str, str] | None = None,
        timeout: float | None = None,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, "-B", str(SCANNER_PATH), *args],
            cwd=cwd or self.repo,
            env=_isolated_git_env() if env is None else env,
            capture_output=True,
            text=True,
            check=False,
            timeout=timeout,
        )

    def _run_scanner_with_fake_git(
        self,
        repo_root: Path,
        tracked_paths: list[bytes],
        *,
        toplevel_output: bytes | None = None,
        ls_files_output: bytes | None = None,
        ls_files_returncode: int = 0,
    ) -> subprocess.CompletedProcess[str]:
        raw_toplevel = (
            os.fsencode(str(repo_root)) + b"\n"
            if toplevel_output is None
            else toplevel_output
        )
        raw_ls_files = (
            (b"\0".join(tracked_paths) + b"\0" if tracked_paths else b"")
            if ls_files_output is None
            else ls_files_output
        )
        with tempfile.TemporaryDirectory() as shim_dir_name:
            shim_dir = Path(shim_dir_name)
            helper = shim_dir / "fake_git.py"
            helper.write_text(
                "import sys\n"
                f"TOPLEVEL = {raw_toplevel!r}\n"
                f"LS_FILES = {raw_ls_files!r}\n"
                f"LS_FILES_RC = {ls_files_returncode!r}\n"
                "args = sys.argv[1:]\n"
                "if args == ['rev-parse', '--show-toplevel']:\n"
                "    sys.stdout.buffer.write(TOPLEVEL)\n"
                "    raise SystemExit(0)\n"
                "if args == ['ls-files', '-z']:\n"
                "    sys.stdout.buffer.write(LS_FILES)\n"
                "    raise SystemExit(LS_FILES_RC)\n"
                "raise SystemExit(1)\n",
                encoding="utf-8",
            )
            wrapper = shim_dir / "git"
            wrapper.write_text(
                "#!/bin/sh\n"
                f"exec {shlex.quote(sys.executable)} -B {shlex.quote(str(helper))} \"$@\"\n",
                encoding="utf-8",
            )
            wrapper.chmod(0o755)
            return self._run_scanner(
                cwd=repo_root,
                env=_isolated_git_env({"PATH": str(shim_dir)}),
            )

    def _assert_finding(
        self,
        filename: str,
        expected_rule: str,
        payload: str | bytes,
        *,
        expected_path: str | None = None,
        forbidden_output: str | None = None,
    ) -> None:
        target = self.repo / filename
        target.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(payload, bytes):
            target.write_bytes(payload)
        else:
            target.write_text(payload, encoding="utf-8")

        self._git("add", filename)
        try:
            result = self._run_scanner()
            self.assertEqual(
                result.returncode,
                1,
                f"{expected_rule}: expected exit 1, got {result.returncode} ({result.stdout!r})",
            )
            self.assertEqual(result.stdout.strip(), f"{expected_rule} {expected_path or filename}")
            self.assertEqual(result.stderr, "")
            expected_hidden = (
                forbidden_output
                if forbidden_output is not None
                else (payload if isinstance(payload, str) else "")
            )
            if expected_hidden:
                self.assertNotIn(expected_hidden, result.stdout)
                self.assertNotIn(expected_hidden, result.stderr)
        finally:
            self._git("rm", "--quiet", "--force", filename)

    def test_clean_repo_passes(self) -> None:
        result = self._run_scanner()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "No tracked secret patterns found.")

    def test_detects_all_secret_classes_without_disclosure(self) -> None:
        google_sample = "AIza" + ("A" * 35)
        self._assert_finding("google.txt", "google-api-key", google_sample)

        aws_id_sample = "AKIA" + ("B" * 16)
        self._assert_finding("aws-id.txt", "aws-access-key-id", aws_id_sample)

        aws_temp_sample = "ASIA" + ("B" * 16)
        self._assert_finding("aws-temp-id.txt", "aws-access-key-id", aws_temp_sample)

        aws_value_sample = "C" * 39 + "+"
        for name, case_text in (
            ("aws-secret.env", f"AWS_SECRET_ACCESS_KEY={aws_value_sample}"),
            ("aws-prefixed.env", f"PROD_AWS_SECRET_ACCESS_KEY={aws_value_sample}"),
            ("tf-aws.env", f"TF_VAR_aws_secret_access_key={aws_value_sample}"),
            ("my-secret.env", f"MY_SecretAccessKey={aws_value_sample}"),
            ("indexed-secret.env", f"SecretAccessKey_1={aws_value_sample}"),
        ):
            self._assert_finding(
                name,
                "aws-secret-key-assignment",
                case_text,
                forbidden_output=aws_value_sample,
            )

        gh_sample_a = "ghp_" + ("D" * 36)
        self._assert_finding("github.txt", "github-token", gh_sample_a)
        gh_sample_b = "github_pat_" + ("D" * 42)
        self._assert_finding(
            "github-pat.txt",
            "github-token",
            f"token_{gh_sample_b}",
            forbidden_output=gh_sample_b,
        )

        slack_sample_a = "xoxb-" + ("1" * 12) + "-" + ("2" * 13) + "-" + ("E" * 24)
        self._assert_finding("slack-bot.txt", "slack-token", slack_sample_a)
        self._assert_finding(
            "slack-prefixed.txt",
            "slack-token",
            f"bot_{slack_sample_a}",
            forbidden_output=slack_sample_a,
        )

        slack_sample_b = "xoxp-" + ("1" * 12) + "-" + ("F" * 24)
        self._assert_finding("slack-user.txt", "slack-token", slack_sample_b)

        slack_sample_c = "xapp-1-" + ("A" * 11) + "-" + ("3" * 13) + "-" + ("G" * 24)
        self._assert_finding("slack-app.txt", "slack-token", slack_sample_c)

        slack_url_sample = (
            "https://hooks."
            + "slack.com/services/"
            + "T"
            + ("1" * 10)
            + "/"
            + "B"
            + ("2" * 10)
            + "/"
            + ("H" * 24)
        )
        self._assert_finding("slack-webhook.txt", "slack-webhook-url", slack_url_sample)

        encoded_sample = base64.b64encode(b"service-user:synthetic-pass").decode("ascii")
        self._assert_finding(
            "basic-auth.json",
            "basic-auth-credential",
            '{"Authorization": "Ba' + "sic " + encoded_sample + '"}',
            forbidden_output=encoded_sample,
        )
        self._assert_finding(
            "http-auth.env",
            "basic-auth-credential",
            "HTTP_AUTHORIZATION=Ba" + "sic " + encoded_sample,
            forbidden_output=encoded_sample,
        )

        encoded_pad_sample = base64.b64encode(b"ops:secret!").decode("ascii")
        encoded_left_sample = base64.b64encode(b"tok1:").decode("ascii")
        encoded_right_sample = base64.b64encode(b":pass").decode("ascii")
        encoded_short_sample = base64.b64encode(b"ab:cd").decode("ascii")
        for name, case_payload, forbidden_text in (
            (
                "basic-after-prose.txt",
                f"Authorization: Basic auth, Authorization: Basic {encoded_pad_sample}",
                encoded_pad_sample,
            ),
            (
                "basic-comment-newline.txt",
                f"# Authorization: Basic\nAuthorization: Basic {encoded_sample}",
                encoded_sample,
            ),
            (
                "basic-env-newline.env",
                f"HTTP_AUTHORIZATION=Basic\nAUTHORIZATION=Basic {encoded_sample}",
                encoded_sample,
            ),
            (
                "basic-repeated-line.txt",
                f"Authorization: Basic Authorization: Basic {encoded_sample}",
                encoded_sample,
            ),
            (
                "basic-user-only.txt",
                f"Authorization: Basic {encoded_left_sample}",
                encoded_left_sample,
            ),
            (
                "basic-pass-only.txt",
                f"Authorization: Basic {encoded_right_sample}",
                encoded_right_sample,
            ),
            (
                "basic-short-pair.txt",
                f"Authorization: Basic {encoded_short_sample}",
                encoded_short_sample,
            ),
        ):
            self._assert_finding(
                name,
                "basic-auth-credential",
                case_payload,
                forbidden_output=forbidden_text,
            )

        nuget_attr_name = "ClearText" + "Password"
        nuget_attr_value = "E" * 24
        for name, case_payload, forbidden_text in (
            (
                "nuget.xml",
                f'<add key="{nuget_attr_name}" value="{nuget_attr_value}" />',
                nuget_attr_value,
            ),
            (
                "nuget-gt-key-first.xml",
                f'<add key="{nuget_attr_name}" value="secret>123" />',
                "secret>123",
            ),
            (
                "nuget-gt-value-first.xml",
                f'<add value="secret>123" key="{nuget_attr_name}" />',
                "secret>123",
            ),
            (
                "nuget-leading-single-quote.xml",
                f'<add key="{nuget_attr_name}" value="\'secret123" />',
                "secret123",
            ),
            (
                "nuget-leading-double-quote.xml",
                f"<add key='{nuget_attr_name}' value='\"secret123' />",
                "secret123",
            ),
            (
                "nuget-redacted-prefix-alt-quote.xml",
                f'<add key="{nuget_attr_name}" value="redacted\'secret123" />',
                "secret123",
            ),
            (
                "nuget-var-prefix-alt-quote.xml",
                f'<add key="{nuget_attr_name}" value="%VAR%\'secret123" />',
                "secret123",
            ),
            (
                "nuget-single-quoted-redacted-prefix.xml",
                f"<add key='{nuget_attr_name}' value='redacted\"secret123' />",
                "secret123",
            ),
            (
                "nuget-single-quoted-var-prefix.xml",
                f"<add key='{nuget_attr_name}' value='%VAR%\"secret123' />",
                "secret123",
            ),
            (
                "nuget-trailing-backslash.xml",
                f'<add key="{nuget_attr_name}" value="secret123\\" />',
                "secret123",
            ),
            (
                "nuget-escaped-json.json",
                f'{{"xml": "<add key=\\"{nuget_attr_name}\\" value=\\"secret>123\\" />"}}',
                "secret>123",
            ),
            (
                "nuget-escaped-single-quote.py",
                f"xml = '<add key=\\'{nuget_attr_name}\\' value=\\'\"secret123\\' />'",
                "secret123",
            ),
            (
                "nuget-multiline-extra-attr.xml",
                f'<add note="a>b"\n  key="{nuget_attr_name}"\n  value="secret123"\n/>',
                "secret123",
            ),
            (
                "nuget-nested-in-attr.xml",
                f'<add note=\'<add key="{nuget_attr_name}" value="realSecret123" />\' />',
                "realSecret123",
            ),
        ):
            self._assert_finding(
                name,
                "nuget-cleartext-password",
                case_payload,
                forbidden_output=forbidden_text,
            )

        pem_header_a = "-----BE" + "GIN PRIVATE KEY-----"
        self._assert_finding("private-key.pem", "private-key-block", pem_header_a)

        pem_header_b = "-----BE" + "GIN OPENSSH PRIVATE KEY-----"
        self._assert_finding("openssh-key.pem", "private-key-block", pem_header_b)

    def test_redacts_secret_and_sanitizes_control_chars_in_paths(self) -> None:
        sample_suffix = "SECRETTOKEN" + ("9" * 13)
        slack_sample = "xoxb-" + ("1" * 12) + "-" + ("2" * 13) + "-" + sample_suffix
        self._assert_finding(
            f"{slack_sample}_bak.txt",
            "slack-token",
            "safe content",
            expected_path="[redacted]_bak.txt",
            forbidden_output=sample_suffix,
        )

        long_suffix = "TAIL" + ("Z" * 260)
        long_sample = "xoxb-" + ("1" * 12) + "-" + long_suffix
        self._assert_finding(
            "long-slack.txt",
            "slack-token",
            long_sample,
            forbidden_output=long_suffix,
        )

        aws_id_sample = "AKIA" + ("Q" * 16)
        self._assert_finding(
            f"key_{aws_id_sample}_prod.txt",
            "aws-access-key-id",
            "safe content",
            expected_path="key_[redacted]_prod.txt",
            forbidden_output=aws_id_sample,
        )

        aws_value_sample = "C" * 39 + "+"
        self._assert_finding(
            f"PROD_AWS_SECRET_ACCESS_KEY={aws_value_sample}_bak.txt",
            "aws-secret-key-assignment",
            "safe content",
            expected_path="PROD_[redacted]_bak.txt",
            forbidden_output=aws_value_sample,
        )

        gh_sample = "ghp_" + ("R" * 36)
        self._assert_finding(
            f"token_{gh_sample}_bak.txt",
            "github-token",
            "safe content",
            expected_path="token_[redacted]_bak.txt",
            forbidden_output=gh_sample,
        )

        encoded_sample = base64.b64encode(b"ops-user:secret-pass").decode("ascii")
        self._assert_finding(
            f"HTTP_AUTHORIZATION=Basic {encoded_sample}_bak.txt",
            "basic-auth-credential",
            "safe content",
            expected_path="HTTP_[redacted]_bak.txt",
            forbidden_output=encoded_sample,
        )

        repeated_case_name = f"Authorization=Basic Authorization=Basic {encoded_sample}.txt"
        repeated_case_file = self.repo / repeated_case_name
        repeated_case_file.write_text("safe content", encoding="utf-8")
        self._git("add", repeated_case_name)
        try:
            repeated_result = self._run_scanner()
            self.assertEqual(repeated_result.returncode, 1)
            self.assertEqual(
                repeated_result.stdout.strip(),
                "basic-auth-credential Authorization?Basic?[redacted].txt",
            )
            self.assertEqual(repeated_result.stderr, "")
            self.assertNotIn(encoded_sample, repeated_result.stdout)
            self.assertNotIn(encoded_sample, repeated_result.stderr)

            repeated_case_file.unlink()
            repeated_error = self._run_scanner()
            self.assertEqual(repeated_error.returncode, 2)
            self.assertEqual(
                repeated_error.stdout.strip(),
                "scanner-error Authorization?Basic?[redacted].txt",
            )
            self.assertEqual(repeated_error.stderr, "")
            self.assertNotIn(encoded_sample, repeated_error.stdout)
            self.assertNotIn(encoded_sample, repeated_error.stderr)
        finally:
            self._git("rm", "--quiet", "--force", "--cached", repeated_case_name)
            if repeated_case_file.exists():
                repeated_case_file.unlink()

        unsafe_name = f"unsafe\t-{slack_sample}.txt"
        self._assert_finding(
            unsafe_name,
            "slack-token",
            "safe content",
            expected_path="unsafe?-[redacted].txt",
            forbidden_output=sample_suffix,
        )

        nuget_attr_name = "ClearText" + "Password"
        nuget_tail = "123tail"
        nuget_attr_value = f"secret>{nuget_tail}"
        self._assert_finding(
            f'nuget_<add key="{nuget_attr_name}" value="{nuget_attr_value}">_bak.xml',
            "nuget-cleartext-password",
            "safe content",
            expected_path="nuget_[redacted]_bak.xml",
            forbidden_output=nuget_tail,
        )

        nested_nuget_name = f'<add note=\'<add key="{nuget_attr_name}" value="{nuget_attr_value}">\' >.xml'
        nested_nuget_file = self.repo / nested_nuget_name
        nested_nuget_file.write_text("safe content", encoding="utf-8")
        self._git("add", nested_nuget_name)
        try:
            nested_result = self._run_scanner()
            self.assertEqual(nested_result.returncode, 1)
            self.assertEqual(
                nested_result.stdout.strip(),
                "nuget-cleartext-password ?add?note??[redacted]???.xml",
            )
            self.assertEqual(nested_result.stderr, "")
            self.assertNotIn("secret", nested_result.stdout)
            self.assertNotIn(nuget_tail, nested_result.stdout)
            self.assertNotIn(nuget_tail, nested_result.stderr)

            nested_nuget_file.unlink()
            nested_error = self._run_scanner()
            self.assertEqual(nested_error.returncode, 2)
            self.assertEqual(
                nested_error.stdout.strip(),
                "scanner-error ?add?note??[redacted]???.xml",
            )
            self.assertEqual(nested_error.stderr, "")
            self.assertNotIn("secret", nested_error.stdout)
            self.assertNotIn(nuget_tail, nested_error.stdout)
            self.assertNotIn(nuget_tail, nested_error.stderr)
        finally:
            self._git("rm", "--quiet", "--force", "--cached", nested_nuget_name)
            if nested_nuget_file.exists():
                nested_nuget_file.unlink()

        self_closing_dir = self.repo / f'<add key="{nuget_attr_name}" value="{nuget_attr_value}" '
        self_closing_dir.mkdir()
        self_closing_rel = f"{self_closing_dir.name}/>_self.xml"
        (self.repo / self_closing_rel).write_text("safe content", encoding="utf-8")
        self._git("add", self_closing_rel)
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout.strip(), "nuget-cleartext-password [redacted]_self.xml")
            self.assertEqual(result.stderr, "")
            self.assertNotIn("secret", result.stdout)
            self.assertNotIn(nuget_tail, result.stdout)
        finally:
            self._git("rm", "--quiet", "--force", self_closing_rel)
            if self_closing_dir.exists():
                shutil.rmtree(self_closing_dir)

        overlap_prefix = "abcd"
        overlap_mid = "AKIA" + ("P" * 16)
        overlap_suffix = "efghijklmnopqr"
        overlap_name = f"AWS_SECRET_ACCESS_KEY={overlap_prefix}+{overlap_mid}+{overlap_suffix}.txt"
        overlap_file = self.repo / overlap_name
        overlap_file.write_text("safe content", encoding="utf-8")
        self._git("add", overlap_name)
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 1)
            self.assertEqual(
                result.stdout.strip().splitlines(),
                [
                    "aws-access-key-id [redacted].txt",
                    "aws-secret-key-assignment [redacted].txt",
                ],
            )
            self.assertEqual(result.stderr, "")
            for hidden_part in (overlap_prefix, overlap_mid, overlap_suffix):
                self.assertNotIn(hidden_part, result.stdout)
                self.assertNotIn(hidden_part, result.stderr)

            overlap_file.unlink()
            error_result = self._run_scanner()
            self.assertEqual(error_result.returncode, 2)
            self.assertEqual(error_result.stdout.strip(), "scanner-error [redacted].txt")
            for hidden_part in (overlap_prefix, overlap_mid, overlap_suffix):
                self.assertNotIn(hidden_part, error_result.stdout)
                self.assertNotIn(hidden_part, error_result.stderr)
        finally:
            self._git("rm", "--quiet", "--force", "--cached", overlap_name)
            if overlap_file.exists():
                overlap_file.unlink()

        dir_value_a = "D" * 39 + "+"
        dir_case_a_rel = f"AWS_SECRET_ACCESS_KEY={dir_value_a}/file.txt"
        self._assert_finding(
            dir_case_a_rel,
            "aws-secret-key-assignment",
            "safe content",
            expected_path="[redacted]/file.txt",
            forbidden_output=dir_value_a,
        )

        dir_value_b = base64.b64encode(b"service-user:synthetic-pass").decode("ascii")
        dir_case_b_rel = f"Authorization=Basic {dir_value_b}/file.txt"
        self._assert_finding(
            dir_case_b_rel,
            "basic-auth-credential",
            "safe content",
            expected_path="[redacted]/file.txt",
            forbidden_output=dir_value_b,
        )

        slash_encoded_value = base64.b64encode(b"user??:synthetic-pass").decode("ascii")
        self.assertIn("/", slash_encoded_value)
        slash_case_rel = f"Authorization=Basic {slash_encoded_value}/file.txt"
        slash_case_target = self.repo / slash_case_rel
        slash_case_target.parent.mkdir(parents=True, exist_ok=True)
        slash_case_target.write_text("safe content", encoding="utf-8")
        self._git("add", slash_case_rel)
        try:
            slash_result = self._run_scanner()
            self.assertEqual(slash_result.returncode, 1)
            self.assertEqual(
                slash_result.stdout.strip(),
                "basic-auth-credential [redacted]/file.txt",
            )
            self.assertEqual(slash_result.stderr, "")
            for hidden_part in slash_encoded_value.split("/"):
                self.assertNotIn(hidden_part, slash_result.stdout)
                self.assertNotIn(hidden_part, slash_result.stderr)
        finally:
            self._git("rm", "--quiet", "--force", slash_case_rel)
            top_dir = self.repo / f"Authorization=Basic {slash_encoded_value.split('/')[0]}"
            if top_dir.exists():
                shutil.rmtree(top_dir)

        for fixture_dir_name, forbidden_text in (
            (f"AWS_SECRET_ACCESS_KEY={dir_value_a}", dir_value_a),
            (f"Authorization=Basic {dir_value_b}", dir_value_b),
        ):
            missing_in_fixture_dir = self.repo / fixture_dir_name / "file.txt"
            missing_in_fixture_dir.parent.mkdir(parents=True, exist_ok=True)
            missing_in_fixture_dir.write_text("temporary", encoding="utf-8")
            rel_path = f"{fixture_dir_name}/file.txt"
            self._git("add", rel_path)
            missing_in_fixture_dir.unlink()
            try:
                error_result = self._run_scanner()
                self.assertEqual(error_result.returncode, 2)
                self.assertEqual(error_result.stdout.strip(), "scanner-error [redacted]/file.txt")
                self.assertNotIn(forbidden_text, error_result.stdout)
                self.assertNotIn(forbidden_text, error_result.stderr)
            finally:
                self._git("rm", "--quiet", "--cached", rel_path)
                if missing_in_fixture_dir.parent.exists():
                    shutil.rmtree(missing_in_fixture_dir.parent)

    def test_scans_symlink_targets_and_binary_files(self) -> None:
        google_sample = "AIza" + ("K" * 35)
        link = self.repo / "secret-link"
        os.symlink(f"target-{google_sample}", link)
        self._git("add", "secret-link")
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout.strip(), "google-api-key secret-link")
            self.assertNotIn(google_sample, result.stdout)
        finally:
            self._git("rm", "--quiet", "--force", "secret-link")

        dir_value_a = "D" * 39 + "+"
        dir_value_b = base64.b64encode(b"service-user:synthetic-pass").decode("ascii")
        for link_name, link_target, expected_rule, forbidden_text in (
            (
                "aws-dir-link",
                f"AWS_SECRET_ACCESS_KEY={dir_value_a}/file.txt",
                "aws-secret-key-assignment",
                dir_value_a,
            ),
            (
                "basic-dir-link",
                f"Authorization=Basic {dir_value_b}/file.txt",
                "basic-auth-credential",
                dir_value_b,
            ),
            (
                "basic-repeated-link",
                f"Authorization=Basic Authorization=Basic {dir_value_b}",
                "basic-auth-credential",
                dir_value_b,
            ),
        ):
            symlink_path = self.repo / link_name
            os.symlink(link_target, symlink_path)
            self._git("add", link_name)
            try:
                result = self._run_scanner()
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout.strip(), f"{expected_rule} {link_name}")
                self.assertNotIn(forbidden_text, result.stdout)
                self.assertNotIn(forbidden_text, result.stderr)
            finally:
                self._git("rm", "--quiet", "--force", link_name)

        self._assert_finding(
            "binary.dat",
            "google-api-key",
            b"\x00" + google_sample.encode("ascii"),
            forbidden_output=google_sample,
        )

    def test_safe_placeholders_and_prose_pass(self) -> None:
        non_pair_b64 = base64.b64encode(b"not-a-user-pass-pair").decode("ascii")
        bare_colon_b64 = base64.b64encode(b":").decode("ascii")
        control_char_b64 = base64.b64encode(b"service-user:synthetic\x00pass").decode("ascii")
        short_left_b64 = base64.b64encode(b"abc:").decode("ascii")
        short_right_b64 = base64.b64encode(b":abc").decode("ascii")
        canonical_pair_b64 = base64.b64encode(b"user:" + b"password").decode("ascii")
        non_canonical_b64 = canonical_pair_b64[:-3] + "B=="
        self.assertNotEqual(
            base64.b64encode(base64.b64decode(non_canonical_b64)).decode("ascii"),
            non_canonical_b64,
        )
        placeholder_file = self.repo / "safe-placeholders.txt"
        placeholder_file.write_text(
            "\n".join(
                [
                    "SQL_SERVER=${SQL_SERVER}",
                    '<add key="ClearTextPassword" value="%NUGET_API_KEY%" />',
                    '<add key="ClearTextPassword" value=" %NUGET_API_KEY% " />',
                    "<add key='ClearTextPassword' value='redacted' />",
                    '<add value="[redacted]" key="ClearTextPassword" />',
                    r'{"xml": "<add key=\"ClearTextPassword\" value=\"${NUGET_TOKEN}\" />"}',
                    '<add key="ClearTextPassword" value="" />',
                    '<add key="ClearTextPassword" value="   " />',
                    '<add key="Username" value="secret>123" />',
                    '<add other-key="ClearTextPassword" value="secret>123" />',
                    "Authorization: Basic auth is configured at runtime.",
                    "Authorization: Basic authentication is configured at runtime.",
                    "Authorization: Basic redacted",
                    "Authorization: Basic REDACTED",
                    "Authorization: Basic Only (no bearer token)",
                    "Authorization: Basic " + ("G" * 24),
                    "Authorization: Basic ab=c",
                    f"Authorization: Basic {non_pair_b64}",
                    f"Authorization: Basic {bare_colon_b64}",
                    f"Authorization: Basic {control_char_b64}",
                    f"Authorization: Basic {short_left_b64}",
                    f"Authorization: Basic {short_right_b64}",
                    f"Authorization: Basic {non_canonical_b64}",
                    "[redacted credential]",
                ]
            )
            + "\n",
            encoding="utf-8",
        )
        self._git("add", "safe-placeholders.txt")
        result = self._run_scanner()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "No tracked secret patterns found.")

    def test_ignores_untracked_files(self) -> None:
        untracked_sample = "xoxb-" + ("4" * 12) + "-" + ("M" * 24)
        untracked_file = self.repo / "untracked-secret.txt"
        untracked_file.write_text(untracked_sample, encoding="utf-8")

        result = self._run_scanner()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "No tracked secret patterns found.")

    def test_scans_from_subdirectory_finds_root_level_secrets(self) -> None:
        nested_dir = self.repo / "nested" / "sub"
        nested_dir.mkdir(parents=True)
        clean_nested = nested_dir / "clean.txt"
        clean_nested.write_text("safe content", encoding="utf-8")
        root_fixture_value = "AIza" + ("S" * 35)
        root_fixture_file = self.repo / "root-secret.txt"
        root_fixture_file.write_text(root_fixture_value, encoding="utf-8")
        self._git("add", "nested/sub/clean.txt", "root-secret.txt")
        try:
            result = self._run_scanner(cwd=nested_dir)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout.strip(), "google-api-key root-secret.txt")
            self.assertEqual(result.stderr, "")
            self.assertNotIn(root_fixture_value, result.stdout)
            self.assertNotIn(root_fixture_value, result.stderr)
        finally:
            self._git("rm", "--quiet", "--force", "root-secret.txt", "nested/sub/clean.txt")

    def test_fails_closed_on_errors(self) -> None:
        missing = self.repo / "missing.txt"
        missing.write_text("temporary", encoding="utf-8")
        self._git("add", "missing.txt")
        missing.unlink()
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error missing.txt")
        finally:
            self._git("rm", "--quiet", "--cached", "missing.txt")

        missing_suffix = "MISSINGSECRET1234567890"
        missing_sample = "xoxb-" + ("1" * 12) + "-" + ("2" * 13) + "-" + missing_suffix
        missing_fixture = self.repo / f"{missing_sample}_bak.txt"
        missing_fixture.write_text("temporary", encoding="utf-8")
        self._git("add", missing_fixture.name)
        missing_fixture.unlink()
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error [redacted]_bak.txt")
            self.assertNotIn(missing_suffix, result.stdout)
        finally:
            self._git("rm", "--quiet", "--cached", missing_fixture.name)

        oversized = self.repo / "oversized.dat"
        with open(oversized, "wb") as handle:
            handle.truncate(25 * 1024 * 1024 + 1)
        self._git("add", "oversized.dat")
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error oversized.dat")
        finally:
            self._git("rm", "--quiet", "--force", "oversized.dat")

        for extra_arg in ("--help", "--unsupported", "--include-untracked", "check-tracked-secrets.py"):
            bad_arg = self._run_scanner(extra_arg)
            self.assertEqual(bad_arg.returncode, 2)
            self.assertEqual(bad_arg.stdout.strip(), "scanner-error .")

        with tempfile.TemporaryDirectory() as non_repo:
            result = self._run_scanner(cwd=Path(non_repo))
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error .")

        with tempfile.TemporaryDirectory() as empty_path:
            result = self._run_scanner(env=_isolated_git_env({"PATH": empty_path}))
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error .")

        with tempfile.TemporaryDirectory() as empty_repo_dir:
            empty_repo = Path(empty_repo_dir)
            self._init_isolated_repo(empty_repo)
            result = self._run_scanner(cwd=empty_repo)
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error .")

        nonreg_dir = self.repo / "nonreg-dir.txt"
        nonreg_dir.write_text("temporary", encoding="utf-8")
        self._git("add", "nonreg-dir.txt")
        nonreg_dir.unlink()
        nonreg_dir.mkdir()
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error nonreg-dir.txt")
        finally:
            nonreg_dir.rmdir()
            self._git("rm", "--quiet", "--cached", "nonreg-dir.txt")

        if hasattr(os, "mkfifo"):
            nonreg_fifo = self.repo / "nonreg-fifo.txt"
            nonreg_fifo.write_text("temporary", encoding="utf-8")
            self._git("add", "nonreg-fifo.txt")
            nonreg_fifo.unlink()
            os.mkfifo(nonreg_fifo)
            try:
                result = self._run_scanner(timeout=5)
                self.assertEqual(result.returncode, 2)
                self.assertEqual(result.stdout.strip(), "scanner-error nonreg-fifo.txt")
            finally:
                nonreg_fifo.unlink()
                self._git("rm", "--quiet", "--cached", "nonreg-fifo.txt")

        with tempfile.TemporaryDirectory() as traversal_parent_dir:
            traversal_parent = Path(traversal_parent_dir)
            outside_file = traversal_parent / "outside.txt"
            outside_file.write_text("safe content", encoding="utf-8")
            inner_repo = traversal_parent / "repo"
            inner_repo.mkdir()
            (inner_repo / "clean.txt").write_text("safe content", encoding="utf-8")

            clean_result = self._run_scanner_with_fake_git(inner_repo, [b"clean.txt"])
            self.assertEqual(clean_result.returncode, 0)
            self.assertEqual(clean_result.stdout.strip(), "No tracked secret patterns found.")
            self.assertEqual(clean_result.stderr, "")

            failed_ls_result = self._run_scanner_with_fake_git(
                inner_repo,
                [b"clean.txt"],
                ls_files_returncode=1,
            )
            self.assertEqual(failed_ls_result.returncode, 2)
            self.assertEqual(failed_ls_result.stdout.strip(), "scanner-error .")
            self.assertEqual(failed_ls_result.stderr, "")

            clean_crlf_result = self._run_scanner_with_fake_git(
                inner_repo,
                [b"clean.txt"],
                toplevel_output=os.fsencode(str(inner_repo)) + b"\r\n",
            )
            self.assertEqual(clean_crlf_result.returncode, 0)
            self.assertEqual(clean_crlf_result.stdout.strip(), "No tracked secret patterns found.")
            self.assertEqual(clean_crlf_result.stderr, "")

            for bad_toplevel in (
                b"",
                b"\n",
                os.fsencode(str(inner_repo / "does-not-exist")) + b"\n",
                os.fsencode(str(inner_repo)) + b"\n\n",
                os.fsencode(str(inner_repo)) + b"\r\n\r\n",
                os.fsencode(str(inner_repo)) + b"\x00extra\n",
            ):
                bad_root_result = self._run_scanner_with_fake_git(
                    inner_repo,
                    [b"clean.txt"],
                    toplevel_output=bad_toplevel,
                )
                self.assertEqual(bad_root_result.returncode, 2, f"bad_toplevel={bad_toplevel!r} stderr={bad_root_result.stderr!r}")
                self.assertEqual(bad_root_result.stdout.strip(), "scanner-error .")
                self.assertEqual(bad_root_result.stderr, "")

            toplevel_bytes = os.fsencode(str(inner_repo)) + b"\n"
            for target_name, byte_size, expected_rc, expected_out in (
                (b"growing.dat", 25 * 1024 * 1024 + 1, 2, "scanner-error growing.dat"),
                (b"exact-limit.dat", 25 * 1024 * 1024, 0, "No tracked secret patterns found."),
            ):
                ls_files_bytes = target_name + b"\0"
                target_file = inner_repo / target_name.decode("ascii")
                with open(target_file, "wb") as handle:
                    handle.truncate(byte_size)
                try:
                    with tempfile.TemporaryDirectory() as post_read_shim_dir:
                        shim_dir = Path(post_read_shim_dir)
                        helper = shim_dir / "fake_git.py"
                        helper.write_text(
                            "import sys\n"
                            f"TOPLEVEL = {toplevel_bytes!r}\n"
                            f"LS_FILES = {ls_files_bytes!r}\n"
                            "args = sys.argv[1:]\n"
                            "if args == ['rev-parse', '--show-toplevel']:\n"
                            "    sys.stdout.buffer.write(TOPLEVEL)\n"
                            "    raise SystemExit(0)\n"
                            "if args == ['ls-files', '-z']:\n"
                            "    sys.stdout.buffer.write(LS_FILES)\n"
                            "    raise SystemExit(0)\n"
                            "raise SystemExit(1)\n",
                            encoding="utf-8",
                        )
                        wrapper = shim_dir / "git"
                        wrapper.write_text(
                            "#!/bin/sh\n"
                            f"exec {shlex.quote(sys.executable)} -B {shlex.quote(str(helper))} \"$@\"\n",
                            encoding="utf-8",
                        )
                        wrapper.chmod(0o755)
                        runner_script = (
                            "import importlib.util, os, stat, sys\n"
                            f"spec = importlib.util.spec_from_file_location('scanner', {str(SCANNER_PATH)!r})\n"
                            "module = importlib.util.module_from_spec(spec)\n"
                            "sys.modules['scanner'] = module\n"
                            "spec.loader.exec_module(module)\n"
                            "real_lstat = os.lstat\n"
                            f"target = {target_name!r}\n"
                            "def stale_lstat(path, *args, **kwargs):\n"
                            "    st = real_lstat(path, *args, **kwargs)\n"
                            "    if path in (target, os.fsdecode(target)):\n"
                            "        fields = list(st)\n"
                            "        fields[stat.ST_SIZE] = 0\n"
                            "        return os.stat_result(fields)\n"
                            "    return st\n"
                            "os.lstat = stale_lstat\n"
                            "raise SystemExit(module.main([]))\n"
                        )
                        post_read_res = subprocess.run(
                            [sys.executable, "-B", "-c", runner_script],
                            cwd=inner_repo,
                            env=_isolated_git_env({"PATH": str(shim_dir)}),
                            capture_output=True,
                            text=True,
                            check=False,
                        )
                        self.assertEqual(
                            post_read_res.returncode,
                            expected_rc,
                            f"{target_name!r}: stdout={post_read_res.stdout!r} stderr={post_read_res.stderr!r}",
                        )
                        self.assertEqual(post_read_res.stdout.strip(), expected_out)
                        self.assertEqual(post_read_res.stderr, "")
                finally:
                    target_file.unlink()

            for bad_ls_payload in (
                b"clean.txt",
                b"clean.txt\0\0",
                b"\0clean.txt\0",
            ):
                bad_ls_result = self._run_scanner_with_fake_git(
                    inner_repo,
                    [],
                    ls_files_output=bad_ls_payload,
                )
                self.assertEqual(bad_ls_result.returncode, 2, f"payload={bad_ls_payload!r}")
                self.assertEqual(bad_ls_result.stdout.strip(), "scanner-error .")
                self.assertEqual(bad_ls_result.stderr, "")

            (inner_repo / "dir").mkdir()
            (inner_repo / "dir" / "clean.txt").write_text("safe content", encoding="utf-8")
            for non_canonical in (b"./clean.txt", b"dir//clean.txt", b"dir/"):
                non_canon_res = self._run_scanner_with_fake_git(inner_repo, [non_canonical])
                self.assertEqual(non_canon_res.returncode, 2, f"path={non_canonical!r}")
                self.assertEqual(non_canon_res.stdout.strip(), f"scanner-error {non_canonical.decode('ascii')}")
                self.assertEqual(non_canon_res.stderr, "")

            abs_result = self._run_scanner_with_fake_git(
                inner_repo,
                [os.fsencode(str(outside_file))],
            )
            self.assertEqual(abs_result.returncode, 2)
            self.assertTrue(abs_result.stdout.strip().startswith("scanner-error /"))
            self.assertTrue(abs_result.stdout.strip().endswith("/outside.txt"))

            dotdot_result = self._run_scanner_with_fake_git(
                inner_repo,
                [b"../outside.txt"],
            )
            self.assertEqual(dotdot_result.returncode, 2)
            self.assertEqual(dotdot_result.stdout.strip(), "scanner-error ../outside.txt")

            traversal_sample = "W" * 39 + "+"
            traversal_result = self._run_scanner_with_fake_git(
                inner_repo,
                [f"../AWS_SECRET_ACCESS_KEY={traversal_sample}/outside.txt".encode("ascii")],
            )
            self.assertEqual(traversal_result.returncode, 2)
            self.assertEqual(
                traversal_result.stdout.strip(),
                "scanner-error ../[redacted]/outside.txt",
            )
            self.assertNotIn(traversal_sample, traversal_result.stdout)
            self.assertNotIn(traversal_sample, traversal_result.stderr)

        if os.geteuid() != 0:
            unreadable = self.repo / "unreadable.txt"
            unreadable.write_text("temporary", encoding="utf-8")
            self._git("add", "unreadable.txt")
            unreadable.chmod(0)
            try:
                result = self._run_scanner()
                self.assertEqual(result.returncode, 2)
                self.assertEqual(result.stdout.strip(), "scanner-error unreadable.txt")
            finally:
                unreadable.chmod(stat.S_IRUSR | stat.S_IWUSR)
                self._git("rm", "--quiet", "--force", "unreadable.txt")

    def test_repo_gitignore_ignores_local_env_and_mcp_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            isolated_repo = Path(tmpdir)
            self._init_isolated_repo(isolated_repo)
            shutil.copy2(REPO_ROOT / ".gitignore", isolated_repo / ".gitignore")
            nested_gitignore = REPO_ROOT / "example" / "livedocs-client" / ".gitignore"
            target_nested_gitignore = isolated_repo / "example" / "livedocs-client" / ".gitignore"
            target_nested_gitignore.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(nested_gitignore, target_nested_gitignore)

            for ignored in (
                ".env",
                "nested/.env",
                ".env.local",
                ".env.production",
                "nested/.env.secret",
                "example/livedocs-client/.env",
                "example/livedocs-client/.env.local",
                "example/livedocs-client/.env.production",
                ".mcp.json",
                ".mcp.local.json",
                "nested/.mcp.json",
                "nested/.mcp.local.json",
                "example/livedocs-client/.mcp.json",
            ):
                result = self._git(
                    "check-ignore",
                    "--no-index",
                    ignored,
                    cwd=isolated_repo,
                    check=False,
                )
                self.assertEqual(
                    result.returncode,
                    0,
                    f"Expected {ignored} to be ignored by .gitignore",
                )

            for allowed in (
                ".env.example",
                "nested/.env.example",
                "example/livedocs-client/.env.example",
                "RxDBDotNet.sln",
                "Directory.Build.props",
                "README.md",
                "CONTRIBUTING.md",
                "SECURITY.md",
                "CODE_OF_CONDUCT.md",
                ".github/workflows/ci.yml",
                ".github/workflows/release.yml",
                ".github/dependabot.yml",
                "src/RxDBDotNet/RxDBDotNet.csproj",
                "src/RxDBDotNet/packages.lock.json",
                "example/livedocs-client/package.json",
                "example/livedocs-client/package-lock.json",
                "example/livedocs-client/next.config.js",
                "scripts/check-nuget-lockfiles.py",
                "scripts/test_check_nuget_lockfiles.py",
                "scripts/check-tracked-secrets.py",
                "scripts/test_check_tracked_secrets.py",
                "tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj",
            ):
                result = self._git(
                    "check-ignore",
                    "--no-index",
                    allowed,
                    cwd=isolated_repo,
                    check=False,
                )
                self.assertEqual(
                    result.returncode,
                    1,
                    f"Expected {allowed} to remain unignored by .gitignore",
                )


if __name__ == "__main__":
    unittest.main()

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
        ls_files_returncode: int = 0,
    ) -> subprocess.CompletedProcess[str]:
        raw_toplevel = (
            os.fsencode(str(repo_root)) + b"\n"
            if toplevel_output is None
            else toplevel_output
        )
        with tempfile.TemporaryDirectory() as shim_dir_name:
            shim_dir = Path(shim_dir_name)
            helper = shim_dir / "fake_git.py"
            helper.write_text(
                "import sys\n"
                f"TOPLEVEL = {raw_toplevel!r}\n"
                f"PATHS = {tracked_paths!r}\n"
                f"LS_FILES_RC = {ls_files_returncode!r}\n"
                "args = sys.argv[1:]\n"
                "if args == ['rev-parse', '--show-toplevel']:\n"
                "    sys.stdout.buffer.write(TOPLEVEL)\n"
                "    raise SystemExit(0)\n"
                "if args == ['ls-files', '-z']:\n"
                "    if PATHS:\n"
                "        sys.stdout.buffer.write(b'\\0'.join(PATHS) + b'\\0')\n"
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
            secret_probe = (
                forbidden_output
                if forbidden_output is not None
                else (payload if isinstance(payload, str) else "")
            )
            if secret_probe:
                self.assertNotIn(secret_probe, result.stdout)
                self.assertNotIn(secret_probe, result.stderr)
        finally:
            self._git("rm", "--quiet", "--force", filename)

    def test_clean_repo_passes(self) -> None:
        result = self._run_scanner()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "No tracked secret patterns found.")

    def test_detects_all_secret_classes_without_disclosure(self) -> None:
        google_key = "AIza" + ("A" * 35)
        self._assert_finding("google.txt", "google-api-key", google_key)

        aws_key_id = "AKIA" + ("B" * 16)
        self._assert_finding("aws-id.txt", "aws-access-key-id", aws_key_id)

        aws_temp_id = "ASIA" + ("B" * 16)
        self._assert_finding("aws-temp-id.txt", "aws-access-key-id", aws_temp_id)

        aws_secret = "C" * 39 + "+"
        for name, assignment in (
            ("aws-secret.env", f"AWS_SECRET_ACCESS_KEY={aws_secret}"),
            ("aws-prefixed.env", f"PROD_AWS_SECRET_ACCESS_KEY={aws_secret}"),
            ("tf-aws.env", f"TF_VAR_aws_secret_access_key={aws_secret}"),
            ("my-secret.env", f"MY_SecretAccessKey={aws_secret}"),
            ("indexed-secret.env", f"SecretAccessKey_1={aws_secret}"),
        ):
            self._assert_finding(
                name,
                "aws-secret-key-assignment",
                assignment,
                forbidden_output=aws_secret,
            )

        gh_token = "ghp_" + ("D" * 36)
        self._assert_finding("github.txt", "github-token", gh_token)
        gh_pat = "github_pat_" + ("D" * 42)
        self._assert_finding(
            "github-pat.txt",
            "github-token",
            f"token_{gh_pat}",
            forbidden_output=gh_pat,
        )

        slack_bot = "xoxb-" + ("1" * 12) + "-" + ("2" * 13) + "-" + ("E" * 24)
        self._assert_finding("slack-bot.txt", "slack-token", slack_bot)
        self._assert_finding(
            "slack-prefixed.txt",
            "slack-token",
            f"bot_{slack_bot}",
            forbidden_output=slack_bot,
        )

        slack_user = "xoxp-" + ("1" * 12) + "-" + ("F" * 24)
        self._assert_finding("slack-user.txt", "slack-token", slack_user)

        slack_app = "xapp-1-" + ("A" * 11) + "-" + ("3" * 13) + "-" + ("G" * 24)
        self._assert_finding("slack-app.txt", "slack-token", slack_app)

        slack_webhook = (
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
        self._assert_finding("slack-webhook.txt", "slack-webhook-url", slack_webhook)

        basic_value = base64.b64encode(b"service-user:synthetic-pass").decode("ascii")
        self._assert_finding(
            "basic-auth.json",
            "basic-auth-credential",
            '{"Authorization": "Ba' + "sic " + basic_value + '"}',
            forbidden_output=basic_value,
        )
        self._assert_finding(
            "http-auth.env",
            "basic-auth-credential",
            "HTTP_AUTHORIZATION=Ba" + "sic " + basic_value,
            forbidden_output=basic_value,
        )

        single_pad_basic = base64.b64encode(b"ops:secret!").decode("ascii")
        single_user_basic = base64.b64encode(b"tok1:").decode("ascii")
        single_pass_basic = base64.b64encode(b":pass").decode("ascii")
        short_pair_basic = base64.b64encode(b"ab:cd").decode("ascii")
        for name, basic_payload, secret_probe in (
            (
                "basic-after-prose.txt",
                f"Authorization: Basic auth, Authorization: Basic {single_pad_basic}",
                single_pad_basic,
            ),
            (
                "basic-comment-newline.txt",
                f"# Authorization: Basic\nAuthorization: Basic {basic_value}",
                basic_value,
            ),
            (
                "basic-env-newline.env",
                f"HTTP_AUTHORIZATION=Basic\nAUTHORIZATION=Basic {basic_value}",
                basic_value,
            ),
            (
                "basic-repeated-line.txt",
                f"Authorization: Basic Authorization: Basic {basic_value}",
                basic_value,
            ),
            (
                "basic-user-only.txt",
                f"Authorization: Basic {single_user_basic}",
                single_user_basic,
            ),
            (
                "basic-pass-only.txt",
                f"Authorization: Basic {single_pass_basic}",
                single_pass_basic,
            ),
            (
                "basic-short-pair.txt",
                f"Authorization: Basic {short_pair_basic}",
                short_pair_basic,
            ),
        ):
            self._assert_finding(
                name,
                "basic-auth-credential",
                basic_payload,
                forbidden_output=secret_probe,
            )

        nuget_key = "ClearText" + "Password"
        nuget_value = "E" * 24
        for name, nuget_payload, secret_probe in (
            (
                "nuget.xml",
                f'<add key="{nuget_key}" value="{nuget_value}" />',
                nuget_value,
            ),
            (
                "nuget-gt-key-first.xml",
                f'<add key="{nuget_key}" value="secret>123" />',
                "secret>123",
            ),
            (
                "nuget-gt-value-first.xml",
                f'<add value="secret>123" key="{nuget_key}" />',
                "secret>123",
            ),
            (
                "nuget-leading-single-quote.xml",
                f'<add key="{nuget_key}" value="\'secret123" />',
                "secret123",
            ),
            (
                "nuget-leading-double-quote.xml",
                f"<add key='{nuget_key}' value='\"secret123' />",
                "secret123",
            ),
            (
                "nuget-redacted-prefix-alt-quote.xml",
                f'<add key="{nuget_key}" value="redacted\'secret123" />',
                "secret123",
            ),
            (
                "nuget-var-prefix-alt-quote.xml",
                f'<add key="{nuget_key}" value="%VAR%\'secret123" />',
                "secret123",
            ),
            (
                "nuget-single-quoted-redacted-prefix.xml",
                f"<add key='{nuget_key}' value='redacted\"secret123' />",
                "secret123",
            ),
            (
                "nuget-single-quoted-var-prefix.xml",
                f"<add key='{nuget_key}' value='%VAR%\"secret123' />",
                "secret123",
            ),
            (
                "nuget-trailing-backslash.xml",
                f'<add key="{nuget_key}" value="secret123\\" />',
                "secret123",
            ),
            (
                "nuget-escaped-json.json",
                f'{{"xml": "<add key=\\"{nuget_key}\\" value=\\"secret>123\\" />"}}',
                "secret>123",
            ),
            (
                "nuget-escaped-single-quote.py",
                f"xml = '<add key=\\'{nuget_key}\\' value=\\'\"secret123\\' />'",
                "secret123",
            ),
            (
                "nuget-multiline-extra-attr.xml",
                f'<add note="a>b"\n  key="{nuget_key}"\n  value="secret123"\n/>',
                "secret123",
            ),
            (
                "nuget-nested-in-attr.xml",
                f'<add note=\'<add key="{nuget_key}" value="realSecret123" />\' />',
                "realSecret123",
            ),
        ):
            self._assert_finding(
                name,
                "nuget-cleartext-password",
                nuget_payload,
                forbidden_output=secret_probe,
            )

        private_key = "-----BE" + "GIN PRIVATE KEY-----"
        self._assert_finding("private-key.pem", "private-key-block", private_key)

        openssh_key = "-----BE" + "GIN OPENSSH PRIVATE KEY-----"
        self._assert_finding("openssh-key.pem", "private-key-block", openssh_key)

    def test_redacts_secret_and_sanitizes_control_chars_in_paths(self) -> None:
        slack_suffix = "SECRETTOKEN" + ("9" * 13)
        slack_bot = "xoxb-" + ("1" * 12) + "-" + ("2" * 13) + "-" + slack_suffix
        self._assert_finding(
            f"{slack_bot}_bak.txt",
            "slack-token",
            "safe content",
            expected_path="[redacted]_bak.txt",
            forbidden_output=slack_suffix,
        )

        long_suffix = "TAIL" + ("Z" * 260)
        long_slack = "xoxb-" + ("1" * 12) + "-" + long_suffix
        self._assert_finding(
            "long-slack.txt",
            "slack-token",
            long_slack,
            forbidden_output=long_suffix,
        )

        aws_key_id = "AKIA" + ("Q" * 16)
        self._assert_finding(
            f"key_{aws_key_id}_prod.txt",
            "aws-access-key-id",
            "safe content",
            expected_path="key_[redacted]_prod.txt",
            forbidden_output=aws_key_id,
        )

        aws_secret = "C" * 39 + "+"
        self._assert_finding(
            f"PROD_AWS_SECRET_ACCESS_KEY={aws_secret}_bak.txt",
            "aws-secret-key-assignment",
            "safe content",
            expected_path="PROD_[redacted]_bak.txt",
            forbidden_output=aws_secret,
        )

        gh_token = "ghp_" + ("R" * 36)
        self._assert_finding(
            f"token_{gh_token}_bak.txt",
            "github-token",
            "safe content",
            expected_path="token_[redacted]_bak.txt",
            forbidden_output=gh_token,
        )

        padded_basic = base64.b64encode(b"ops-user:secret-pass").decode("ascii")
        self._assert_finding(
            f"HTTP_AUTHORIZATION=Basic {padded_basic}_bak.txt",
            "basic-auth-credential",
            "safe content",
            expected_path="HTTP_[redacted]_bak.txt",
            forbidden_output=padded_basic,
        )

        repeated_basic_name = f"Authorization=Basic Authorization=Basic {padded_basic}.txt"
        repeated_basic_file = self.repo / repeated_basic_name
        repeated_basic_file.write_text("safe content", encoding="utf-8")
        self._git("add", repeated_basic_name)
        try:
            repeated_result = self._run_scanner()
            self.assertEqual(repeated_result.returncode, 1)
            self.assertEqual(
                repeated_result.stdout.strip(),
                "basic-auth-credential Authorization?Basic?[redacted].txt",
            )
            self.assertEqual(repeated_result.stderr, "")
            self.assertNotIn(padded_basic, repeated_result.stdout)
            self.assertNotIn(padded_basic, repeated_result.stderr)

            repeated_basic_file.unlink()
            repeated_error = self._run_scanner()
            self.assertEqual(repeated_error.returncode, 2)
            self.assertEqual(
                repeated_error.stdout.strip(),
                "scanner-error Authorization?Basic?[redacted].txt",
            )
            self.assertEqual(repeated_error.stderr, "")
            self.assertNotIn(padded_basic, repeated_error.stdout)
            self.assertNotIn(padded_basic, repeated_error.stderr)
        finally:
            self._git("rm", "--quiet", "--force", "--cached", repeated_basic_name)
            if repeated_basic_file.exists():
                repeated_basic_file.unlink()

        unsafe_name = f"unsafe\t-{slack_bot}.txt"
        self._assert_finding(
            unsafe_name,
            "slack-token",
            "safe content",
            expected_path="unsafe?-[redacted].txt",
            forbidden_output=slack_suffix,
        )

        nuget_key = "ClearText" + "Password"
        nuget_tail = "123tail"
        nuget_secret = f"secret>{nuget_tail}"
        self._assert_finding(
            f'nuget_<add key="{nuget_key}" value="{nuget_secret}">_bak.xml',
            "nuget-cleartext-password",
            "safe content",
            expected_path="nuget_[redacted]_bak.xml",
            forbidden_output=nuget_tail,
        )

        nested_nuget_name = f'<add note=\'<add key="{nuget_key}" value="{nuget_secret}">\' >.xml'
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

        self_closing_dir = self.repo / f'<add key="{nuget_key}" value="{nuget_secret}" '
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
        overlap_key_id = "AKIA" + ("P" * 16)
        overlap_suffix = "efghijklmnopqr"
        overlap_name = f"AWS_SECRET_ACCESS_KEY={overlap_prefix}+{overlap_key_id}+{overlap_suffix}.txt"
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
            for secret_part in (overlap_prefix, overlap_key_id, overlap_suffix):
                self.assertNotIn(secret_part, result.stdout)
                self.assertNotIn(secret_part, result.stderr)

            overlap_file.unlink()
            error_result = self._run_scanner()
            self.assertEqual(error_result.returncode, 2)
            self.assertEqual(error_result.stdout.strip(), "scanner-error [redacted].txt")
            for secret_part in (overlap_prefix, overlap_key_id, overlap_suffix):
                self.assertNotIn(secret_part, error_result.stdout)
                self.assertNotIn(secret_part, error_result.stderr)
        finally:
            self._git("rm", "--quiet", "--force", "--cached", overlap_name)
            if overlap_file.exists():
                overlap_file.unlink()

        dir_aws_secret = "D" * 39 + "+"
        dir_aws_rel = f"AWS_SECRET_ACCESS_KEY={dir_aws_secret}/file.txt"
        self._assert_finding(
            dir_aws_rel,
            "aws-secret-key-assignment",
            "safe content",
            expected_path="[redacted]/file.txt",
            forbidden_output=dir_aws_secret,
        )

        dir_basic_value = base64.b64encode(b"service-user:synthetic-pass").decode("ascii")
        dir_basic_rel = f"Authorization=Basic {dir_basic_value}/file.txt"
        self._assert_finding(
            dir_basic_rel,
            "basic-auth-credential",
            "safe content",
            expected_path="[redacted]/file.txt",
            forbidden_output=dir_basic_value,
        )

        slash_basic_value = base64.b64encode(b"user??:synthetic-pass").decode("ascii")
        self.assertIn("/", slash_basic_value)
        slash_basic_rel = f"Authorization=Basic {slash_basic_value}/file.txt"
        slash_basic_target = self.repo / slash_basic_rel
        slash_basic_target.parent.mkdir(parents=True, exist_ok=True)
        slash_basic_target.write_text("safe content", encoding="utf-8")
        self._git("add", slash_basic_rel)
        try:
            slash_result = self._run_scanner()
            self.assertEqual(slash_result.returncode, 1)
            self.assertEqual(
                slash_result.stdout.strip(),
                "basic-auth-credential [redacted]/file.txt",
            )
            self.assertEqual(slash_result.stderr, "")
            for secret_part in slash_basic_value.split("/"):
                self.assertNotIn(secret_part, slash_result.stdout)
                self.assertNotIn(secret_part, slash_result.stderr)
        finally:
            self._git("rm", "--quiet", "--force", slash_basic_rel)
            top_dir = self.repo / f"Authorization=Basic {slash_basic_value.split('/')[0]}"
            if top_dir.exists():
                shutil.rmtree(top_dir)

        for secret_dir_name, secret_probe in (
            (f"AWS_SECRET_ACCESS_KEY={dir_aws_secret}", dir_aws_secret),
            (f"Authorization=Basic {dir_basic_value}", dir_basic_value),
        ):
            missing_in_secret_dir = self.repo / secret_dir_name / "file.txt"
            missing_in_secret_dir.parent.mkdir(parents=True, exist_ok=True)
            missing_in_secret_dir.write_text("temporary", encoding="utf-8")
            rel_path = f"{secret_dir_name}/file.txt"
            self._git("add", rel_path)
            missing_in_secret_dir.unlink()
            try:
                error_result = self._run_scanner()
                self.assertEqual(error_result.returncode, 2)
                self.assertEqual(error_result.stdout.strip(), "scanner-error [redacted]/file.txt")
                self.assertNotIn(secret_probe, error_result.stdout)
                self.assertNotIn(secret_probe, error_result.stderr)
            finally:
                self._git("rm", "--quiet", "--cached", rel_path)
                if missing_in_secret_dir.parent.exists():
                    shutil.rmtree(missing_in_secret_dir.parent)

    def test_scans_symlink_targets_and_binary_files(self) -> None:
        google_key = "AIza" + ("K" * 35)
        link = self.repo / "secret-link"
        os.symlink(f"target-{google_key}", link)
        self._git("add", "secret-link")
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout.strip(), "google-api-key secret-link")
            self.assertNotIn(google_key, result.stdout)
        finally:
            self._git("rm", "--quiet", "--force", "secret-link")

        dir_aws_secret = "D" * 39 + "+"
        dir_basic_value = base64.b64encode(b"service-user:synthetic-pass").decode("ascii")
        for link_name, link_target, expected_rule, secret_probe in (
            (
                "aws-dir-link",
                f"AWS_SECRET_ACCESS_KEY={dir_aws_secret}/file.txt",
                "aws-secret-key-assignment",
                dir_aws_secret,
            ),
            (
                "basic-dir-link",
                f"Authorization=Basic {dir_basic_value}/file.txt",
                "basic-auth-credential",
                dir_basic_value,
            ),
            (
                "basic-repeated-link",
                f"Authorization=Basic Authorization=Basic {dir_basic_value}",
                "basic-auth-credential",
                dir_basic_value,
            ),
        ):
            symlink_path = self.repo / link_name
            os.symlink(link_target, symlink_path)
            self._git("add", link_name)
            try:
                result = self._run_scanner()
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout.strip(), f"{expected_rule} {link_name}")
                self.assertNotIn(secret_probe, result.stdout)
                self.assertNotIn(secret_probe, result.stderr)
            finally:
                self._git("rm", "--quiet", "--force", link_name)

        self._assert_finding(
            "binary.dat",
            "google-api-key",
            b"\x00" + google_key.encode("ascii"),
            forbidden_output=google_key,
        )

    def test_safe_placeholders_and_prose_pass(self) -> None:
        non_credential_b64 = base64.b64encode(b"not-a-user-pass-pair").decode("ascii")
        bare_colon_b64 = base64.b64encode(b":").decode("ascii")
        control_char_b64 = base64.b64encode(b"service-user:synthetic\x00pass").decode("ascii")
        short_user_only_b64 = base64.b64encode(b"abc:").decode("ascii")
        short_pass_only_b64 = base64.b64encode(b":abc").decode("ascii")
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
                    f"Authorization: Basic {non_credential_b64}",
                    f"Authorization: Basic {bare_colon_b64}",
                    f"Authorization: Basic {control_char_b64}",
                    f"Authorization: Basic {short_user_only_b64}",
                    f"Authorization: Basic {short_pass_only_b64}",
                    "Authorization: Basic dXNlcjpwYXNzd29yZB==",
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
        slack_bot = "xoxb-" + ("4" * 12) + "-" + ("M" * 24)
        untracked = self.repo / "untracked-secret.txt"
        untracked.write_text(slack_bot, encoding="utf-8")

        result = self._run_scanner()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "No tracked secret patterns found.")

    def test_scans_from_subdirectory_finds_root_level_secrets(self) -> None:
        nested_dir = self.repo / "nested" / "sub"
        nested_dir.mkdir(parents=True)
        clean_nested = nested_dir / "clean.txt"
        clean_nested.write_text("safe content", encoding="utf-8")
        root_secret_key = "AIza" + ("S" * 35)
        root_secret = self.repo / "root-secret.txt"
        root_secret.write_text(root_secret_key, encoding="utf-8")
        self._git("add", "nested/sub/clean.txt", "root-secret.txt")
        try:
            result = self._run_scanner(cwd=nested_dir)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout.strip(), "google-api-key root-secret.txt")
            self.assertEqual(result.stderr, "")
            self.assertNotIn(root_secret_key, result.stdout)
            self.assertNotIn(root_secret_key, result.stderr)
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

        slack_suffix = "MISSINGSECRET1234567890"
        slack_bot = "xoxb-" + ("1" * 12) + "-" + ("2" * 13) + "-" + slack_suffix
        missing_secret = self.repo / f"{slack_bot}_bak.txt"
        missing_secret.write_text("temporary", encoding="utf-8")
        self._git("add", missing_secret.name)
        missing_secret.unlink()
        try:
            result = self._run_scanner()
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout.strip(), "scanner-error [redacted]_bak.txt")
            self.assertNotIn(slack_suffix, result.stdout)
        finally:
            self._git("rm", "--quiet", "--cached", missing_secret.name)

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

        for extra_arg in ("--unsupported", "--include-untracked"):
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

            for bad_toplevel in (
                b"",
                b"\n",
                os.fsencode(str(inner_repo / "does-not-exist")) + b"\n",
            ):
                bad_root_result = self._run_scanner_with_fake_git(
                    inner_repo,
                    [b"clean.txt"],
                    toplevel_output=bad_toplevel,
                )
                self.assertEqual(bad_root_result.returncode, 2)
                self.assertEqual(bad_root_result.stdout.strip(), "scanner-error .")
                self.assertEqual(bad_root_result.stderr, "")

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

            traversal_secret = "W" * 39 + "+"
            secret_traversal_result = self._run_scanner_with_fake_git(
                inner_repo,
                [f"../AWS_SECRET_ACCESS_KEY={traversal_secret}/outside.txt".encode("ascii")],
            )
            self.assertEqual(secret_traversal_result.returncode, 2)
            self.assertEqual(
                secret_traversal_result.stdout.strip(),
                "scanner-error ../[redacted]/outside.txt",
            )
            self.assertNotIn(traversal_secret, secret_traversal_result.stdout)
            self.assertNotIn(traversal_secret, secret_traversal_result.stderr)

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

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;

namespace RxDBDotNet.Tests.TraceValidation;

public sealed class RxdbVerifyCliBoundaryTests
{
    private static readonly Encoding Utf8NoBom = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);

    private const string ValidHeaderLine =
        "{\"kind\":\"header\",\"schemaVersion\":1,\"scenario\":\"boundary-probe\",\"clients\":{\"c1\":{\"perms\":[\"Read\"],\"pull\":true,\"subscriber\":false,\"subTopics\":[],\"subUnfiltered\":false}},\"initialDocuments\":[],\"initialCheckpoints\":{}}";

    private const string ValidPullEventLine =
        "{\"kind\":\"event\",\"action\":\"Pull\",\"client\":\"c1\",\"limit\":1,\"inCp\":null,\"outCp\":null,\"returnedIds\":[]}";

    private const string ValidTraceNdjson = ValidHeaderLine + "\n" + ValidPullEventLine + "\n";

    private const string ViolatingTraceNdjson =
        "{\"kind\":\"header\",\"schemaVersion\":1,\"scenario\":\"boundary-violation\",\"clients\":{\"attacker\":{\"perms\":[],\"pull\":false,\"subscriber\":false,\"subTopics\":[],\"subUnfiltered\":false}},\"initialDocuments\":[{\"id\":\"00000000-0000-0000-0000-000000000001\",\"updatedAt\":\"2026-04-15T12:00:00.0000000Z\",\"isDeleted\":false,\"topics\":[],\"value\":\"secret\"}],\"initialCheckpoints\":{}}\n" +
        "{\"kind\":\"event\",\"action\":\"PushReadDenied\",\"client\":\"attacker\",\"disclosedIds\":[\"00000000-0000-0000-0000-000000000001\"]}\n";

    [Fact]
    public async Task Cli_ShouldRejectUnknownSubcommandWithExit2()
    {
        var result = await RunCliAsync(["unknown-subcommand"]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("trace-validation-error: unknown subcommand");
    }

    [Fact]
    public async Task Cli_ShouldRejectUnknownOptionWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);

        var result = await RunCliAsync(["tla-trace", "--nonexistent-flag", tracePath]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("trace-validation-error: Unknown option: --nonexistent-flag");
    }

    [Fact]
    public async Task Cli_ShouldRejectMissingTraceArgumentWithExit2()
    {
        var result = await RunCliAsync(["tla-trace", "--translate-only"]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("at least one NDJSON trace file is required");
    }

    [Theory]
    [InlineData("--spec-dir")]
    [InlineData("--tla-jar")]
    [InlineData("--expect-failure")]
    public async Task Cli_ShouldRejectMissingOptionValueWithExit2(string flag)
    {
        var result = await RunCliAsync(["tla-trace", flag]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain($"Option {flag} requires a value");
    }

    [Theory]
    [InlineData("--spec-dir")]
    [InlineData("--tla-jar")]
    [InlineData("--expect-failure")]
    public async Task Cli_ShouldRejectDuplicateOptionWithExit2(string flag)
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);

        var result = await RunCliAsync(["tla-trace", flag, "first", flag, "second", tracePath]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain($"Duplicate option {flag}");
    }

    [Fact]
    public async Task Cli_ShouldRejectConflictingTranslateOnlyAndExpectFailureWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--expect-failure",
            "NoUnauthorizedDisclosure",
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("--expect-failure cannot be combined with --translate-only");
    }

    [Fact]
    public async Task Cli_ShouldRejectUnsupportedExpectFailureTagWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);

        var result = await RunCliAsync([
            "tla-trace",
            "--expect-failure",
            "UnsupportedInvariantTag",
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("Unsupported --expect-failure value");
    }

    [Theory]
    [InlineData("/", "valid.ndjson")]
    [InlineData("../formal", "valid.ndjson")]
    [InlineData("formal/replication-protocol", "../valid.ndjson")]
    public async Task Cli_ShouldRejectUnsafeCanonicalPathsWithExit2(string specDirArg, string traceArg)
    {
        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            specDirArg,
            traceArg,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("must be a valid canonical path");
    }

    [Fact]
    public async Task Fs_ShouldRejectSymlinkTraceFileWithExit2()
    {
        using var workspace = new TempWorkspace();
        var realTrace = await workspace.WriteTextFileAsync("real.ndjson", ValidTraceNdjson);
        var linkTrace = Path.Combine(workspace.RootPath, "link.ndjson");
        File.CreateSymbolicLink(linkTrace, realTrace);

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            linkTrace,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("trace file must not be a symlink");
    }

    [Fact]
    public async Task Fs_ShouldRejectSymlinkSpecDirWithoutTrailingSlashWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var specLink = Path.Combine(workspace.RootPath, "spec-link");
        Directory.CreateSymbolicLink(specLink, GetRealSpecDir());

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            specLink,
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("--spec-dir must not be a symlink");
    }

    [Fact]
    public async Task Fs_ShouldRejectSymlinkSpecDirWithTrailingSlashWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var specLink = Path.Combine(workspace.RootPath, "spec-link-trailing");
        Directory.CreateSymbolicLink(specLink, GetRealSpecDir());

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            specLink + "/",
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("--spec-dir must not be a symlink");
    }

    [Fact]
    public async Task Fs_ShouldRejectNonDirectorySpecDirWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var regularFile = await workspace.WriteTextFileAsync("not-a-dir", "plain");

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            regularFile,
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("--spec-dir must be a directory");
    }

    [Fact]
    public async Task Fs_ShouldRejectSymlinkSpecFileInsideNonSymlinkSpecDirWithExit2()
    {
        var tlaJar = RequireOrSkipTlaJar(requireJava: true);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var stagedSpecDir = Path.Combine(workspace.RootPath, "staged-spec");
        Directory.CreateDirectory(stagedSpecDir);
        var realSpecDir = GetRealSpecDir();

        File.Copy(
            Path.Combine(realSpecDir, "RxDBReplicationCore.tla"),
            Path.Combine(stagedSpecDir, "RxDBReplicationCore.tla"));
        File.Copy(
            Path.Combine(realSpecDir, "TraceValidation.cfg"),
            Path.Combine(stagedSpecDir, "TraceValidation.cfg"));
        File.CreateSymbolicLink(
            Path.Combine(stagedSpecDir, "TraceValidation.tla"),
            Path.Combine(realSpecDir, "TraceValidation.tla"));

        var result = await RunCliAsync([
            "tla-trace",
            "--spec-dir",
            stagedSpecDir,
            "--tla-jar",
            tlaJar,
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("spec file TraceValidation.tla must not be a symlink");
    }

    [Fact]
    public async Task Fs_ShouldRejectSymlinkTlaJarWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var fakeJar = await workspace.WriteTextFileAsync("fake.jar", "not-a-real-jar");
        var linkJar = Path.Combine(workspace.RootPath, "link.jar");
        File.CreateSymbolicLink(linkJar, fakeJar);

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            "--tla-jar",
            linkJar,
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("tla2tools.jar must not be a symlink");
    }

    [Fact]
    public async Task Fs_ShouldRejectTamperedTlaJarSha256WithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var tamperedJar = await workspace.WriteTextFileAsync("tampered.jar", "tampered-jar-content");

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            "--tla-jar",
            tamperedJar,
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("SHA-256 mismatch");
    }

    [Fact]
    public async Task Fs_ShouldRejectTraceExceedingTenMiBWithExit2()
    {
        using var workspace = new TempWorkspace();
        var oversizedPath = Path.Combine(workspace.RootPath, "oversized.ndjson");
        await using (var fs = new FileStream(oversizedPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            fs.SetLength((10 * 1024 * 1024) + 1);
        }

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            oversizedPath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("exceeds maximum size of 10485760 bytes");
    }

    [Fact]
    public async Task Json_ShouldRejectNestingDepthBombWithExit2()
    {
        using var workspace = new TempWorkspace();
        var nested = new string('[', 130) + new string(']', 130);
        var tracePath = await workspace.WriteTextFileAsync("deep.ndjson", nested + "\n" + ValidPullEventLine + "\n");

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("JSON nesting depth exceeded");
    }

    [Fact]
    public async Task Json_ShouldRejectDuplicateObjectKeyWithExit2()
    {
        using var workspace = new TempWorkspace();
        const string duplicateHeader =
            "{\"kind\":\"header\",\"kind\":\"header\",\"schemaVersion\":1,\"scenario\":\"dup-key\",\"clients\":{\"c1\":{\"perms\":[\"Read\"],\"pull\":true}}}";
        var tracePath = await workspace.WriteTextFileAsync("dup.ndjson", duplicateHeader + "\n" + ValidPullEventLine + "\n");

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("duplicate JSON object key 'kind'");
    }

    [Fact]
    public async Task Json_ShouldRejectMalformedJsonWithExit2()
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("malformed.ndjson", "{not-json\n" + ValidPullEventLine + "\n");

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("Malformed JSON in trace header line 1");
    }

    [Fact]
    public async Task TraceTranslate_ShouldRejectInvalidUtf8WithExit2()
    {
        using var workspace = new TempWorkspace();
        var invalidPath = Path.Combine(workspace.RootPath, "invalid-utf8.ndjson");
        await File.WriteAllBytesAsync(invalidPath, [0xFF, 0xFE, 0x80, 0x0A]);

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            invalidPath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("not valid UTF-8");
    }

    [Fact]
    public async Task TraceTranslate_ShouldRejectMoreThanFiveThousandEventsWithExit2()
    {
        using var workspace = new TempWorkspace();
        var sb = new StringBuilder(ValidHeaderLine.Length + (5001 * (ValidPullEventLine.Length + 1)));
        sb.Append(ValidHeaderLine).Append('\n');
        for (var i = 0; i < 5001; i++)
        {
            sb.Append(ValidPullEventLine).Append('\n');
        }

        var tracePath = await workspace.WriteTextFileAsync("too-many-events.ndjson", sb.ToString());

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            tracePath,
        ]);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("exceeds maximum 5000 events");
    }

    [Theory]
    [MemberData(nameof(MalformedSchemaCases))]
    public async Task TraceTranslate_ShouldRejectMalformedSchemaWithExit2(
        string caseName,
        string ndjsonContent,
        string expectedDiagnostic)
    {
        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync($"{caseName}.ndjson", ndjsonContent);

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            tracePath,
        ]);

        result.ExitCode.Should().Be(2, $"case '{caseName}' must fail closed with exit code 2");
        result.StdErr.Should().Contain(expectedDiagnostic);
    }

    public static TheoryData<string, string, string> MalformedSchemaCases()
    {
        return new TheoryData<string, string, string>
        {
            {
                "header-only",
                ValidHeaderLine + "\n",
                "must contain a header line and at least one event line"
            },
            {
                "unsupported-schema-version",
                "{\"kind\":\"header\",\"schemaVersion\":2,\"scenario\":\"bad-ver\",\"clients\":{\"c1\":{\"perms\":[\"Read\"],\"pull\":true}}}\n" + ValidPullEventLine + "\n",
                "Unsupported trace schemaVersion 2"
            },
            {
                "unsafe-tla-ident",
                "{\"kind\":\"header\",\"schemaVersion\":1,\"scenario\":\"bad*) /\\\\ TRUE (*\",\"clients\":{\"c1\":{\"perms\":[\"Read\"],\"pull\":true}}}\n" + ValidPullEventLine + "\n",
                "not a valid TLA+ identifier"
            },
            {
                "undeclared-client",
                ValidHeaderLine + "\n{\"kind\":\"event\",\"action\":\"Pull\",\"client\":\"ghost\",\"limit\":1,\"inCp\":null,\"outCp\":null,\"returnedIds\":[]}\n",
                "Undeclared client"
            },
            {
                "unsupported-action",
                ValidHeaderLine + "\n{\"kind\":\"event\",\"action\":\"BogusAction\",\"client\":\"c1\"}\n",
                "Unsupported event action"
            },
            {
                "invalid-iso8601-nonleap",
                "{\"kind\":\"header\",\"schemaVersion\":1,\"scenario\":\"bad-ts\",\"clients\":{\"c1\":{\"perms\":[\"Read\"],\"pull\":true}},\"initialDocuments\":[{\"id\":\"d1\",\"updatedAt\":\"2026-02-29T00:00:00Z\",\"isDeleted\":false,\"topics\":[],\"value\":\"v1\"}]}\n" + ValidPullEventLine + "\n",
                "Invalid ISO-8601 timestamp"
            },
            {
                "empty-push-batch",
                ValidHeaderLine + "\n{\"kind\":\"event\",\"action\":\"PushCategorize\",\"client\":\"c1\",\"batch\":[],\"conflictIds\":[],\"createIds\":[],\"updateIds\":[]}\n",
                "event[1].batch must not be empty"
            },
            {
                "empty-push-apply",
                ValidHeaderLine + "\n{\"kind\":\"event\",\"action\":\"PushApply\",\"client\":\"c1\",\"stagedWrites\":[]}\n",
                "event[1].stagedWrites must not be empty"
            },
        };
    }

    [Fact]
    public async Task Compress_ShouldTranslateLargeDomainTraceWithoutStackOverflow()
    {
        using var workspace = new TempWorkspace();
        var sb = new StringBuilder();
        sb.Append(ValidHeaderLine).Append('\n');

        for (var ev = 0; ev < 100; ev++)
        {
            sb.Append("{\"kind\":\"event\",\"action\":\"Pull\",\"client\":\"c1\",\"limit\":500,\"inCp\":null,\"outCp\":null,\"returnedIds\":[");
            for (var i = 0; i < 500; i++)
            {
                if (i > 0)
                {
                    sb.Append(',');
                }

                var ordinal = (ev * 500) + i;
                sb.Append("\"doc-").Append(ordinal.ToString("D6", CultureInfo.InvariantCulture)).Append('"');
            }

            sb.Append("]}\n");
        }

        var tracePath = await workspace.WriteTextFileAsync("large-domain.ndjson", sb.ToString());

        var result = await RunCliAsync([
            "tla-trace",
            "--translate-only",
            "--spec-dir",
            GetRealSpecDir(),
            tracePath,
        ]);

        result.ExitCode.Should().Be(0, $"large domain translation should succeed without stack overflow:\nSTDERR:\n{result.StdErr}");
        result.StdOut.Should().Contain("[TRANSLATED] boundary-probe (100 events)");
    }

    [Fact]
    public async Task TlcRunner_ShouldRejectMissingJavaOnPathWithExit2()
    {
        var tlaJar = RequireOrSkipTlaJar(requireJava: false);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var emptyBinDir = Path.Combine(workspace.RootPath, "empty-bin");
        Directory.CreateDirectory(emptyBinDir);
        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);

        var env = new Dictionary<string, string?>(StringComparer.Ordinal)
        {
            ["PATH"] = emptyBinDir,
        };

        var result = await RunCliAsync(
            ["tla-trace", "--spec-dir", GetRealSpecDir(), "--tla-jar", tlaJar, tracePath],
            env);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("trace-validation-error: java (JDK 17+) is required on PATH");
    }

    [Fact]
    public async Task TlcRunner_ShouldRejectNonExecutableJavaOnPathWithExit2()
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        var tlaJar = RequireOrSkipTlaJar(requireJava: false);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var fakeBinDir = Path.Combine(workspace.RootPath, "fake-bin");
        Directory.CreateDirectory(fakeBinDir);
        var fakeJava = Path.Combine(fakeBinDir, "java");
        await File.WriteAllTextAsync(fakeJava, "#!/bin/sh\nexit 0\n", Utf8NoBom);
        File.SetUnixFileMode(
            fakeJava,
            UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.GroupRead | UnixFileMode.OtherRead);

        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var env = new Dictionary<string, string?>(StringComparer.Ordinal)
        {
            ["PATH"] = fakeBinDir,
        };

        var result = await RunCliAsync(
            ["tla-trace", "--spec-dir", GetRealSpecDir(), "--tla-jar", tlaJar, tracePath],
            env);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("trace-validation-error: java (JDK 17+) is required on PATH");
    }

    [Theory]
    [InlineData(126, "permission denied by wrapper")]
    [InlineData(127, "java binary not found by wrapper")]
    [InlineData(127, "")]
    public async Task TlcRunner_ShouldRejectJavaWrapperExit126Or127WithExit2(int wrapperExitCode, string stderrLine)
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        var tlaJar = RequireOrSkipTlaJar(requireJava: false);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var fakeBinDir = Path.Combine(workspace.RootPath, "fake-wrapper-bin");
        Directory.CreateDirectory(fakeBinDir);
        var fakeJava = Path.Combine(fakeBinDir, "java");
        var scriptBody = string.IsNullOrEmpty(stderrLine)
            ? $"#!/bin/sh\nexit {wrapperExitCode.ToString(CultureInfo.InvariantCulture)}\n"
            : $"#!/bin/sh\nprintf '%s\\n' '{stderrLine}' >&2\nexit {wrapperExitCode.ToString(CultureInfo.InvariantCulture)}\n";
        await File.WriteAllTextAsync(fakeJava, scriptBody, Utf8NoBom);
        File.SetUnixFileMode(
            fakeJava,
            UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute |
            UnixFileMode.GroupRead | UnixFileMode.GroupExecute |
            UnixFileMode.OtherRead | UnixFileMode.OtherExecute);

        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var env = new Dictionary<string, string?>(StringComparer.Ordinal)
        {
            ["PATH"] = $"{fakeBinDir}:/usr/bin:/bin",
        };

        var result = await RunCliAsync(
            ["tla-trace", "--spec-dir", GetRealSpecDir(), "--tla-jar", tlaJar, tracePath],
            env);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("trace-validation-error: java (JDK 17+) is required on PATH");
        result.StdErr.Should().Contain($"exit code {wrapperExitCode.ToString(CultureInfo.InvariantCulture)}");
        if (!string.IsNullOrEmpty(stderrLine))
        {
            result.StdErr.Should().Contain(stderrLine);
        }
    }

    [Fact]
    public async Task TlcRunner_ShouldExit1OnUnexpectedInvariantViolation()
    {
        var tlaJar = RequireOrSkipTlaJar(requireJava: true);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("violation.ndjson", ViolatingTraceNdjson);

        var result = await RunCliAsync([
            "tla-trace",
            "--spec-dir",
            GetRealSpecDir(),
            "--tla-jar",
            tlaJar,
            tracePath,
        ]);

        result.ExitCode.Should().Be(1);
        result.StdErr.Should().Contain("FAIL: trace 'boundary-violation'");
        result.StdErr.Should().Contain("did not match expected TLC outcome (PASS)");
        result.StdErr.Should().Contain("NoUnauthorizedDisclosure");
    }

    [Fact]
    public async Task TlcRunner_ShouldExit1OnMismatchedExpectFailureTag()
    {
        var tlaJar = RequireOrSkipTlaJar(requireJava: true);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("mismatched.ndjson", ViolatingTraceNdjson);

        var result = await RunCliAsync([
            "tla-trace",
            "--spec-dir",
            GetRealSpecDir(),
            "--tla-jar",
            tlaJar,
            "--expect-failure",
            "NoLostCommittedUpdate",
            tracePath,
        ]);

        result.ExitCode.Should().Be(1);
        result.StdErr.Should().Contain("FAIL: trace 'boundary-violation'");
        result.StdErr.Should().Contain("did not match expected TLC outcome (NoLostCommittedUpdate)");
    }

    [Fact]
    public async Task TlcRunner_ShouldExit1WhenValidTraceExpectsFailure()
    {
        var tlaJar = RequireOrSkipTlaJar(requireJava: true);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var tracePath = await workspace.WriteTextFileAsync("unexpected-pass.ndjson", ValidTraceNdjson);

        var result = await RunCliAsync([
            "tla-trace",
            "--spec-dir",
            GetRealSpecDir(),
            "--tla-jar",
            tlaJar,
            "--expect-failure",
            "NoUnauthorizedDisclosure",
            tracePath,
        ]);

        result.ExitCode.Should().Be(1);
        result.StdErr.Should().Contain("FAIL: trace 'boundary-probe'");
        result.StdErr.Should().Contain("did not match expected TLC outcome (NoUnauthorizedDisclosure)");
    }

    [Fact]
    public async Task TlcRunner_ShouldPassIsolatedExistingJavaTmpDirAndCleanUp()
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        var tlaJar = RequireOrSkipTlaJar(requireJava: false);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var fakeBinDir = Path.Combine(workspace.RootPath, "fake-java-bin");
        var sharedTmpDir = Path.Combine(workspace.RootPath, "shared-tmp");
        Directory.CreateDirectory(fakeBinDir);
        Directory.CreateDirectory(sharedTmpDir);

        var logPath = Path.Combine(workspace.RootPath, "java-invocations.log");
        var fakeJavaPath = Path.Combine(fakeBinDir, "java");
        const string fakeJavaScript =
            "#!/bin/sh\n" +
            "set -eu\n" +
            "java_tmp=\"\"\n" +
            "saw_main=0\n" +
            "tmp_before_main=0\n" +
            "for arg in \"$@\"; do\n" +
            "  case \"$arg\" in\n" +
            "    -Djava.io.tmpdir=*)\n" +
            "      java_tmp=\"${arg#-Djava.io.tmpdir=}\"\n" +
            "      if [ \"$saw_main\" -eq 0 ]; then\n" +
            "        tmp_before_main=1\n" +
            "      fi\n" +
            "      ;;\n" +
            "    tlc2.TLC)\n" +
            "      saw_main=1\n" +
            "      ;;\n" +
            "  esac\n" +
            "done\n" +
            "exists=0\n" +
            "if [ -n \"$java_tmp\" ] && [ -d \"$java_tmp\" ] && [ ! -L \"$java_tmp\" ]; then\n" +
            "  exists=1\n" +
            "fi\n" +
            "printf '%s|%s|%s|%s|%s\\n' \"$(pwd -P)\" \"$java_tmp\" \"${TMPDIR:-}\" \"$exists\" \"$tmp_before_main\" >> \"$RXDB_FAKE_JAVA_LOG\"\n" +
            "printf 'Model checking completed. No error has been found.\\n'\n";
        await File.WriteAllTextAsync(fakeJavaPath, fakeJavaScript, Utf8NoBom);
        File.SetUnixFileMode(
            fakeJavaPath,
            UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute |
            UnixFileMode.GroupRead | UnixFileMode.GroupExecute |
            UnixFileMode.OtherRead | UnixFileMode.OtherExecute);

        var tracePath1 = await workspace.WriteTextFileAsync("valid-1.ndjson", ValidTraceNdjson);
        var tracePath2 = await workspace.WriteTextFileAsync("valid-2.ndjson", ValidTraceNdjson);

        var env = new Dictionary<string, string?>(StringComparer.Ordinal)
        {
            ["PATH"] = $"{fakeBinDir}:/usr/bin:/bin",
            ["TMPDIR"] = sharedTmpDir,
            ["RXDB_FAKE_JAVA_LOG"] = logPath,
        };

        var result = await RunCliAsync(
            ["tla-trace", "--spec-dir", GetRealSpecDir(), "--tla-jar", tlaJar, tracePath1, tracePath2],
            env);

        result.ExitCode.Should().Be(0, $"fake java invocation should succeed:\nSTDOUT:\n{result.StdOut}\nSTDERR:\n{result.StdErr}");
        File.Exists(logPath).Should().BeTrue();

        var lines = await File.ReadAllLinesAsync(logPath);
        lines.Should().HaveCount(2);

        var seenJavaTmpDirs = new HashSet<string>(StringComparer.Ordinal);
        foreach (var line in lines)
        {
            var parts = line.Split('|');
            parts.Should().HaveCount(5, $"unexpected fake java log line: {line}");

            var workDir = parts[0];
            var javaTmpDir = parts[1];
            var childTmpDirEnv = parts[2];
            var existedAsRealDir = parts[3];
            var flagBeforeMain = parts[4];

            AssertWorkDirResidedUnderSharedTmpDir(workDir, sharedTmpDir, workspace.RootPath);
            javaTmpDir.Should().NotBeNullOrEmpty("TLC java invocation must pass -Djava.io.tmpdir=<isolated-dir>");
            flagBeforeMain.Should().Be("1", "-Djava.io.tmpdir must be passed as a JVM option before tlc2.TLC");
            existedAsRealDir.Should().Be("1", "the isolated java.io.tmpdir directory must already exist as a non-symlink directory before java starts");
            javaTmpDir.Should().Be(Path.Combine(workDir, "tmp"));
            childTmpDirEnv.Should().Be(javaTmpDir);
            seenJavaTmpDirs.Add(javaTmpDir).Should().BeTrue("each TLC invocation must receive a distinct isolated java.io.tmpdir");

            Directory.Exists(javaTmpDir).Should().BeFalse("isolated java.io.tmpdir must be cleaned up after TLC exits");
            Directory.Exists(workDir).Should().BeFalse("temporary TLC workDir must be cleaned up after TLC exits");
        }

        Directory.GetFileSystemEntries(sharedTmpDir).Should().BeEmpty("shared TMPDIR must have zero leftover temporary directories or extracted TLA+ modules");
    }

    [Theory]
    [InlineData("nonexistent")]
    [InlineData("regular-file")]
    public async Task TlcRunner_ShouldFailClosedWithExit2WhenTempDirCreationFails(string tmpDirKind)
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        var tlaJar = RequireOrSkipTlaJar(requireJava: false);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var fakeBinDir = Path.Combine(workspace.RootPath, "fake-java-bin");
        Directory.CreateDirectory(fakeBinDir);

        var logPath = Path.Combine(workspace.RootPath, "java-invocations.log");
        var fakeJavaPath = Path.Combine(fakeBinDir, "java");
        const string fakeJavaScript =
            "#!/bin/sh\n" +
            "printf 'invoked\\n' >> \"$RXDB_FAKE_JAVA_LOG\"\n" +
            "exit 0\n";
        await File.WriteAllTextAsync(fakeJavaPath, fakeJavaScript, Utf8NoBom);
        File.SetUnixFileMode(
            fakeJavaPath,
            UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute |
            UnixFileMode.GroupRead | UnixFileMode.GroupExecute |
            UnixFileMode.OtherRead | UnixFileMode.OtherExecute);

        const string sentinelFileContent = "not-a-directory\n";
        var unusableTmpDir = tmpDirKind switch
        {
            "nonexistent" => Path.Combine(workspace.RootPath, "missing-tmpdir"),
            "regular-file" => await workspace.WriteTextFileAsync("tmpdir-as-file", sentinelFileContent),
            _ => throw new ArgumentOutOfRangeException(nameof(tmpDirKind), tmpDirKind, "Unsupported TMPDIR test case."),
        };

        var tracePath = await workspace.WriteTextFileAsync("valid.ndjson", ValidTraceNdjson);
        var env = new Dictionary<string, string?>(StringComparer.Ordinal)
        {
            ["PATH"] = fakeBinDir,
            ["TMPDIR"] = unusableTmpDir,
            ["RXDB_FAKE_JAVA_LOG"] = logPath,
        };

        var result = await RunCliAsync(
            ["tla-trace", "--spec-dir", GetRealSpecDir(), "--tla-jar", tlaJar, tracePath],
            env);

        result.ExitCode.Should().Be(2);
        result.StdErr.Should().Contain("trace-validation-error: Failed to create temporary directory");
        File.Exists(logPath).Should().BeFalse("java must not be invoked when temporary work directory creation fails");
        Directory.GetDirectories(workspace.RootPath).Should().Equal(fakeBinDir);

        if (string.Equals(tmpDirKind, "nonexistent", StringComparison.Ordinal))
        {
            Directory.Exists(unusableTmpDir).Should().BeFalse("failed temp directory creation must not create missing TMPDIR");
        }
        else
        {
            File.Exists(unusableTmpDir).Should().BeTrue("failed temp directory creation must not delete an existing regular file at TMPDIR");
            (await File.ReadAllTextAsync(unusableTmpDir)).Should().Be(sentinelFileContent);
        }
    }

    [Fact]
    public async Task TlcRunner_ShouldIsolateStandardModuleExtractionUnderConcurrentRuns()
    {
        var tlaJar = RequireOrSkipTlaJar(requireJava: true);
        if (tlaJar is null)
        {
            return;
        }

        using var workspace = new TempWorkspace();
        var sharedTmpDir = Path.Combine(workspace.RootPath, "concurrent-shared-tmp");
        Directory.CreateDirectory(sharedTmpDir);
        var tracePath = await workspace.WriteTextFileAsync("violation.ndjson", ViolatingTraceNdjson);

        var env = new Dictionary<string, string?>(StringComparer.Ordinal)
        {
            ["TMPDIR"] = sharedTmpDir,
        };

        const int concurrency = 8;
        var tasks = new Task<(int ExitCode, string StdOut, string StdErr)>[concurrency];
        for (var i = 0; i < concurrency; i++)
        {
            tasks[i] = RunCliAsync(
                ["tla-trace", "--spec-dir", GetRealSpecDir(), "--tla-jar", tlaJar, tracePath],
                env);
        }

        var results = await Task.WhenAll(tasks);
        var seenNaturalsDirs = new HashSet<string>(StringComparer.Ordinal);

        foreach (var result in results)
        {
            result.ExitCode.Should().Be(1);
            result.StdErr.Should().NotContain("NullPointerException");
            result.StdErr.Should().NotContain("Module-Table lookup failure");
            result.StdErr.Should().Contain("Error: Invariant NoUnauthorizedDisclosure is violated.");

            string? traceValidationDir = null;
            string? naturalsDir = null;
            foreach (var rawLine in result.StdErr.Split('\n'))
            {
                var line = rawLine.Trim();
                const string prefix = "Parsing file ";
                if (!line.StartsWith(prefix, StringComparison.Ordinal))
                {
                    continue;
                }

                var parsedPath = line[prefix.Length..].Trim();
                if (parsedPath.EndsWith("TraceValidation.tla", StringComparison.Ordinal))
                {
                    traceValidationDir = Path.GetDirectoryName(parsedPath);
                }
                else if (parsedPath.EndsWith("Naturals.tla", StringComparison.Ordinal))
                {
                    naturalsDir = Path.GetDirectoryName(parsedPath);
                }
            }

            traceValidationDir.Should().NotBeNullOrEmpty($"TLC output must record parsed TraceValidation.tla:\n{result.StdErr}");
            AssertWorkDirResidedUnderSharedTmpDir(traceValidationDir!, sharedTmpDir, workspace.RootPath);
            naturalsDir.Should().NotBeNullOrEmpty($"TLC output must record parsed Naturals.tla:\n{result.StdErr}");
            naturalsDir.Should().Be(
                Path.Combine(traceValidationDir!, "tmp"),
                $"Naturals.tla must be extracted into the per-invocation isolated tmp directory, not shared java.io.tmpdir:\n{result.StdErr}");
            seenNaturalsDirs.Add(naturalsDir!).Should().BeTrue("concurrent TLC invocations must extract standard modules into distinct directories");
            Directory.Exists(naturalsDir!).Should().BeFalse("isolated java.io.tmpdir must be cleaned up after TLC exits");
            Directory.Exists(traceValidationDir!).Should().BeFalse("temporary TLC workDir must be cleaned up after TLC exits");
        }

        Directory.GetFileSystemEntries(sharedTmpDir).Should().BeEmpty("all per-invocation workDirs and extracted standard modules must be cleaned up");
    }

    private static void AssertWorkDirResidedUnderSharedTmpDir(
        string workDir,
        string sharedTmpDir,
        string workspaceRootPath)
    {
        var parentDir = Path.GetDirectoryName(workDir);
        parentDir.Should().NotBeNullOrEmpty("temporary TLC workDir must have a parent directory");
        Directory.Exists(parentDir).Should().BeTrue("configured TMPDIR parent directory must still exist");
        Path.GetFileName(parentDir).Should().Be(
            Path.GetFileName(sharedTmpDir),
            "temporary TLC workDir must be created directly under configured TMPDIR");
        Path.GetFileName(Path.GetDirectoryName(parentDir)).Should().Be(
            Path.GetFileName(workspaceRootPath),
            "temporary TLC workDir must reside under this test's isolated workspace TMPDIR");
    }

    private static string GetRealSpecDir()
    {
        return Path.Combine(TlaTraceValidatorRunner.FindRepoRoot(), "formal", "replication-protocol");
    }

    private static string? RequireOrSkipTlaJar(bool requireJava)
    {
        var tlaJar = TlaTraceValidatorRunner.TryResolveCachedTlaJar();
        var hasJava = !requireJava || TlaTraceValidatorRunner.HasExecutableOnPath("java");
        var requireTlc = string.Equals(
            Environment.GetEnvironmentVariable("RXDB_REQUIRE_TLC_TRACE_VALIDATION"),
            "1",
            StringComparison.Ordinal);

        if (!hasJava || tlaJar is null)
        {
            if (requireTlc)
            {
                throw new InvalidOperationException(
                    $"RXDB_REQUIRE_TLC_TRACE_VALIDATION=1 requires cached tla2tools-v1.7.4.jar{(requireJava ? " and java on PATH" : string.Empty)} (hasJava={hasJava}, tlaJar={tlaJar ?? "<missing>"}).");
            }

            return null;
        }

        return tlaJar;
    }

    private static async Task<(int ExitCode, string StdOut, string StdErr)> RunCliAsync(
        IReadOnlyList<string> args,
        IReadOnlyDictionary<string, string?>? environmentOverrides = null,
        CancellationToken cancellationToken = default)
    {
        var repoRoot = TlaTraceValidatorRunner.FindRepoRoot();
        var verifierBin = await TlaTraceValidatorRunner.ResolveVerifierBinaryAsync(repoRoot, cancellationToken);
        return await TlaTraceValidatorRunner.RunProcessAsync(
            verifierBin,
            args,
            repoRoot,
            cancellationToken,
            environmentOverrides);
    }

    private sealed class TempWorkspace : IDisposable
    {
        public string RootPath { get; }

        public TempWorkspace()
        {
            RootPath = Path.Combine(Path.GetTempPath(), $"rxdb-verify-boundary-{Guid.NewGuid():N}");
            Directory.CreateDirectory(RootPath);
        }

        public async Task<string> WriteTextFileAsync(string relativeName, string content)
        {
            var path = Path.Combine(RootPath, relativeName);
            await File.WriteAllTextAsync(path, content, Utf8NoBom);
            return path;
        }

        public void Dispose()
        {
            try
            {
                if (Directory.Exists(RootPath))
                {
                    Directory.Delete(RootPath, recursive: true);
                }
            }
            catch
            {
                // Best-effort cleanup for temporary test files.
            }
        }
    }
}

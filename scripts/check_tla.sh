#!/usr/bin/env bash
set -euo pipefail

# Verify the RxDBDotNet TLA+ replication protocol specification with TLC.
# - Downloads and SHA-256-verifies pinned tlaplus/tlaplus v1.7.4 tla2tools.jar.
# - Runs TLC on Protocol.cfg (must pass with zero invariant, liveness, or deadlock violations).
# - Runs TLC on each Finding*.cfg counterexample config (must fail on the exact expected property).

readonly TLA_VERSION="v1.7.4"
readonly TLA_URL="https://github.com/tlaplus/tlaplus/releases/download/${TLA_VERSION}/tla2tools.jar"
readonly TLA_SHA256="936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"
readonly TLC_WORKERS="1"
readonly TLC_FP="0"
readonly TLC_SEED="1"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
SPEC_DIR="${REPO_ROOT}/formal/replication-protocol"
SPEC_FILE="${SPEC_DIR}/RxDBReplicationProtocol.tla"

TLA_JAR=""
TMP_META_ROOT=""
TMP_DOWNLOAD_JAR=""
CURL_PID=""

cleanup() {
    if [[ -n "$CURL_PID" ]]; then
        kill "$CURL_PID" 2>/dev/null || true
        wait "$CURL_PID" 2>/dev/null || true
        CURL_PID=""
    fi
    if [[ -n "$TMP_DOWNLOAD_JAR" ]]; then
        rm -f "$TMP_DOWNLOAD_JAR"
        TMP_DOWNLOAD_JAR=""
    fi
    if [[ -n "$TMP_META_ROOT" ]]; then
        rm -rf "$TMP_META_ROOT"
        TMP_META_ROOT=""
    fi
}

on_signal() {
    local sig="$1"
    local code="$2"
    cleanup
    trap - "$sig" EXIT
    exit "$code"
}

trap cleanup EXIT
trap 'on_signal INT 130' INT
trap 'on_signal TERM 143' TERM

compute_sha256() {
    local target="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$target" | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$target" | awk '{print $1}'
    else
        echo "Error: neither sha256sum nor shasum is available to verify tla2tools.jar" >&2
        return 2
    fi
}

verify_jar_sha256() {
    local jar_path="$1"
    local actual_sha
    if ! actual_sha="$(compute_sha256 "$jar_path")"; then
        return 2
    fi
    if [[ "$actual_sha" != "$TLA_SHA256" ]]; then
        echo "Error: SHA-256 mismatch for ${jar_path}" >&2
        echo "  expected: ${TLA_SHA256}" >&2
        echo "  actual:   ${actual_sha}" >&2
        return 1
    fi
}

resolve_tla_jar() {
    local jar_path
    if [[ -n "${TLA2TOOLS_CACHE:-}" ]]; then
        jar_path="$TLA2TOOLS_CACHE"
        if [[ -z "${jar_path//[[:space:]]/}" || "$jar_path" == */ ]]; then
            echo "Error: TLA2TOOLS_CACHE must be a non-empty regular file path: ${jar_path}" >&2
            return 1
        fi
    else
        local cache_root
        local cache_suffix=""
        if [[ -n "${XDG_CACHE_HOME:-}" ]]; then
            cache_root="$XDG_CACHE_HOME"
        elif [[ -n "${HOME:-}" ]]; then
            cache_root="$HOME"
            cache_suffix="/.cache"
        else
            echo "Error: TLA2TOOLS_CACHE, XDG_CACHE_HOME, or HOME must be set" >&2
            return 1
        fi
        if [[ -z "${cache_root//[[:space:]]/}" ]]; then
            echo "Error: cache directory must not be empty or whitespace" >&2
            return 1
        fi
        jar_path="${cache_root%/}${cache_suffix}/rxdbdotnet/tla2tools-${TLA_VERSION}.jar"
    fi

    if [[ -L "$jar_path" || ( -e "$jar_path" && ! -f "$jar_path" ) ]]; then
        echo "Error: TLA2TOOLS_CACHE path exists and is not a regular file: ${jar_path}" >&2
        return 1
    fi

    if [[ -f "$jar_path" ]]; then
        local verify_rc=0
        verify_jar_sha256 "$jar_path" || verify_rc=$?
        if [[ "$verify_rc" -eq 1 ]]; then
            rm -f "$jar_path"
            echo "Removed corrupted cached jar at ${jar_path}; re-run to re-download." >&2
            return 1
        elif [[ "$verify_rc" -ne 0 ]]; then
            return "$verify_rc"
        fi
        TLA_JAR="$jar_path"
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        echo "Error: curl is required to download tla2tools.jar ${TLA_VERSION}" >&2
        return 1
    fi

    local jar_dir
    jar_dir="$(dirname -- "$jar_path")" || return 1
    mkdir -p "$jar_dir" || return 1
    TMP_DOWNLOAD_JAR="$(mktemp "${jar_dir}/tla2tools.jar.XXXXXX")" || return 1

    echo "Downloading tla2tools.jar (${TLA_VERSION}) to ${jar_path}..." >&2
    local curl_rc=0
    curl -fsSL --retry 3 --retry-delay 2 -o "$TMP_DOWNLOAD_JAR" "$TLA_URL" &
    CURL_PID=$!
    wait "$CURL_PID" || curl_rc=$?
    CURL_PID=""

    if [[ "$curl_rc" -ne 0 ]]; then
        rm -f "$TMP_DOWNLOAD_JAR"
        TMP_DOWNLOAD_JAR=""
        echo "Error: failed to download ${TLA_URL}" >&2
        return 1
    fi

    if ! verify_jar_sha256 "$TMP_DOWNLOAD_JAR"; then
        rm -f "$TMP_DOWNLOAD_JAR"
        TMP_DOWNLOAD_JAR=""
        return 1
    fi

    if ! mv -f "$TMP_DOWNLOAD_JAR" "$jar_path"; then
        rm -f "$TMP_DOWNLOAD_JAR"
        TMP_DOWNLOAD_JAR=""
        return 1
    fi
    TMP_DOWNLOAD_JAR=""
    TLA_JAR="$jar_path"
}

if [[ $# -ne 0 ]]; then
    echo "Error: check_tla.sh does not accept command-line arguments (got $#)" >&2
    exit 2
fi

if ! command -v java >/dev/null 2>&1; then
    echo "Error: java (JDK 17+) is required to run TLC" >&2
    exit 1
fi

if [[ ! -f "$SPEC_FILE" ]]; then
    echo "Error: TLA+ specification not found at ${SPEC_FILE}" >&2
    exit 1
fi

resolve_tla_jar
if [[ -z "$TLA_JAR" ]]; then
    echo "Error: failed to resolve tla2tools.jar" >&2
    exit 1
fi

tmp_base="${TMPDIR:-/tmp}"
TMP_META_ROOT="$(mktemp -d "${tmp_base%/}/check_tla.XXXXXX")"

run_tlc() {
    local cfg_path="$1"
    local meta_dir="$2"
    local out_file="$3"
    local java_tmp_dir="${meta_dir}-tmp"

    if ! mkdir "$java_tmp_dir" 2>"$out_file"; then
        echo "Error: failed to create isolated Java temp directory ${java_tmp_dir}" >>"$out_file"
        return 1
    fi

    TMPDIR="$java_tmp_dir" java -XX:+UseParallelGC \
        "-Djava.io.tmpdir=${java_tmp_dir}" \
        -cp "$TLA_JAR" \
        tlc2.TLC \
        -workers "$TLC_WORKERS" \
        -fp "$TLC_FP" \
        -seed "$TLC_SEED" \
        -cleanup \
        -metadir "$meta_dir" \
        -config "$cfg_path" \
        "$SPEC_FILE" >"$out_file" 2>&1
}

print_tlc_summary() {
    local label="$1"
    local out_file="$2"
    local stats
    local elapsed
    stats="$(grep -E '^[0-9]+ states generated,' "$out_file" | tail -n 1 || true)"
    elapsed="$(grep -E '^Finished in ' "$out_file" | tail -n 1 || true)"
    echo "  [PASS] ${label}: ${stats:-ok} (${elapsed:-done})"
}

parse_cfg_tokens() {
    local cfg_path="$1"
    awk '
        BEGIN {
            comment_depth = 0
            parse_err = 0
        }
        {
            line = $0
            gsub(/\r/, "", line)
            n = length(line)
            clean = ""
            i = 1
            while (i <= n) {
                if (comment_depth > 0) {
                    two = substr(line, i, 2)
                    if (two == "(*") {
                        comment_depth++
                        i += 2
                    } else if (two == "*)") {
                        comment_depth--
                        clean = clean " "
                        i += 2
                    } else {
                        i++
                    }
                    continue
                }
                two = substr(line, i, 2)
                if (two == "\\*") {
                    break
                }
                if (two == "(*") {
                    comment_depth++
                    clean = clean " "
                    i += 2
                    continue
                }
                ch = substr(line, i, 1)
                if (ch == "\"") {
                    i++
                    closed = 0
                    while (i <= n) {
                        sc = substr(line, i, 1)
                        if (sc == "\\" && i < n) {
                            i += 2
                            continue
                        }
                        if (sc == "\"") {
                            closed = 1
                            i++
                            break
                        }
                        i++
                    }
                    if (!closed) {
                        print "Error: unterminated string literal in TLC config" > "/dev/stderr"
                        parse_err = 1
                        exit 1
                    }
                    clean = clean " __STRING__ "
                    continue
                }
                if (index("{}()[],=", ch) > 0) {
                    clean = clean " " ch " "
                    i++
                    continue
                }
                clean = clean ch
                i++
            }
            count = split(clean, toks, /[ \t\f\v]+/)
            for (j = 1; j <= count; j++) {
                if (toks[j] != "") {
                    print toks[j]
                }
            }
        }
        END {
            if (parse_err) {
                exit 1
            }
            if (comment_depth > 0) {
                print "Error: unterminated block comment in TLC config" > "/dev/stderr"
                exit 1
            }
        }
    ' "$cfg_path"
}

verify_cfg_deadlock_enabled() {
    local cfg_path="$1"
    local mode="$2"
    local tokens
    if ! tokens="$(parse_cfg_tokens "$cfg_path")"; then
        echo "Error: failed to parse TLC configuration ${cfg_path}" >&2
        return 1
    fi
    CFG_PATH="$cfg_path" DEADLOCK_MODE="$mode" awk '
        BEGIN {
            cfg = ENVIRON["CFG_PATH"]
            mode = ENVIRON["DEADLOCK_MODE"]
            expect_val = 0
            seen_true = 0
            err = 0
        }
        {
            tok = $0
            if (tok == "") {
                next
            }
            if (expect_val) {
                if (tok != "TRUE") {
                    printf "Error: %s sets CHECK_DEADLOCK %s (deadlock checking must stay enabled).\n", cfg, tok > "/dev/stderr"
                    err = 1
                    exit 1
                }
                seen_true++
                expect_val = 0
                next
            }
            if (tok == "CHECK_DEADLOCK") {
                expect_val = 1
            }
        }
        END {
            if (err) {
                exit 1
            }
            if (expect_val) {
                printf "Error: %s has CHECK_DEADLOCK without a value.\n", cfg > "/dev/stderr"
                exit 1
            }
            if (mode == "require-true" && seen_true == 0) {
                printf "Error: %s must explicitly declare CHECK_DEADLOCK TRUE.\n", cfg > "/dev/stderr"
                exit 1
            }
        }
    ' <<< "$tokens"
}

extract_cfg_properties() {
    local cfg_path="$1"
    local tokens
    if ! tokens="$(parse_cfg_tokens "$cfg_path")"; then
        echo "Error: failed to parse TLC configuration ${cfg_path}" >&2
        return 1
    fi
    awk '
        BEGIN {
            in_props = 0
            kw["SPECIFICATION"] = 1
            kw["INIT"] = 1
            kw["NEXT"] = 1
            kw["CONSTANT"] = 1
            kw["CONSTANTS"] = 1
            kw["INVARIANT"] = 1
            kw["INVARIANTS"] = 1
            kw["PROPERTY"] = 1
            kw["PROPERTIES"] = 1
            kw["CONSTRAINT"] = 1
            kw["CONSTRAINTS"] = 1
            kw["ACTION_CONSTRAINT"] = 1
            kw["ACTION_CONSTRAINTS"] = 1
            kw["SYMMETRY"] = 1
            kw["VIEW"] = 1
            kw["CHECK_DEADLOCK"] = 1
            kw["TYPE"] = 1
            kw["TYPE_CONSTRAINT"] = 1
        }
        {
            tok = $0
            if (tok == "") {
                next
            }
            if (tok == "PROPERTY" || tok == "PROPERTIES") {
                in_props = 1
                next
            }
            if (tok in kw) {
                in_props = 0
                next
            }
            if (in_props) {
                print tok
            }
        }
    ' <<< "$tokens"
}

echo "Verifying safe configuration: Protocol.cfg (deadlock checking enabled, workers=${TLC_WORKERS}, fp=${TLC_FP}, seed=${TLC_SEED})..."
if [[ ! -f "${SPEC_DIR}/Protocol.cfg" ]]; then
    echo "Error: TLC configuration not found at ${SPEC_DIR}/Protocol.cfg" >&2
    exit 1
fi
verify_cfg_deadlock_enabled "${SPEC_DIR}/Protocol.cfg" "require-true" || exit 1
protocol_out="${TMP_META_ROOT}/protocol.log"
protocol_rc=0
run_tlc "${SPEC_DIR}/Protocol.cfg" "${TMP_META_ROOT}/meta-protocol" "$protocol_out" || protocol_rc=$?

if [[ "$protocol_rc" -ne 0 ]] || ! grep -Fqx "Model checking completed. No error has been found." "$protocol_out"; then
    echo "Error: Protocol.cfg failed TLC verification (exit code ${protocol_rc})." >&2
    cat "$protocol_out" >&2
    exit 1
fi
print_tlc_summary "Protocol.cfg" "$protocol_out"

verify_invariant_finding() {
    local cfg_name="$1"
    local expected_invariant="$2"
    local cfg_path="${SPEC_DIR}/${cfg_name}"
    local out_file="${TMP_META_ROOT}/${cfg_name}.log"
    local expected_line="Error: Invariant ${expected_invariant} is violated."
    local rc=0

    echo "Verifying counterexample: ${cfg_name} -> expects ${expected_invariant} violation..."
    if [[ ! -f "$cfg_path" ]]; then
        echo "Error: TLC configuration not found at ${cfg_path}" >&2
        exit 1
    fi
    verify_cfg_deadlock_enabled "$cfg_path" "forbid-false" || exit 1
    run_tlc "$cfg_path" "${TMP_META_ROOT}/meta-${cfg_name}" "$out_file" || rc=$?

    if [[ "$rc" -ne 12 ]]; then
        echo "Error: ${cfg_name} exited with code ${rc}; expected 12 (invariant violation for ${expected_invariant})." >&2
        cat "$out_file" >&2
        exit 1
    fi

    if ! grep -Fq "$expected_line" "$out_file"; then
        echo "Error: ${cfg_name} did not report expected violation: ${expected_line}" >&2
        cat "$out_file" >&2
        exit 1
    fi

    print_tlc_summary "${cfg_name} -> ${expected_invariant}" "$out_file"
}

has_expected_liveness_cycle() {
    local expected_action="$1"
    local out_file="$2"
    EXPECTED_ACTION="$expected_action" awk '
        BEGIN {
            action = ENVIRON["EXPECTED_ACTION"]
            prefix = "<" action " "
            matched = 0
        }
        {
            gsub(/\r/, "")
            if ($0 ~ /^Back to state [0-9]+: </) {
                pos = index($0, ": <")
                if (pos > 0 && substr($0, pos + 2, length(prefix)) == prefix) {
                    matched = 1
                }
            }
        }
        END {
            exit (matched ? 0 : 1)
        }
    ' "$out_file"
}

verify_liveness_finding() {
    local cfg_name="$1"
    local expected_property="$2"
    local expected_action="$3"
    local cfg_path="${SPEC_DIR}/${cfg_name}"
    local out_file="${TMP_META_ROOT}/${cfg_name}.log"
    local declared_props
    local rc=0

    echo "Verifying counterexample: ${cfg_name} -> expects ${expected_property} violation..."
    if [[ ! -f "$cfg_path" ]]; then
        echo "Error: TLC configuration not found at ${cfg_path}" >&2
        exit 1
    fi
    verify_cfg_deadlock_enabled "$cfg_path" "forbid-false" || exit 1
    if ! declared_props="$(extract_cfg_properties "$cfg_path")"; then
        exit 1
    fi
    if [[ "$declared_props" != "$expected_property" ]]; then
        echo "Error: ${cfg_name} must declare only ${expected_property} under PROPERTY/PROPERTIES (found: ${declared_props:-<none>})." >&2
        exit 1
    fi

    run_tlc "$cfg_path" "${TMP_META_ROOT}/meta-${cfg_name}" "$out_file" || rc=$?

    if [[ "$rc" -ne 13 ]]; then
        echo "Error: ${cfg_name} exited with code ${rc}; expected 13 (temporal violation for ${expected_property})." >&2
        cat "$out_file" >&2
        exit 1
    fi

    if ! grep -Fq "Error: Temporal properties were violated." "$out_file"; then
        echo "Error: ${cfg_name} did not report a temporal property violation." >&2
        cat "$out_file" >&2
        exit 1
    fi

    if ! has_expected_liveness_cycle "$expected_action" "$out_file"; then
        echo "Error: ${cfg_name} counterexample did not produce expected ${expected_action} cycle." >&2
        cat "$out_file" >&2
        exit 1
    fi

    print_tlc_summary "${cfg_name} -> ${expected_property}" "$out_file"
}

verify_invariant_finding "FindingConflictLeak.cfg" "NoUnauthorizedDisclosure"
verify_invariant_finding "FindingPartialBatch.cfg" "NoPartialBatchWrite"
verify_invariant_finding "FindingTOCTOU.cfg" "NoLostCommittedUpdate"
verify_invariant_finding "FindingCommitOrder.cfg" "NoSkippedDocumentAcrossTies"
verify_liveness_finding "FindingTruncatedCheckpoint.cfg" "EventualPullTermination" "ClientPull"

echo "All TLA+ protocol verifications and contract-boundary counterexamples passed."

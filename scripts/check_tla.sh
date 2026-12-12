#!/usr/bin/env bash
set -euo pipefail

# Verify the RxDBDotNet TLA+ replication protocol specification with TLC.
# - Downloads and SHA-256-verifies pinned tlaplus/tlaplus v1.7.4 tla2tools.jar.
# - Runs TLC on Protocol.cfg (must pass with zero invariant, liveness, or deadlock violations).
# - Runs TLC on each Finding*.cfg counterexample config (must fail on the exact expected property).

readonly TLA_VERSION="v1.7.4"
readonly TLA_URL="https://github.com/tlaplus/tlaplus/releases/download/${TLA_VERSION}/tla2tools.jar"
readonly TLA_SHA256="936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
SPEC_DIR="${REPO_ROOT}/formal/replication-protocol"
SPEC_FILE="${SPEC_DIR}/RxDBReplicationProtocol.tla"
TLC_WORKERS="${TLC_WORKERS:-auto}"

compute_sha256() {
    local target="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$target" | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$target" | awk '{print $1}'
    else
        echo "Error: neither sha256sum nor shasum is available to verify tla2tools.jar" >&2
        return 1
    fi
}

verify_jar_sha256() {
    local jar_path="$1"
    local actual_sha
    actual_sha="$(compute_sha256 "$jar_path")" || return 1
    if [[ "$actual_sha" != "$TLA_SHA256" ]]; then
        echo "Error: SHA-256 mismatch for ${jar_path}" >&2
        echo "  expected: ${TLA_SHA256}" >&2
        echo "  actual:   ${actual_sha}" >&2
        return 1
    fi
}

resolve_tla_jar() {
    if [[ -n "${TLA2TOOLS_JAR:-}" ]]; then
        if [[ ! -f "$TLA2TOOLS_JAR" ]]; then
            echo "Error: TLA2TOOLS_JAR does not exist: ${TLA2TOOLS_JAR}" >&2
            return 1
        fi
        if ! verify_jar_sha256 "$TLA2TOOLS_JAR"; then
            return 1
        fi
        printf '%s\n' "$TLA2TOOLS_JAR"
        return 0
    fi

    local cache_root="${XDG_CACHE_HOME:-${HOME}/.cache}"
    local jar_path="${TLA2TOOLS_CACHE:-${cache_root}/rxdbdotnet/tla2tools-${TLA_VERSION}.jar}"
    local jar_dir
    jar_dir="$(dirname -- "$jar_path")"

    if [[ -f "$jar_path" ]]; then
        if ! verify_jar_sha256 "$jar_path"; then
            rm -f "$jar_path"
            echo "Removed corrupted cached jar at ${jar_path}; re-run to re-download." >&2
            return 1
        fi
        printf '%s\n' "$jar_path"
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        echo "Error: curl is required to download tla2tools.jar ${TLA_VERSION}" >&2
        return 1
    fi

    mkdir -p "$jar_dir"
    local tmp_jar
    tmp_jar="$(mktemp "${jar_dir}/tla2tools.XXXXXX.jar")"

    echo "Downloading tla2tools.jar (${TLA_VERSION}) to ${jar_path}..." >&2
    if ! curl -fsSL --retry 3 --retry-delay 2 -o "$tmp_jar" "$TLA_URL"; then
        rm -f "$tmp_jar"
        echo "Error: failed to download ${TLA_URL}" >&2
        return 1
    fi

    if ! verify_jar_sha256 "$tmp_jar"; then
        rm -f "$tmp_jar"
        return 1
    fi

    mv -f "$tmp_jar" "$jar_path"
    printf '%s\n' "$jar_path"
}

if ! command -v java >/dev/null 2>&1; then
    echo "Error: java (JDK 17+) is required to run TLC" >&2
    exit 1
fi

if [[ ! -f "$SPEC_FILE" ]]; then
    echo "Error: TLA+ specification not found at ${SPEC_FILE}" >&2
    exit 1
fi

TLA_JAR="$(resolve_tla_jar)" || exit 1
if [[ -z "$TLA_JAR" ]]; then
    echo "Error: failed to resolve tla2tools.jar" >&2
    exit 1
fi

TMP_META_ROOT="$(mktemp -d)"
cleanup() {
    rm -rf "$TMP_META_ROOT"
}
trap cleanup EXIT

run_tlc() {
    local cfg_path="$1"
    local meta_dir="$2"
    local out_file="$3"

    java -XX:+UseParallelGC \
        -cp "$TLA_JAR" \
        tlc2.TLC \
        -workers "$TLC_WORKERS" \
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

echo "Verifying safe configuration: Protocol.cfg (deadlock checking enabled, workers=${TLC_WORKERS})..."
if [[ ! -f "${SPEC_DIR}/Protocol.cfg" ]]; then
    echo "Error: TLC configuration not found at ${SPEC_DIR}/Protocol.cfg" >&2
    exit 1
fi
protocol_out="${TMP_META_ROOT}/protocol.log"
protocol_rc=0
run_tlc "${SPEC_DIR}/Protocol.cfg" "${TMP_META_ROOT}/meta-protocol" "$protocol_out" || protocol_rc=$?

if [[ "$protocol_rc" -ne 0 ]] || ! grep -q "Model checking completed. No error has been found." "$protocol_out"; then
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
    declared_props="$(awk '
        /^[[:space:]]*PROPERTIES[[:space:]]*$/ { in_props=1; next }
        /^[[:space:]]*(SPECIFICATION|INIT|NEXT|CHECK_DEADLOCK|CONSTANTS|CONSTANT|INVARIANTS|INVARIANT|SYMMETRY|CONSTRAINT|ACTION_CONSTRAINT|VIEW|ALIAS|POSTCONDITION)([[:space:]]|$)/ { in_props=0 }
        in_props && !/^[[:space:]]*(\\\*|$)/ { gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print }
    ' "$cfg_path")"
    if [[ "$declared_props" != "$expected_property" ]]; then
        echo "Error: ${cfg_name} must declare only ${expected_property} under PROPERTIES (found: ${declared_props:-<none>})." >&2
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

    if ! grep -Eq "Back to state [0-9]+: <${expected_action} " "$out_file"; then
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

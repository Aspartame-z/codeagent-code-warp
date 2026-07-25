#!/bin/bash
# Tests for the Warp CodeAgent plugin hook scripts.
#
# Validates that each hook script produces correctly structured JSON payloads
# by piping mock CodeAgent hook input into the scripts and checking the output.
#
# Usage: ./tests/test-hooks.sh
#
# Hook scripts write OSC sequences outside stdout. Tests use an explicit terminal
# device override for payload checks and exercise the shared helpers directly.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"
source "$SCRIPT_DIR/build-payload.sh"

PASSED=0
FAILED=0

# --- Test helpers ---

assert_eq() {
    local test_name="$1"
    local expected="$2"
    local actual="$3"
    if [ "$expected" = "$actual" ]; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    expected: $expected"
        echo "    actual:   $actual"
        FAILED=$((FAILED + 1))
    fi
}

assert_json_field() {
    local test_name="$1"
    local json="$2"
    local field="$3"
    local expected="$4"
    local actual
    actual=$(echo "$json" | jq -r "$field" 2>/dev/null)
    assert_eq "$test_name" "$expected" "$actual"
}

PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$PLUGIN_ROOT/../.." && pwd)"

assert_file_exists() {
    local test_name="$1"
    local path="$2"
    if [ -f "$path" ]; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    missing: $path"
        FAILED=$((FAILED + 1))
    fi
}

assert_directory_exists() {
    local test_name="$1"
    local path="$2"
    if [ -d "$path" ]; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    missing directory: $path"
        FAILED=$((FAILED + 1))
    fi
}

assert_path_absent() {
    local test_name="$1"
    local path="$2"
    if [ ! -e "$path" ]; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    unexpected path: $path"
        FAILED=$((FAILED + 1))
    fi
}

assert_file_empty() {
    local test_name="$1"
    local path="$2"
    if [ ! -s "$path" ]; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    unexpected byte count: $(wc -c < "$path")"
        FAILED=$((FAILED + 1))
    fi
}

assert_files_equal() {
    local test_name="$1"
    local expected="$2"
    local actual="$3"
    if cmp -s "$expected" "$actual"; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    expected byte count: $(wc -c < "$expected")"
        echo "    actual byte count:   $(wc -c < "$actual")"
        FAILED=$((FAILED + 1))
    fi
}

assert_file_contains() {
    local test_name="$1"
    local path="$2"
    local expected="$3"
    if grep -Fq -- "$expected" "$path"; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    missing text: $expected"
        echo "    file: $path"
        FAILED=$((FAILED + 1))
    fi
}

assert_file_not_contains() {
    local test_name="$1"
    local path="$2"
    local unexpected="$3"
    if ! grep -Fq -- "$unexpected" "$path"; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    unexpected text: $unexpected"
        echo "    file: $path"
        FAILED=$((FAILED + 1))
    fi
}

assert_int_less_than() {
    local test_name="$1"
    local upper_bound="$2"
    local actual="$3"
    if [[ "$actual" =~ ^[0-9]+$ ]] && [ "$actual" -lt "$upper_bound" ]; then
        echo "  ✓ $test_name"
        PASSED=$((PASSED + 1))
    else
        echo "  ✗ $test_name"
        echo "    expected: integer below $upper_bound"
        echo "    actual:   $actual"
        FAILED=$((FAILED + 1))
    fi
}

# --- Tests ---

echo "=== CodeAgent plugin structure ==="

MARKETPLACE_PATH="$REPO_ROOT/.cac-plugin/marketplace.json"
PLUGIN_MANIFEST_PATH="$PLUGIN_ROOT/.cac-plugin/plugin.json"
HOOKS_PATH="$PLUGIN_ROOT/hooks/hooks.json"

assert_file_exists "CodeAgent marketplace exists" "$MARKETPLACE_PATH"
assert_file_exists "CodeAgent plugin manifest exists" "$PLUGIN_MANIFEST_PATH"
assert_file_exists "CodeAgent hooks config exists" "$HOOKS_PATH"
assert_path_absent "Claude marketplace removed" "$REPO_ROOT/.claude-plugin"
assert_path_absent "Claude plugin manifest removed" "$PLUGIN_ROOT/.claude-plugin"
assert_path_absent "Oz plugin removed" "$REPO_ROOT/plugins/oz-harness-support"

if [ -f "$MARKETPLACE_PATH" ]; then
    assert_json_field "marketplace name" "$(cat "$MARKETPLACE_PATH")" ".name" "codeagent-code-warp"
    assert_json_field "marketplace root has no description" "$(cat "$MARKETPLACE_PATH")" 'has("description")' "false"
    assert_json_field "marketplace metadata description" "$(cat "$MARKETPLACE_PATH")" ".metadata.description" "Official Warp terminal integration for CodeAgent"
    assert_json_field "marketplace has one plugin" "$(cat "$MARKETPLACE_PATH")" ".plugins | length" "1"
    assert_json_field "marketplace plugin is warp" "$(cat "$MARKETPLACE_PATH")" ".plugins[0].name" "warp"
    assert_json_field "marketplace plugin source" "$(cat "$MARKETPLACE_PATH")" ".plugins[0].source" "./plugins/warp"
    MARKETPLACE_SOURCE=$(jq -r '.plugins[0].source' "$MARKETPLACE_PATH" 2>/dev/null)
    assert_directory_exists "marketplace plugin source directory exists" "$REPO_ROOT/$MARKETPLACE_SOURCE"
    assert_json_field "marketplace version is 3.0.0" "$(cat "$MARKETPLACE_PATH")" ".plugins[0].version" "3.0.0"
fi

if [ -f "$PLUGIN_MANIFEST_PATH" ]; then
    assert_json_field "plugin version is 3.0.0" "$(cat "$PLUGIN_MANIFEST_PATH")" ".version" "3.0.0"
fi

if [ -f "$HOOKS_PATH" ]; then
    assert_json_field "hooks define exactly seven commands" "$(cat "$HOOKS_PATH")" '[.hooks[][] | .hooks[] | .command] | length' "7"
    EXPECTED_HOOK_ROUTES='Notification:idle_prompt:"$CODEAGENT3_PLUGIN_ROOT/scripts/on-notification.sh"|PermissionRequest::"$CODEAGENT3_PLUGIN_ROOT/scripts/on-permission-request.sh"|PostToolUse::"$CODEAGENT3_PLUGIN_ROOT/scripts/on-post-tool-use.sh"|SessionStart:startup|resume:"$CODEAGENT3_PLUGIN_ROOT/scripts/on-session-start.sh"|Stop::"$CODEAGENT3_PLUGIN_ROOT/scripts/on-stop.sh"|StopFailure::"$CODEAGENT3_PLUGIN_ROOT/scripts/on-stop-failure.sh"|UserPromptSubmit::"$CODEAGENT3_PLUGIN_ROOT/scripts/on-prompt-submit.sh"'
    ACTUAL_HOOK_ROUTES=$(jq -r '
        [.hooks | to_entries[]
            | .key as $event
            | .value[]
            | .matcher as $matcher
            | .hooks[]
            | "\($event):\($matcher // ""):\(.command)"]
        | sort
        | join("|")
    ' "$HOOKS_PATH" 2>/dev/null)
    assert_eq "hook routes and quoted commands stay exact" \
        "$EXPECTED_HOOK_ROUTES" "$ACTUAL_HOOK_ROUTES"

    ASYNC_HOOK_EVENTS=$(jq -r '
        [.hooks | to_entries[]
            | select([.value[] | .hooks[] | .async == true] | any)
            | .key]
        | sort
        | join("|")
    ' "$HOOKS_PATH" 2>/dev/null)
    assert_eq "transport-only high-frequency hooks run asynchronously" \
        "Notification|PermissionRequest|PostToolUse|UserPromptSubmit" \
        "$ASYNC_HOOK_EVENTS"
    assert_json_field "exactly four hook commands run asynchronously" \
        "$(cat "$HOOKS_PATH")" \
        '[.hooks[][] | .hooks[] | select(.async == true)] | length' "4"

    HOOK_COMMAND_TEST_DIR=$(mktemp -d)
    DANGEROUS_PLUGIN_ROOT="$HOOK_COMMAND_TEST_DIR/plugin root \$(touch task8-dollar-injection-marker) \`touch task8-backtick-injection-marker\`"
    HOOK_COMMAND_EXECUTIONS="$HOOK_COMMAND_TEST_DIR/executions"
    mkdir -p "$DANGEROUS_PLUGIN_ROOT/scripts"
    : > "$HOOK_COMMAND_EXECUTIONS"
    for HOOK_SCRIPT in on-notification.sh on-permission-request.sh \
        on-post-tool-use.sh on-prompt-submit.sh on-session-start.sh \
        on-stop-failure.sh on-stop.sh; do
        printf '%s\n' \
            '#!/bin/bash' \
            'printf '\''%s\n'\'' "${0##*/}" >> "$HOOK_COMMAND_EXECUTIONS"' \
            > "$DANGEROUS_PLUGIN_ROOT/scripts/$HOOK_SCRIPT"
        chmod +x "$DANGEROUS_PLUGIN_ROOT/scripts/$HOOK_SCRIPT"
    done

    while IFS= read -r HOOK_COMMAND; do
        RENDERED_HOOK_COMMAND=${HOOK_COMMAND//'${CODEAGENT3_PLUGIN_ROOT}'/$DANGEROUS_PLUGIN_ROOT}
        (
            cd "$HOOK_COMMAND_TEST_DIR" || exit 1
            CODEAGENT3_PLUGIN_ROOT="$DANGEROUS_PLUGIN_ROOT" \
                HOOK_COMMAND_EXECUTIONS="$HOOK_COMMAND_EXECUTIONS" \
                bash -c "$RENDERED_HOOK_COMMAND" >/dev/null 2>&1
        )
    done < <(jq -r '.hooks[][] | .hooks[] | .command' "$HOOKS_PATH")

    EXPECTED_HOOK_EXECUTIONS='on-notification.sh|on-permission-request.sh|on-post-tool-use.sh|on-prompt-submit.sh|on-session-start.sh|on-stop-failure.sh|on-stop.sh'
    ACTUAL_HOOK_EXECUTIONS=$(sort "$HOOK_COMMAND_EXECUTIONS" | paste -sd '|' -)
    assert_eq "shell-late hook roots safely execute all seven scripts" \
        "$EXPECTED_HOOK_EXECUTIONS" "$ACTUAL_HOOK_EXECUTIONS"
    assert_path_absent "hook root does not execute dollar command substitution" \
        "$HOOK_COMMAND_TEST_DIR/task8-dollar-injection-marker"
    assert_path_absent "hook root does not execute backtick command substitution" \
        "$HOOK_COMMAND_TEST_DIR/task8-backtick-injection-marker"
    rm -rf "$HOOK_COMMAND_TEST_DIR"
fi

echo ""
echo "=== jq guard ==="

source "$SCRIPT_DIR/jq-guard.sh"

has_jq
assert_eq "has_jq succeeds with jq on PATH" "0" "$?"

ORIGINAL_PATH="$PATH"
PATH=/definitely-missing
has_jq
assert_eq "has_jq fails without jq on PATH" "1" "$?"
PATH="$ORIGINAL_PATH"

MISSING_JQ_MESSAGE=$(missing_jq_system_message 2>/dev/null)
assert_json_field "missing jq system message" "$MISSING_JQ_MESSAGE" ".systemMessage" \
    "Warp notifications for CodeAgent require jq. Install jq with your system package manager."

assert_file_contains "SessionStart reads the CodeAgent plugin manifest" \
    "$SCRIPT_DIR/on-session-start.sh" "../.cac-plugin/plugin.json"

for HOOK in on-session-start.sh on-stop.sh on-stop-failure.sh \
    on-notification.sh on-permission-request.sh on-prompt-submit.sh \
    on-post-tool-use.sh; do
    assert_file_contains "$HOOK sources jq guard" \
        "$SCRIPT_DIR/$HOOK" "jq-guard.sh"
    assert_file_contains "$HOOK checks jq availability" \
        "$SCRIPT_DIR/$HOOK" "has_jq"
done

echo "=== build-payload.sh ==="

echo ""
echo "--- Common fields ---"
PAYLOAD=$(build_payload '{"session_id":"sess-123","cwd":"/Users/alice/my-project"}' "stop")
assert_json_field "v is 1" "$PAYLOAD" ".v" "1"
assert_json_field "agent is codeagent" "$PAYLOAD" ".agent" "codeagent"
assert_json_field "event is stop" "$PAYLOAD" ".event" "stop"
assert_json_field "session_id extracted" "$PAYLOAD" ".session_id" "sess-123"
assert_json_field "cwd extracted" "$PAYLOAD" ".cwd" "/Users/alice/my-project"
assert_json_field "project is basename of cwd" "$PAYLOAD" ".project" "my-project"

echo ""
echo "--- Common fields with missing data ---"
PAYLOAD=$(build_payload '{}' "stop")
assert_json_field "empty session_id" "$PAYLOAD" ".session_id" ""
assert_json_field "empty cwd" "$PAYLOAD" ".cwd" ""
assert_json_field "empty project" "$PAYLOAD" ".project" ""

echo ""
echo "--- Extra args are merged ---"
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp/proj"}' "stop" \
    --arg query "hello" \
    --arg response "world")
assert_json_field "query merged" "$PAYLOAD" ".query" "hello"
assert_json_field "response merged" "$PAYLOAD" ".response" "world"
assert_json_field "common fields still present" "$PAYLOAD" ".session_id" "s1"

echo ""
echo "--- Stop event ---"
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp/proj"}' "stop" \
    --arg query "write a haiku" \
    --arg response "Memory is safe, the borrow checker stands guard" \
    --arg transcript_path "/tmp/transcript.jsonl")
assert_json_field "event is stop" "$PAYLOAD" ".event" "stop"
assert_json_field "query present" "$PAYLOAD" ".query" "write a haiku"
assert_json_field "response present" "$PAYLOAD" ".response" "Memory is safe, the borrow checker stands guard"
assert_json_field "transcript_path present" "$PAYLOAD" ".transcript_path" "/tmp/transcript.jsonl"

echo ""
echo "--- Permission request event ---"
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp/proj"}' "permission_request" \
    --arg summary "Wants to run Bash: rm -rf /tmp" \
    --arg tool_name "Bash" \
    --argjson tool_input '{"command":"rm -rf /tmp"}')
assert_json_field "event is permission_request" "$PAYLOAD" ".event" "permission_request"
assert_json_field "summary present" "$PAYLOAD" ".summary" "Wants to run Bash: rm -rf /tmp"
assert_json_field "tool_name present" "$PAYLOAD" ".tool_name" "Bash"
assert_json_field "tool_input.command present" "$PAYLOAD" ".tool_input.command" "rm -rf /tmp"

echo ""
echo "--- Idle prompt event ---"
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp/proj","notification_type":"idle_prompt"}' "idle_prompt" \
    --arg summary "CodeAgent is waiting for your input")
assert_json_field "event is idle_prompt" "$PAYLOAD" ".event" "idle_prompt"
assert_json_field "summary present" "$PAYLOAD" ".summary" "CodeAgent is waiting for your input"

echo ""
echo "--- JSON special characters in values ---"
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp/proj"}' "stop" \
    --arg query 'what does "hello world" mean?' \
    --arg response 'It means greeting. Use: printf("hello")')
assert_json_field "quotes in query preserved" "$PAYLOAD" ".query" 'what does "hello world" mean?'
assert_json_field "parens in response preserved" "$PAYLOAD" ".response" 'It means greeting. Use: printf("hello")'

echo ""
echo "--- Protocol version negotiation ---"

# Default: no env var set → falls back to plugin max (1)
unset WARP_CLI_AGENT_PROTOCOL_VERSION
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp"}' "stop")
assert_json_field "defaults to v1 when env var absent" "$PAYLOAD" ".v" "1"

# Warp declares v1 → use 1
export WARP_CLI_AGENT_PROTOCOL_VERSION=1
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp"}' "stop")
assert_json_field "v1 when warp declares 1" "$PAYLOAD" ".v" "1"

# Warp declares a higher version than the plugin knows → capped to plugin current
export WARP_CLI_AGENT_PROTOCOL_VERSION=99
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp"}' "stop")
assert_json_field "capped to plugin current when warp is ahead" "$PAYLOAD" ".v" "1"

# Warp declares a lower version than the plugin knows → use warp's version
# (not testable with PLUGIN_MAX=1 since there's no v0, but we verify the min logic
# by temporarily overriding the variable)
PLUGIN_CURRENT_PROTOCOL_VERSION=5
export WARP_CLI_AGENT_PROTOCOL_VERSION=3
PAYLOAD=$(build_payload '{"session_id":"s1","cwd":"/tmp"}' "stop")
assert_json_field "uses warp version when plugin is ahead" "$PAYLOAD" ".v" "3"
PLUGIN_CURRENT_PROTOCOL_VERSION=1

# Clean up
unset WARP_CLI_AGENT_PROTOCOL_VERSION

echo ""
echo "=== should-use-structured.sh ==="

source "$SCRIPT_DIR/../scripts/should-use-structured.sh"

echo ""
echo "--- No protocol version → legacy ---"
unset WARP_CLI_AGENT_PROTOCOL_VERSION
unset WARP_CLIENT_VERSION
should_use_structured
assert_eq "no protocol version returns false" "1" "$?"

echo ""
echo "--- Protocol set, no client version → legacy ---"
export WARP_CLI_AGENT_PROTOCOL_VERSION=1
unset WARP_CLIENT_VERSION
should_use_structured
assert_eq "missing WARP_CLIENT_VERSION returns false" "1" "$?"

echo ""
echo "--- Protocol set, dev version → always structured (dev was never broken) ---"
export WARP_CLI_AGENT_PROTOCOL_VERSION=1
export WARP_CLIENT_VERSION="v0.2026.03.30.08.43.dev_00"
should_use_structured
assert_eq "dev version returns true" "0" "$?"

echo ""
echo "--- Protocol set, broken stable version → legacy ---"
export WARP_CLIENT_VERSION="v0.2026.03.25.08.24.stable_05"
should_use_structured
assert_eq "exact broken stable version returns false" "1" "$?"

echo ""
echo "--- Protocol set, newer stable version → structured ---"
export WARP_CLIENT_VERSION="v0.2026.04.01.08.00.stable_00"
should_use_structured
assert_eq "newer stable version returns true" "0" "$?"

echo ""
echo "--- Protocol set, broken preview version → legacy ---"
export WARP_CLIENT_VERSION="v0.2026.03.25.08.24.preview_05"
should_use_structured
assert_eq "exact broken preview version returns false" "1" "$?"

echo ""
echo "--- Protocol set, newer preview version → structured ---"
export WARP_CLIENT_VERSION="v0.2026.04.01.08.00.preview_00"
should_use_structured
assert_eq "newer preview version returns true" "0" "$?"

# Clean up
unset WARP_CLI_AGENT_PROTOCOL_VERSION
unset WARP_CLIENT_VERSION

echo ""
echo "=== emit-terminal-sequence.sh ==="

source "$SCRIPT_DIR/../scripts/emit-terminal-sequence.sh"

WINDOWS_TERMINAL_HELPER="$SCRIPT_DIR/../scripts/write-windows-terminal-sequence.ps1"
LEGACY_NOTIFY_SCRIPT="$SCRIPT_DIR/../scripts/legacy/warp-notify.sh"

assert_file_exists "Windows terminal helper exists" "$WINDOWS_TERMINAL_HELPER"
assert_file_contains "Windows helper exports its native type" \
    "$WINDOWS_TERMINAL_HELPER" 'public static class WarpConsoleNativeMethods'
assert_file_contains "Windows helper exposes AttachConsole" \
    "$WINDOWS_TERMINAL_HELPER" 'public static extern bool AttachConsole'
assert_file_contains "Windows helper snapshots the process table once" \
    "$WINDOWS_TERMINAL_HELPER" 'CreateToolhelp32Snapshot'
assert_file_contains "Windows helper starts Toolhelp process enumeration" \
    "$WINDOWS_TERMINAL_HELPER" 'Process32FirstW'
assert_file_contains "Windows helper continues Toolhelp process enumeration" \
    "$WINDOWS_TERMINAL_HELPER" 'Process32NextW'
assert_file_not_contains "Windows helper avoids per-ancestor CIM queries" \
    "$WINDOWS_TERMINAL_HELPER" 'Get-CimInstance'
assert_file_contains "Windows helper retries partial writes on the same handle" \
    "$WINDOWS_TERMINAL_HELPER" 'WriteAllBytes'
assert_file_contains "Windows helper does not retry an ancestor after partial output" \
    "$WINDOWS_TERMINAL_HELPER" 'if (wroteAnyBytes)'
assert_file_not_contains "Windows helper does not persist native assemblies" \
    "$WINDOWS_TERMINAL_HELPER" '-OutputAssembly'
assert_file_not_contains "Windows helper does not bypass assembly path controls" \
    "$WINDOWS_TERMINAL_HELPER" '[Reflection.Assembly]::Load'
assert_file_not_contains "Windows emitter does not manage executable caches" \
    "$SCRIPT_DIR/../scripts/emit-terminal-sequence.sh" 'CODEAGENT3_PLUGIN_DATA'
assert_file_contains "legacy writer sources the shared emitter" \
    "$LEGACY_NOTIFY_SCRIPT" 'source "$SCRIPT_DIR/../emit-terminal-sequence.sh"'
assert_file_contains "legacy writer calls the shared emitter" \
    "$LEGACY_NOTIFY_SCRIPT" 'emit_terminal_sequence "$SEQ"'
assert_file_not_contains "legacy writer does not duplicate terminal writes" \
    "$LEGACY_NOTIFY_SCRIPT" 'TERMINAL_DEVICE='

if command -v powershell.exe >/dev/null 2>&1 && [ -f "$WINDOWS_TERMINAL_HELPER" ]; then
    WINDOWS_TERMINAL_HELPER_NATIVE=$(cygpath -w "$WINDOWS_TERMINAL_HELPER" 2>/dev/null || printf '%s' "$WINDOWS_TERMINAL_HELPER")
    WARP_PS_HELPER_PATH="$WINDOWS_TERMINAL_HELPER_NATIVE" powershell.exe \
        -NoProfile -NonInteractive -Command \
        '$errors = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($env:WARP_PS_HELPER_PATH, [ref]$null, [ref]$errors); if ($errors.Count -ne 0) { exit 1 }' \
        >/dev/null 2>&1
    assert_eq "Windows terminal helper parses with Windows PowerShell" "0" "$?"
fi

if [ "${WARP_RUN_WINDOWS_TERMINAL_TESTS:-0}" = 1 ] && \
    command -v powershell.exe >/dev/null 2>&1 && \
    command -v cygpath >/dev/null 2>&1 && \
    [ -f "$WINDOWS_TERMINAL_HELPER" ]; then
    WINDOWS_PARTIAL_WRITE_TEST="$SCRIPT_DIR/../tests/test-windows-terminal-sequence.ps1"
    WINDOWS_PARTIAL_WRITE_TEST_NATIVE=$(cygpath -w "$WINDOWS_PARTIAL_WRITE_TEST")
    WINDOWS_HELPER_STDOUT=$(mktemp)
    WINDOWS_HELPER_STDERR=$(mktemp)
    WINDOWS_SEQUENCE_BASE64=$(printf '\033[0m' | base64 | tr -d '\r\n')

    MSYS2_ARG_CONV_EXCL='*' powershell.exe \
        -NoProfile -NonInteractive -ExecutionPolicy Bypass \
        -File "$WINDOWS_PARTIAL_WRITE_TEST_NATIVE" \
        -HelperPath "$WINDOWS_TERMINAL_HELPER_NATIVE" \
        > "$WINDOWS_HELPER_STDOUT" 2> "$WINDOWS_HELPER_STDERR"
    assert_eq "Windows partial-write regression exits 0" "0" "$?"
    assert_file_empty "Windows partial-write regression keeps stdout empty" "$WINDOWS_HELPER_STDOUT"
    assert_file_empty "Windows partial-write regression keeps stderr empty" "$WINDOWS_HELPER_STDERR"

    WINDOWS_RUN_TIMES=()
    WINDOWS_MAX_MS=0
    for WINDOWS_RUN in 1 2 3 4 5; do
        : > "$WINDOWS_HELPER_STDOUT"
        : > "$WINDOWS_HELPER_STDERR"
        WINDOWS_RUN_START=$(date +%s%3N)
        MSYS2_ARG_CONV_EXCL='*' powershell.exe \
            -NoProfile -NonInteractive -ExecutionPolicy Bypass \
            -File "$WINDOWS_TERMINAL_HELPER_NATIVE" \
            -SequenceBase64 "$WINDOWS_SEQUENCE_BASE64" \
            > "$WINDOWS_HELPER_STDOUT" 2> "$WINDOWS_HELPER_STDERR"
        WINDOWS_RUN_STATUS=$?
        WINDOWS_RUN_MS=$(( $(date +%s%3N) - WINDOWS_RUN_START ))
        WINDOWS_RUN_TIMES+=("$WINDOWS_RUN_MS")
        [ "$WINDOWS_RUN_MS" -gt "$WINDOWS_MAX_MS" ] && WINDOWS_MAX_MS="$WINDOWS_RUN_MS"
        assert_eq "Windows terminal helper run $WINDOWS_RUN exits 0" \
            "0" "$WINDOWS_RUN_STATUS"
        assert_file_empty "Windows terminal helper run $WINDOWS_RUN keeps stdout empty" \
            "$WINDOWS_HELPER_STDOUT"
        assert_file_empty "Windows terminal helper run $WINDOWS_RUN keeps stderr empty" \
            "$WINDOWS_HELPER_STDERR"
    done
    WINDOWS_MEDIAN_MS=$(printf '%s\n' "${WINDOWS_RUN_TIMES[@]}" | sort -n | sed -n '3p')
    assert_int_less_than "Windows terminal helper median finishes below 700 ms" \
        "700" "$WINDOWS_MEDIAN_MS"
    assert_int_less_than "every Windows terminal helper run finishes below 2500 ms" \
        "2500" "$WINDOWS_MAX_MS"

    rm -f "$WINDOWS_HELPER_STDOUT" "$WINDOWS_HELPER_STDERR"
fi

if declare -F resolve_ancestor_terminal_device >/dev/null 2>&1; then
    ps() {
        case "$*" in
            '-o tty= -p 100') printf '%s\n' '?' ;;
            '-o ppid= -p 100') printf '%s\n' '200' ;;
            '-o tty= -p 200') printf '%s\n' 'pts/7' ;;
            '-o ppid= -p 200') printf '%s\n' '1' ;;
            '-o tty= -p 300') printf '%s\n' '?' ;;
            '-o ppid= -p 300') printf '%s\n' '301' ;;
            '-o tty= -p 301') printf '%s\n' '../../etc/passwd' ;;
            '-o ppid= -p 301') printf '%s\n' '300' ;;
            '-o tty= -p 400') printf '%s\n' 'pts/ 7' ;;
            '-o ppid= -p 400') printf '%s\n' '1' ;;
            *) return 1 ;;
        esac
    }

    assert_eq "ancestor terminal resolver finds the nearest valid tty" \
        "/dev/pts/7" "$(resolve_ancestor_terminal_device 100)"
    assert_eq "ancestor terminal resolver rejects loops and invalid tty paths" \
        "" "$(resolve_ancestor_terminal_device 300)"
    assert_eq "ancestor terminal resolver rejects internal whitespace" \
        "" "$(resolve_ancestor_terminal_device 400)"
    assert_eq "ancestor terminal resolver rejects invalid starting pids" \
        "" "$(resolve_ancestor_terminal_device not-a-pid)"
    unset -f ps
else
    assert_eq "emitter exposes ancestor terminal resolver" "defined" "missing"
fi

echo ""
echo "--- Direct terminal emission ---"

TTY_FILE=$(mktemp)
EXPECTED_FILE=$(mktemp)
STDOUT_FILE=$(mktemp)
STDERR_FILE=$(mktemp)
LEGACY_TTY_FILE=$(mktemp)
LEGACY_EXPECTED_FILE=$(mktemp)

cleanup_osc_test_files() {
    rm -f "$TTY_FILE" "$EXPECTED_FILE" "$STDOUT_FILE" "$STDERR_FILE" \
        "$LEGACY_TTY_FILE" "$LEGACY_EXPECTED_FILE"
}
trap cleanup_osc_test_files EXIT

printf '%s' "test-seq" > "$EXPECTED_FILE"
WARP_TERMINAL_DEVICE="$TTY_FILE" emit_terminal_sequence "test-seq" \
    > "$STDOUT_FILE" 2> "$STDERR_FILE"
STATUS=$?
assert_eq "terminal emission returns success" "0" "$STATUS"
assert_file_empty "terminal emission keeps stdout empty" "$STDOUT_FILE"
assert_file_empty "terminal emission keeps stderr empty" "$STDERR_FILE"
assert_files_equal "terminal device receives exact bytes" "$EXPECTED_FILE" "$TTY_FILE"

: > "$STDOUT_FILE"
: > "$STDERR_FILE"
WARP_TERMINAL_DEVICE="$TTY_FILE.missing/tty" emit_terminal_sequence "ignored" \
    > "$STDOUT_FILE" 2> "$STDERR_FILE"
STATUS=$?
assert_eq "missing terminal device returns success" "0" "$STATUS"
assert_file_empty "missing terminal device keeps stdout empty" "$STDOUT_FILE"
assert_file_empty "missing terminal device keeps stderr empty" "$STDERR_FILE"

echo ""
echo "--- Legacy terminal emission ---"

printf '\033]777;notify;%s;%s\007' 'Title' 'Body' > "$LEGACY_EXPECTED_FILE"
: > "$STDOUT_FILE"
: > "$STDERR_FILE"
WARP_TERMINAL_DEVICE="$LEGACY_TTY_FILE" \
    bash "$SCRIPT_DIR/../scripts/legacy/warp-notify.sh" "Title" "Body" \
    > "$STDOUT_FILE" 2> "$STDERR_FILE"
STATUS=$?
assert_eq "legacy terminal emission returns success" "0" "$STATUS"
assert_file_empty "legacy terminal emission keeps stdout empty" "$STDOUT_FILE"
assert_file_empty "legacy terminal emission keeps stderr empty" "$STDERR_FILE"
assert_files_equal "legacy terminal device receives exact bytes" \
    "$LEGACY_EXPECTED_FILE" "$LEGACY_TTY_FILE"

: > "$STDOUT_FILE"
: > "$STDERR_FILE"
WARP_TERMINAL_DEVICE="$LEGACY_TTY_FILE.missing/tty" \
    bash "$SCRIPT_DIR/../scripts/legacy/warp-notify.sh" "ignored" "ignored" \
    > "$STDOUT_FILE" 2> "$STDERR_FILE"
STATUS=$?
assert_eq "missing legacy terminal device returns success" "0" "$STATUS"
assert_file_empty "missing legacy terminal device keeps stdout empty" "$STDOUT_FILE"
assert_file_empty "missing legacy terminal device keeps stderr empty" "$STDERR_FILE"

cleanup_osc_test_files
trap - EXIT

# --- Routing tests ---
# These test the hook scripts as subprocesses to verify routing behavior.
# We override terminal-device writes so routing tests stay deterministic in CI.

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"

echo ""
echo "=== Routing ==="

echo ""
echo "--- SessionStart routing ---"

# Legacy Warp (TERM_PROGRAM=WarpTerminal, no protocol version)
OUTPUT=$(TERM_PROGRAM=WarpTerminal bash "$HOOK_DIR/on-session-start.sh" < /dev/null 2>/dev/null)
SYS_MSG=$(echo "$OUTPUT" | jq -r '.systemMessage // empty' 2>/dev/null)
assert_eq "legacy Warp shows active message" \
    "🔔 Warp plugin active. You'll receive native Warp notifications when tasks complete or input is needed." \
    "$SYS_MSG"

echo ""
echo "--- Modern-only hooks exit silently without protocol version ---"

for HOOK in on-permission-request.sh on-prompt-submit.sh on-post-tool-use.sh; do
    echo '{}' | bash "$HOOK_DIR/$HOOK" 2>/dev/null
    assert_eq "$HOOK exits 0 without protocol version" "0" "$?"
done

echo ""
echo "--- Hooks without jq ---"

BASH_BIN=$(command -v bash)
NO_JQ_PATH=$(mktemp -d)
NO_JQ_STDOUT=$(mktemp)
NO_JQ_STDERR=$(mktemp)
NO_JQ_TTY=$(mktemp)
NO_JQ_INPUT=$(mktemp)
printf '%s\n' \
    '#!/bin/bash' \
    'path=$1' \
    'printf '\''%s\n'\'' "${path%/*}"' \
    > "$NO_JQ_PATH/dirname"
chmod +x "$NO_JQ_PATH/dirname"
printf '%s\n' '{"sentinel":"not-consumed"}' > "$NO_JQ_INPUT"

cleanup_no_jq_test_files() {
    rm -f "$NO_JQ_STDOUT" "$NO_JQ_STDERR" "$NO_JQ_TTY" "$NO_JQ_INPUT" \
        "$NO_JQ_PATH/dirname"
    rmdir "$NO_JQ_PATH"
}
trap cleanup_no_jq_test_files EXIT

exec 9< "$NO_JQ_INPUT"
PATH="$NO_JQ_PATH" \
    WARP_CLI_AGENT_PROTOCOL_VERSION=1 \
    WARP_CLIENT_VERSION="v0.2026.04.01.08.00.stable_00" \
    WARP_TERMINAL_DEVICE="$NO_JQ_TTY" \
    "$BASH_BIN" "$HOOK_DIR/on-session-start.sh" <&9 \
    > "$NO_JQ_STDOUT" 2> "$NO_JQ_STDERR"
STATUS=$?
IFS= read -r REMAINING_INPUT <&9
exec 9<&-
SESSION_OUTPUT=$(< "$NO_JQ_STDOUT")
assert_eq "SessionStart without jq exits 0" "0" "$STATUS"
assert_eq "SessionStart without jq emits only the install message" \
    '{"systemMessage":"Warp notifications for CodeAgent require jq. Install jq with your system package manager."}' \
    "$SESSION_OUTPUT"
assert_file_empty "SessionStart without jq keeps stderr empty" "$NO_JQ_STDERR"
assert_file_empty "SessionStart without jq does not write the terminal" "$NO_JQ_TTY"
assert_eq "SessionStart without jq leaves stdin unread" \
    '{"sentinel":"not-consumed"}' "$REMAINING_INPUT"

for HOOK in on-stop.sh on-stop-failure.sh on-notification.sh \
    on-permission-request.sh on-prompt-submit.sh on-post-tool-use.sh; do
    : > "$NO_JQ_STDOUT"
    : > "$NO_JQ_STDERR"
    : > "$NO_JQ_TTY"
    exec 9< "$NO_JQ_INPUT"
    PATH="$NO_JQ_PATH" \
        WARP_CLI_AGENT_PROTOCOL_VERSION=1 \
        WARP_CLIENT_VERSION="v0.2026.04.01.08.00.stable_00" \
        WARP_TERMINAL_DEVICE="$NO_JQ_TTY" \
        "$BASH_BIN" "$HOOK_DIR/$HOOK" <&9 \
        > "$NO_JQ_STDOUT" 2> "$NO_JQ_STDERR"
    STATUS=$?
    IFS= read -r REMAINING_INPUT <&9
    exec 9<&-
    assert_eq "$HOOK without jq exits 0" "0" "$STATUS"
    assert_file_empty "$HOOK without jq keeps stdout empty" "$NO_JQ_STDOUT"
    assert_file_empty "$HOOK without jq keeps stderr empty" "$NO_JQ_STDERR"
    assert_file_empty "$HOOK without jq does not write the terminal" "$NO_JQ_TTY"
    assert_eq "$HOOK without jq leaves stdin unread" \
        '{"sentinel":"not-consumed"}' "$REMAINING_INPUT"
done

cleanup_no_jq_test_files
trap - EXIT

echo ""
echo "=== transcript.sh ==="

TRANSCRIPT_FILE=$(mktemp)
CONTENT_TYPE_TRANSCRIPT_FILE=$(mktemp)
ASSISTANT_BLOCK_TRANSCRIPT_FILE=$(mktemp)
MALFORMED_TRANSCRIPT_FILE=$(mktemp)
TTY_FILE=$(mktemp)
HOOK_STDOUT_FILE=$(mktemp)
HOOK_STDERR_FILE=$(mktemp)

cleanup_codeagent_stop_test_files() {
    rm -f "$TRANSCRIPT_FILE" "$CONTENT_TYPE_TRANSCRIPT_FILE" \
        "$ASSISTANT_BLOCK_TRANSCRIPT_FILE" "$MALFORMED_TRANSCRIPT_FILE" \
        "$TTY_FILE" "$HOOK_STDOUT_FILE" "$HOOK_STDERR_FILE"
    unset WARP_CLI_AGENT_PROTOCOL_VERSION WARP_CLIENT_VERSION \
        WARP_TERMINAL_DEVICE TERM_PROGRAM
}
trap cleanup_codeagent_stop_test_files EXIT

run_hook() {
    local hook_name="$1"
    local input="$2"
    : > "$TTY_FILE"
    : > "$HOOK_STDOUT_FILE"
    : > "$HOOK_STDERR_FILE"
    printf '%s' "$input" | bash "$HOOK_DIR/$hook_name" \
        > "$HOOK_STDOUT_FILE" 2> "$HOOK_STDERR_FILE"
    HOOK_STATUS=$?
    HOOK_OSC=$(< "$TTY_FILE")
}

assert_hook_call_silent() {
    local test_name="$1"
    assert_eq "$test_name exits 0" "0" "$HOOK_STATUS"
    assert_file_empty "$test_name keeps stdout empty" "$HOOK_STDOUT_FILE"
    assert_file_empty "$test_name keeps stderr empty" "$HOOK_STDERR_FILE"
}

extract_structured_osc_payload() {
    local osc="$1"
    local prefix=$'\033]777;notify;warp://cli-agent;'
    local suffix=$'\007'
    local body
    case "$osc" in
        "$prefix"*"$suffix") ;;
        *) return 1 ;;
    esac
    osc="${osc#"$prefix"}"
    body="${osc%"$suffix"}"
    printf '%s\n' "$body" | \
        jq -e -s 'length == 1 and (.[0] | type == "object")' \
        >/dev/null 2>&1 || return 1
    printf '%s\n' "$body"
}

printf '\n' > "$HOOK_STDOUT_FILE"
[ -s "$HOOK_STDOUT_FILE" ]
SINGLE_NEWLINE_NONEMPTY_STATUS=$?
assert_eq "file byte check sees a single newline as non-empty" \
    "0" "$SINGLE_NEWLINE_NONEMPTY_STATUS"
: > "$HOOK_STDOUT_FILE"

INVALID_STRUCTURED_OSC=$'\033]777;notify;warp://cli-agent;not-json\007'
extract_structured_osc_payload "$INVALID_STRUCTURED_OSC" >/dev/null
INVALID_STRUCTURED_OSC_STATUS=$?
assert_eq "structured OSC helper rejects invalid JSON body" \
    "1" "$INVALID_STRUCTURED_OSC_STATUS"

CONCATENATED_STRUCTURED_OSC=$'\033]777;notify;warp://cli-agent;{}{} \007'
extract_structured_osc_payload "$CONCATENATED_STRUCTURED_OSC" >/dev/null
CONCATENATED_STRUCTURED_OSC_STATUS=$?
assert_eq "structured OSC helper rejects concatenated JSON roots" \
    "1" "$CONCATENATED_STRUCTURED_OSC_STATUS"

source "$SCRIPT_DIR/transcript.sh"
printf '%s\n' \
    '{"type":"user","message":{"content":"first prompt"}}' \
    '{"type":"user","message":{"content":[{"type":"tool_result","content":"ignored"}]}}' \
    '{"type":"user","message":{"content":[{"type":"text","text":"latest"},{"type":"text","text":"prompt"}]}}' \
    '{"type":"assistant","message":{"content":[{"type":"text","text":"transcript response"}]}}' \
    > "$TRANSCRIPT_FILE"

assert_eq "extracts latest human prompt" "latest prompt" \
    "$(extract_last_user_prompt "$TRANSCRIPT_FILE")"
assert_eq "extracts last assistant response" "transcript response" \
    "$(extract_last_assistant_response "$TRANSCRIPT_FILE")"
assert_eq "missing transcript returns empty prompt" "" \
    "$(extract_last_user_prompt "$TRANSCRIPT_FILE.missing")"
assert_eq "truncates text to requested length" "1234567..." \
    "$(truncate_text '123456789012' 10)"

printf '%s\n' \
    '{"type":"user","message":{"content":null}}' \
    '{"type":"user","message":{}}' \
    '{"type":"user","message":{"content":42}}' \
    '{"type":"assistant","message":{"content":null}}' \
    '{"type":"assistant","message":{}}' \
    '{"type":"assistant","message":{"content":{"type":"text","text":"ignored"}}}' \
    '{"type":"user","message":{"content":[{"type":"text","text":null},{"type":"text","text":17},{"type":"tool_result","content":"ignored"},{"type":"text","text":"valid"},{"type":"text","text":"user"}]}}' \
    '{"type":"assistant","message":{"content":"assistant string"}}' \
    '{"type":"user","message":{"content":false}}' \
    '{"type":"assistant","message":{"content":99}}' \
    > "$CONTENT_TYPE_TRANSCRIPT_FILE"

assert_eq "skips invalid user content and joins only string text blocks" \
    "valid user" "$(extract_last_user_prompt "$CONTENT_TYPE_TRANSCRIPT_FILE")"
assert_eq "extracts assistant string content after invalid messages" \
    "assistant string" \
    "$(extract_last_assistant_response "$CONTENT_TYPE_TRANSCRIPT_FILE")"

printf '%s\n' \
    '{"type":"assistant","message":{"content":[{"type":"text","text":null},{"type":"text","text":5},{"type":"tool_use","text":"ignored"},{"type":"text","text":"valid"},{"type":"text","text":"assistant"}]}}' \
    '{"type":"assistant","message":{"content":[{"type":"tool_result","content":"ignored"}]}}' \
    > "$ASSISTANT_BLOCK_TRANSCRIPT_FILE"

assert_eq "assistant ignores invalid blocks and trailing tool-only messages" \
    "valid assistant" \
    "$(extract_last_assistant_response "$ASSISTANT_BLOCK_TRANSCRIPT_FILE")"

printf '%s\n' 'not-json' > "$MALFORMED_TRANSCRIPT_FILE"
MALFORMED_USER=$(extract_last_user_prompt "$MALFORMED_TRANSCRIPT_FILE")
MALFORMED_USER_STATUS=$?
MALFORMED_ASSISTANT=$(extract_last_assistant_response "$MALFORMED_TRANSCRIPT_FILE")
MALFORMED_ASSISTANT_STATUS=$?
assert_eq "malformed transcript returns empty prompt" "" "$MALFORMED_USER"
assert_eq "malformed prompt extraction exits 0" "0" "$MALFORMED_USER_STATUS"
assert_eq "malformed transcript returns empty response" "" "$MALFORMED_ASSISTANT"
assert_eq "malformed response extraction exits 0" "0" "$MALFORMED_ASSISTANT_STATUS"

assert_eq "truncate max 0 is empty" "" "$(truncate_text 'abcdef' 0)"
assert_eq "truncate max 1 stays within bound" "." "$(truncate_text 'abcdef' 1)"
assert_eq "truncate max 2 stays within bound" ".." "$(truncate_text 'abcdef' 2)"
assert_eq "truncate max 3 stays within bound" "..." "$(truncate_text 'abcdef' 3)"
assert_eq "truncate max 4 stays within bound" "a..." "$(truncate_text 'abcdef' 4)"

echo ""
echo "--- CodeAgent Stop routing ---"

export WARP_CLI_AGENT_PROTOCOL_VERSION=1
export WARP_CLIENT_VERSION="v0.2026.04.01.08.00.stable_00"
export WARP_TERMINAL_DEVICE="$TTY_FILE"

STOP_INPUT=$(jq -nc \
    --arg transcript_path "$TRANSCRIPT_FILE" \
    '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path,stop_hook_active:false,last_assistant_message:"CodeAgent final response"}')
run_hook "on-stop.sh" "$STOP_INPUT"
assert_hook_call_silent "Stop"
STOP_BODY=$(extract_structured_osc_payload "$HOOK_OSC")
STOP_FRAME_STATUS=$?
assert_eq "Stop has valid structured OSC framing" "0" "$STOP_FRAME_STATUS"
assert_json_field "Stop sends latest user prompt" "$STOP_BODY" \
    ".query" "latest prompt"
assert_json_field "Stop prefers last_assistant_message" "$STOP_BODY" \
    ".response" "CodeAgent final response"

run_hook "on-stop.sh" \
    '{"session_id":"s1","cwd":"/tmp/proj","stop_hook_active":true}'
assert_hook_call_silent "active Stop hook"
assert_eq "active Stop hook emits nothing" "" "$HOOK_OSC"

run_hook "on-stop-failure.sh" \
    '{"session_id":"s1","cwd":"/tmp/proj","error":"rate_limit","last_assistant_message":"Try again later"}'
assert_hook_call_silent "StopFailure"
FAILURE_BODY=$(extract_structured_osc_payload "$HOOK_OSC")
FAILURE_FRAME_STATUS=$?
assert_eq "StopFailure has valid structured OSC framing" \
    "0" "$FAILURE_FRAME_STATUS"
assert_json_field "StopFailure sends CodeAgent error type" "$FAILURE_BODY" \
    ".error_type" "rate_limit"
assert_json_field "StopFailure sends CodeAgent error message" "$FAILURE_BODY" \
    ".response" "Try again later"

run_hook "on-permission-request.sh" 'not-json'
assert_hook_call_silent "invalid permission input"
PERMISSION_BODY=$(extract_structured_osc_payload "$HOOK_OSC")
PERMISSION_FRAME_STATUS=$?
assert_eq "invalid permission input has valid structured OSC framing" \
    "0" "$PERMISSION_FRAME_STATUS"
assert_json_field "invalid permission input falls back to an empty object" \
    "$PERMISSION_BODY" '.tool_input == {}' "true"

for FALLBACK_CASE in missing empty null; do
    case "$FALLBACK_CASE" in
        missing)
            FALLBACK_INPUT=$(jq -nc --arg transcript_path "$TRANSCRIPT_FILE" \
                '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path,stop_hook_active:false}')
            ;;
        empty)
            FALLBACK_INPUT=$(jq -nc --arg transcript_path "$TRANSCRIPT_FILE" \
                '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path,stop_hook_active:false,last_assistant_message:""}')
            ;;
        null)
            FALLBACK_INPUT=$(jq -nc --arg transcript_path "$TRANSCRIPT_FILE" \
                '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path,stop_hook_active:false,last_assistant_message:null}')
            ;;
    esac
    run_hook "on-stop.sh" "$FALLBACK_INPUT"
    assert_hook_call_silent "Stop with $FALLBACK_CASE last_assistant_message"
    FALLBACK_BODY=$(extract_structured_osc_payload "$HOOK_OSC")
    FALLBACK_FRAME_STATUS=$?
    assert_eq "Stop with $FALLBACK_CASE response has valid structured OSC framing" \
        "0" "$FALLBACK_FRAME_STATUS"
    assert_json_field "Stop with $FALLBACK_CASE response sends latest prompt" \
        "$FALLBACK_BODY" ".query" "latest prompt"
    assert_json_field "Stop with $FALLBACK_CASE response uses transcript fallback" \
        "$FALLBACK_BODY" ".response" "transcript response"
done

MALFORMED_STOP_INPUT=$(jq -nc \
    --arg transcript_path "$MALFORMED_TRANSCRIPT_FILE" \
    '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path,stop_hook_active:false}')
run_hook "on-stop.sh" "$MALFORMED_STOP_INPUT"
assert_hook_call_silent "Stop with malformed transcript"
MALFORMED_STOP_BODY=$(extract_structured_osc_payload "$HOOK_OSC")
MALFORMED_STOP_FRAME_STATUS=$?
assert_eq "Stop with malformed transcript has valid structured OSC framing" \
    "0" "$MALFORMED_STOP_FRAME_STATUS"
assert_json_field "Stop with malformed transcript has empty query" \
    "$MALFORMED_STOP_BODY" ".query" ""
assert_json_field "Stop with malformed transcript has empty response" \
    "$MALFORMED_STOP_BODY" ".response" ""

DEFAULT_FAILURE_INPUT=$(jq -nc --arg transcript_path "$TRANSCRIPT_FILE" \
    '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path}')
run_hook "on-stop-failure.sh" "$DEFAULT_FAILURE_INPUT"
assert_hook_call_silent "StopFailure without error fields"
DEFAULT_FAILURE_BODY=$(extract_structured_osc_payload "$HOOK_OSC")
DEFAULT_FAILURE_FRAME_STATUS=$?
assert_eq "StopFailure defaults have valid structured OSC framing" \
    "0" "$DEFAULT_FAILURE_FRAME_STATUS"
assert_json_field "StopFailure defaults error type" "$DEFAULT_FAILURE_BODY" \
    ".error_type" "unknown"
assert_json_field "StopFailure defaults response" "$DEFAULT_FAILURE_BODY" \
    ".response" "Task failed"

unset WARP_CLI_AGENT_PROTOCOL_VERSION WARP_CLIENT_VERSION
export TERM_PROGRAM=WarpTerminal
LEGACY_STOP_INPUT=$(jq -nc --arg transcript_path "$TRANSCRIPT_FILE" \
    '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path,stop_hook_active:false}')
run_hook "on-stop.sh" "$LEGACY_STOP_INPUT"
assert_hook_call_silent "legacy Stop"
printf -v EXPECTED_LEGACY_STOP_OSC '\033]777;notify;%s;%s\007' \
    "CodeAgent" '"latest prompt" → transcript response'
assert_eq "legacy Stop writes exact legacy OSC" \
    "$EXPECTED_LEGACY_STOP_OSC" "$HOOK_OSC"

cleanup_codeagent_stop_test_files
trap - EXIT

echo ""
echo "=== CodeAgent-only branding ==="

BRAND_PATTERN='claude|anthropic|(^|[^[:alnum:]_])oz([^[:alnum:]_]|$)'

assert_eq "brand pattern detects standalone Oz" \
    "Oz Cloud Agent Support" \
    "$(printf '%s\n' 'Oz Cloud Agent Support' | grep -i -E "$BRAND_PATTERN")"
assert_eq "brand pattern detects Anthropic" \
    "Anthropic integration" \
    "$(printf '%s\n' 'Anthropic integration' | grep -i -E "$BRAND_PATTERN")"

BRAND_MATCHES=$(
    grep -R -n -i -E "$BRAND_PATTERN" \
        "$REPO_ROOT/README.md" \
        "$REPO_ROOT/.cac-plugin" \
        "$PLUGIN_ROOT/.cac-plugin" \
        "$PLUGIN_ROOT/hooks" \
        "$PLUGIN_ROOT/scripts" \
        2>&1
)
BRAND_SCAN_STATUS=$?
assert_eq "runtime brand scan reports no matches" "1" "$BRAND_SCAN_STATUS"
assert_eq "runtime brand scan has no output" "" "$BRAND_MATCHES"

# --- Summary ---

echo ""
echo "=== Results: $PASSED passed, $FAILED failed ==="

if [ "$FAILED" -gt 0 ]; then
    exit 1
fi

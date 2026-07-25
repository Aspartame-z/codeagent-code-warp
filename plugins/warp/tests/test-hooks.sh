#!/bin/bash
# Tests for the Warp Claude Code plugin hook scripts.
#
# Validates that each hook script produces correctly structured JSON payloads
# by piping mock Claude Code hook input into the scripts and checking the output.
#
# Usage: ./tests/test-hooks.sh
#
# Since the hook scripts write OSC sequences to /dev/tty (not stdout),
# we test build-payload.sh directly — it's the shared JSON construction logic
# that all hook scripts use.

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
    assert_json_field "hook commands use CodeAgent plugin root" "$(cat "$HOOKS_PATH")" '[.hooks[][] | .hooks[] | .command | startswith("${CODEAGENT3_PLUGIN_ROOT}/")] | all' "true"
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
    --arg summary "Claude is waiting for your input")
assert_json_field "event is idle_prompt" "$PAYLOAD" ".event" "idle_prompt"
assert_json_field "summary present" "$PAYLOAD" ".summary" "Claude is waiting for your input"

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
# We override /dev/tty writes since they'd fail in CI.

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
TTY_FILE=$(mktemp)

cleanup_codeagent_stop_test_files() {
    rm -f "$TRANSCRIPT_FILE" "$TTY_FILE"
    unset WARP_CLI_AGENT_PROTOCOL_VERSION WARP_CLIENT_VERSION \
        WARP_TERMINAL_DEVICE
}
trap cleanup_codeagent_stop_test_files EXIT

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

echo ""
echo "--- CodeAgent Stop routing ---"

export WARP_CLI_AGENT_PROTOCOL_VERSION=1
export WARP_CLIENT_VERSION="v0.2026.04.01.08.00.stable_00"
export WARP_TERMINAL_DEVICE="$TTY_FILE"

printf '%s' "$(jq -nc \
    --arg transcript_path "$TRANSCRIPT_FILE" \
    '{session_id:"s1",cwd:"/tmp/proj",transcript_path:$transcript_path,stop_hook_active:false,last_assistant_message:"CodeAgent final response"}')" \
    | bash "$HOOK_DIR/on-stop.sh"
STOP_OSC=$(cat "$TTY_FILE")
case "$STOP_OSC" in *'"query":"latest prompt"'*) STOP_QUERY_OK=true ;; *) STOP_QUERY_OK=false ;; esac
case "$STOP_OSC" in *'"response":"CodeAgent final response"'*) STOP_RESPONSE_OK=true ;; *) STOP_RESPONSE_OK=false ;; esac
assert_eq "Stop sends latest user prompt" "true" "$STOP_QUERY_OK"
assert_eq "Stop prefers last_assistant_message" "true" "$STOP_RESPONSE_OK"

: > "$TTY_FILE"
printf '%s' '{"session_id":"s1","cwd":"/tmp/proj","stop_hook_active":true}' \
    | bash "$HOOK_DIR/on-stop.sh"
assert_eq "active Stop hook emits nothing" "" "$(cat "$TTY_FILE")"

: > "$TTY_FILE"
printf '%s' '{"session_id":"s1","cwd":"/tmp/proj","error":"rate_limit","last_assistant_message":"Try again later"}' \
    | bash "$HOOK_DIR/on-stop-failure.sh"
FAILURE_OSC=$(cat "$TTY_FILE")
case "$FAILURE_OSC" in *'"error_type":"rate_limit"'*) FAILURE_TYPE_OK=true ;; *) FAILURE_TYPE_OK=false ;; esac
case "$FAILURE_OSC" in *'"response":"Try again later"'*) FAILURE_RESPONSE_OK=true ;; *) FAILURE_RESPONSE_OK=false ;; esac
assert_eq "StopFailure sends CodeAgent error type" "true" "$FAILURE_TYPE_OK"
assert_eq "StopFailure sends CodeAgent error message" "true" "$FAILURE_RESPONSE_OK"

: > "$TTY_FILE"
printf '%s' 'not-json' | bash "$HOOK_DIR/on-permission-request.sh"
PERMISSION_OSC=$(cat "$TTY_FILE")
case "$PERMISSION_OSC" in *'"tool_input":{}'*) PERMISSION_INPUT_OK=true ;; *) PERMISSION_INPUT_OK=false ;; esac
assert_eq "invalid permission input falls back to an empty object" \
    "true" "$PERMISSION_INPUT_OK"

cleanup_codeagent_stop_test_files
trap - EXIT

# --- Summary ---

echo ""
echo "=== Results: $PASSED passed, $FAILED failed ==="

if [ "$FAILED" -gt 0 ]; then
    exit 1
fi

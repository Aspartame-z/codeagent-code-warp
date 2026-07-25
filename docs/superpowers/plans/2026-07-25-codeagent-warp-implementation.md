# CodeAgent Warp Plugin Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert the repository into a CodeAgent-only Warp notification plugin, remove `oz-harness-support`, and preserve structured and legacy Warp notifications.

**Architecture:** Keep the existing shell-hook layout and OSC 777 protocol, but move manifests to `.cac-plugin`, execute hooks through `CODEAGENT3_PLUGIN_ROOT`, emit `agent: "codeagent"`, and deliver terminal sequences through a detached ancestor terminal or console. Shared shell helpers own jq availability, transcript extraction, and OSC emission so every hook follows the same failure behavior.

**Tech Stack:** Bash, Windows PowerShell 5.1, jq, JSON plugin manifests, CodeAgent plugin CLI, Warp OSC 777

---

## File Map

- Create `.cac-plugin/marketplace.json`: CodeAgent marketplace containing only the Warp plugin.
- Create `plugins/warp/.cac-plugin/plugin.json`: CodeAgent-only Warp plugin manifest at version 3.0.0.
- Create `plugins/warp/scripts/jq-guard.sh`: shared jq availability check and SessionStart warning.
- Create `plugins/warp/scripts/transcript.sh`: shared extraction and truncation helpers for CodeAgent JSONL transcripts.
- Modify `plugins/warp/hooks/hooks.json`: fully quote all hook scripts and let the shell expand `CODEAGENT3_PLUGIN_ROOT` from the hook environment.
- Modify `plugins/warp/scripts/build-payload.sh`: identify payloads as CodeAgent.
- Modify `plugins/warp/scripts/emit-terminal-sequence.sh`: keep the test-device override and resolve detached ancestor terminals on each platform.
- Create `plugins/warp/scripts/write-windows-terminal-sequence.ps1`: attach to an ancestor Windows console and write raw OSC bytes.
- Modify `plugins/warp/scripts/warp-notify.sh`: document and use CodeAgent-compatible OSC behavior.
- Modify all `plugins/warp/scripts/on-*.sh`: apply jq guards and CodeAgent input semantics.
- Modify `plugins/warp/scripts/legacy/*.sh`: use CodeAgent wording, transcript helpers, and the shared terminal emitter.
- Modify `plugins/warp/tests/test-hooks.sh`: test repository structure, payloads, tty output, guards, transcript extraction, and routing.
- Create `plugins/warp/tests/test-windows-terminal-sequence.ps1`: inject partial native writes and verify frame retry behavior.
- Modify `README.md`: CodeAgent-only installation, operation, requirements, and uninstall instructions.
- Delete `.claude-plugin/`: remove the legacy marketplace manifest.
- Delete `plugins/warp/.claude-plugin/`: remove the legacy plugin manifest.
- Delete `plugins/oz-harness-support/`: remove the out-of-scope Oz plugin completely.

### Task 0: Preserve Hook Paths under Git Bash on Windows

**Files:**
- Modify: `plugins/warp/scripts/build-payload.sh`

- [ ] **Step 1: Record the existing failing baseline**

Run with the same Git Bash runtime CodeAgent uses on Windows:

```powershell
& 'C:\Program Files\Git\bin\bash.exe' plugins/warp/tests/test-hooks.sh
```

Expected: FAIL with `cwd extracted` rewritten from `/Users/alice/my-project` to a path below `C:/Program Files/Git`, and `transcript_path present` rewritten from `/tmp/transcript.jsonl` to the Windows temporary directory. These existing assertions are the regression tests.

- [ ] **Step 2: Prevent MSYS argument conversion at the jq process boundary**

In `plugins/warp/scripts/build-payload.sh`, prefix only the final payload-building jq process:

```bash
    MSYS2_ARG_CONV_EXCL='*' jq -nc \
        --argjson v "$protocol_version" \
        --arg agent "claude" \
        --arg event "$event" \
        --arg session_id "$session_id" \
        --arg cwd "$cwd" \
        --arg project "$project" \
        "$@" \
        '{v:$v, agent:$agent, event:$event, session_id:$session_id, cwd:$cwd, project:$project} + $ARGS.named'
```

This environment assignment is ignored harmlessly on non-MSYS platforms and prevents Git Bash from rewriting CodeAgent-provided paths before `jq.exe` receives them.

- [ ] **Step 3: Run the Windows Git Bash baseline again**

Run:

```powershell
& 'C:\Program Files\Git\bin\bash.exe' plugins/warp/tests/test-hooks.sh
```

Expected: PASS with `57 passed, 0 failed`, including the original POSIX `cwd` and `transcript_path` values.

- [ ] **Step 4: Commit the portability fix**

```bash
git add plugins/warp/scripts/build-payload.sh
git commit -m "fix: 【AI】【Codex】保留 Hook POSIX 路径"
```

### Task 1: Migrate Manifests and Remove Oz

**Files:**
- Modify: `plugins/warp/tests/test-hooks.sh`
- Create: `.cac-plugin/marketplace.json`
- Create: `plugins/warp/.cac-plugin/plugin.json`
- Delete: `.claude-plugin/marketplace.json`
- Delete: `plugins/warp/.claude-plugin/plugin.json`
- Delete: `plugins/oz-harness-support/`

- [ ] **Step 1: Add failing repository-structure tests**

Add these paths and assertions after the existing test helpers in `plugins/warp/tests/test-hooks.sh`:

```bash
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
```

Add this test block before the payload tests:

```bash
echo "=== CodeAgent plugin structure ==="

MARKETPLACE_PATH="$REPO_ROOT/.cac-plugin/marketplace.json"
PLUGIN_MANIFEST_PATH="$PLUGIN_ROOT/.cac-plugin/plugin.json"

assert_file_exists "CodeAgent marketplace exists" "$MARKETPLACE_PATH"
assert_file_exists "CodeAgent plugin manifest exists" "$PLUGIN_MANIFEST_PATH"
assert_path_absent "Claude marketplace removed" "$REPO_ROOT/.claude-plugin"
assert_path_absent "Claude plugin manifest removed" "$PLUGIN_ROOT/.claude-plugin"
assert_path_absent "Oz plugin removed" "$REPO_ROOT/plugins/oz-harness-support"

if [ -f "$MARKETPLACE_PATH" ]; then
    assert_json_field "marketplace name" "$(cat "$MARKETPLACE_PATH")" ".name" "codeagent-code-warp"
    assert_json_field "marketplace has one plugin" "$(cat "$MARKETPLACE_PATH")" ".plugins | length" "1"
    assert_json_field "marketplace plugin is warp" "$(cat "$MARKETPLACE_PATH")" ".plugins[0].name" "warp"
    assert_json_field "marketplace version is 3.0.0" "$(cat "$MARKETPLACE_PATH")" ".plugins[0].version" "3.0.0"
fi

if [ -f "$PLUGIN_MANIFEST_PATH" ]; then
    assert_json_field "plugin version is 3.0.0" "$(cat "$PLUGIN_MANIFEST_PATH")" ".version" "3.0.0"
fi
```

- [ ] **Step 2: Run the tests and confirm the structural assertions fail**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: FAIL reports missing `.cac-plugin` manifests and existing `.claude-plugin` and `plugins/oz-harness-support` paths. Existing payload tests remain green.

- [ ] **Step 3: Create the CodeAgent marketplace manifest**

Create `.cac-plugin/marketplace.json` with:

```json
{
  "name": "codeagent-code-warp",
  "metadata": {
    "description": "Official Warp terminal integration for CodeAgent"
  },
  "owner": {
    "name": "Warp",
    "url": "https://warp.dev"
  },
  "plugins": [
    {
      "name": "warp",
      "description": "Native Warp notifications when CodeAgent completes tasks or needs input",
      "source": "./plugins/warp",
      "version": "3.0.0",
      "category": "productivity",
      "tags": ["notifications", "terminal", "warp", "codeagent"]
    }
  ]
}
```

- [ ] **Step 4: Create the CodeAgent plugin manifest**

Create `plugins/warp/.cac-plugin/plugin.json` with:

```json
{
  "name": "warp",
  "description": "Warp terminal integration for CodeAgent with native notifications and session status",
  "version": "3.0.0",
  "author": {
    "name": "Warp",
    "url": "https://warp.dev"
  },
  "homepage": "https://github.com/Aspartame-z/codeagent-code-warp"
}
```

- [ ] **Step 5: Delete only the approved legacy paths**

Resolve the repository root first, verify each target is inside it, then remove exactly:

```powershell
$repoRoot = (Resolve-Path 'D:\playground\codeagent-code-warp').Path
$targets = @(
  (Join-Path $repoRoot '.claude-plugin'),
  (Join-Path $repoRoot 'plugins\warp\.claude-plugin'),
  (Join-Path $repoRoot 'plugins\oz-harness-support')
)
$targets | ForEach-Object {
  if (-not $_.StartsWith($repoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to delete path outside repository: $_"
  }
}
git rm -r -- .claude-plugin plugins/warp/.claude-plugin plugins/oz-harness-support
```

- [ ] **Step 6: Run the tests and confirm the structure is green**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: PASS with all original assertions plus the new structure assertions.

- [ ] **Step 7: Commit the manifest migration**

```bash
git add .cac-plugin plugins/warp/.cac-plugin plugins/warp/tests/test-hooks.sh
git commit -m "feat: 【AI】【Codex】迁移 CodeAgent 插件清单"
```

### Task 2: Switch Hook Roots and Payload Identity

**Files:**
- Modify: `plugins/warp/tests/test-hooks.sh`
- Modify: `plugins/warp/hooks/hooks.json`
- Modify: `plugins/warp/scripts/build-payload.sh`

- [ ] **Step 1: Change the payload expectation and add a hook-root assertion**

Replace the common payload assertion with:

```bash
assert_json_field "agent is codeagent" "$PAYLOAD" ".agent" "codeagent"
```

Add to the structure test block:

```bash
HOOKS_PATH="$PLUGIN_ROOT/hooks/hooks.json"
assert_file_exists "hooks manifest exists" "$HOOKS_PATH"
if [ -f "$HOOKS_PATH" ]; then
    assert_json_field \
        "all hooks use CodeAgent plugin root" \
        "$(cat "$HOOKS_PATH")" \
        '[.hooks[][] | .hooks[] | .command | startswith("\"$CODEAGENT3_PLUGIN_ROOT/scripts/")] | all' \
        "true"
fi
```

- [ ] **Step 2: Run the tests and verify both new assertions fail**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: FAIL because `.agent` is `claude` and hook commands use `CLAUDE_PLUGIN_ROOT`.

- [ ] **Step 3: Change the shared payload identity**

In `plugins/warp/scripts/build-payload.sh`, change the common jq arguments to:

```bash
    jq -nc \
        --argjson v "$protocol_version" \
        --arg agent "codeagent" \
        --arg event "$event" \
        --arg session_id "$session_id" \
        --arg cwd "$cwd" \
        --arg project "$project" \
        "$@" \
        '{v:$v, agent:$agent, event:$event, session_id:$session_id, cwd:$cwd, project:$project} + $ARGS.named'
```

- [ ] **Step 4: Change all seven hook commands**

In `plugins/warp/hooks/hooks.json`, preserve event names and matchers and replace every command prefix so each command follows this exact form:

```json
"command": "\"$CODEAGENT3_PLUGIN_ROOT/scripts/on-session-start.sh\""
```

Use the corresponding existing script name for each event: `on-stop.sh`, `on-notification.sh`, `on-permission-request.sh`, `on-prompt-submit.sh`, `on-post-tool-use.sh`, and `on-stop-failure.sh`.

- [ ] **Step 5: Run the tests and confirm identity and roots are green**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: PASS, including `agent is codeagent` and `all hooks use CodeAgent plugin root`.

- [ ] **Step 6: Commit the runtime identity change**

```bash
git add plugins/warp/hooks/hooks.json plugins/warp/scripts/build-payload.sh plugins/warp/tests/test-hooks.sh
git commit -m "feat: 【AI】【Codex】切换 CodeAgent Hook 身份"
```

### Task 3: Emit OSC Without Hook Stdout

**Files:**
- Modify: `plugins/warp/tests/test-hooks.sh`
- Modify: `plugins/warp/scripts/emit-terminal-sequence.sh`
- Create: `plugins/warp/scripts/write-windows-terminal-sequence.ps1`
- Modify: `plugins/warp/scripts/warp-notify.sh`
- Modify: `plugins/warp/scripts/legacy/warp-notify.sh`

- [ ] **Step 1: Replace version tests with detached-terminal tests**

Remove the version comparison, version parsing, `_supports_terminal_sequence`, and old version-variable test blocks. Keep sourcing `emit-terminal-sequence.sh`; test exact bytes and silent failure through `WARP_TERMINAL_DEVICE`, then mock `ps` to verify the nearest valid ancestor TTY, loop handling, and unsafe TTY rejection. Assert that the Windows helper exists and parses with Windows PowerShell 5.1.

```bash
echo ""
echo "--- Direct terminal emission ---"

TTY_FILE=$(mktemp)
export WARP_TERMINAL_DEVICE="$TTY_FILE"
OUTPUT=$(emit_terminal_sequence "test-seq")
assert_eq "terminal emission keeps stdout empty" "" "$OUTPUT"
assert_eq "terminal receives exact sequence" "test-seq" "$(cat "$TTY_FILE")"

OUTPUT=$(WARP_TERMINAL_DEVICE="$TTY_FILE.missing/tty" emit_terminal_sequence "ignored")
assert_eq "missing terminal device keeps stdout empty" "" "$OUTPUT"
assert_eq "missing terminal device returns success" "0" "$?"

rm -f "$TTY_FILE"
unset WARP_TERMINAL_DEVICE
```

- [ ] **Step 2: Run the tests and verify the direct-output assertions fail**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: FAIL because the current emitter ignores `WARP_TERMINAL_DEVICE` and may emit `terminalSequence` JSON.

- [ ] **Step 3: Replace the emitter implementation**

Keep an explicitly set `WARP_TERMINAL_DEVICE` as the highest-priority exact-byte output. Without an override, inspect at most 12 real ancestors on macOS/Linux and write only to a safely validated `/dev/<tty>`. On MINGW/MSYS/CYGWIN, base64 the raw bytes and invoke `write-windows-terminal-sequence.ps1` silently.

- [ ] **Step 4: Make the legacy writer use the shared emitter**

Construct the unchanged legacy OSC frame and delegate it to the shared emitter:

```bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../emit-terminal-sequence.sh"
printf -v SEQ '\033]777;notify;%s;%s\007' "$TITLE" "$BODY"
emit_terminal_sequence "$SEQ"
```

Update `plugins/warp/scripts/warp-notify.sh` comments to state that CodeAgent hook stdout never carries terminal sequences.

- [ ] **Step 5: Run the tests and confirm detached terminal behavior is green**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: PASS and no JSON appears on stdout from `emit_terminal_sequence`.

- [ ] **Step 6: Commit the OSC change**

```bash
git add plugins/warp/scripts/emit-terminal-sequence.sh plugins/warp/scripts/write-windows-terminal-sequence.ps1 plugins/warp/scripts/warp-notify.sh plugins/warp/scripts/legacy/warp-notify.sh plugins/warp/tests/test-hooks.sh
git commit -m "fix: 【AI】【Codex】使用终端设备发送 Warp OSC"
```

### Task 4: Add Shared jq Guards and Simplify SessionStart

**Files:**
- Create: `plugins/warp/scripts/jq-guard.sh`
- Modify: `plugins/warp/tests/test-hooks.sh`
- Modify: `plugins/warp/scripts/on-session-start.sh`
- Modify: `plugins/warp/scripts/on-stop.sh`
- Modify: `plugins/warp/scripts/on-stop-failure.sh`
- Modify: `plugins/warp/scripts/on-notification.sh`
- Modify: `plugins/warp/scripts/on-permission-request.sh`
- Modify: `plugins/warp/scripts/on-prompt-submit.sh`
- Modify: `plugins/warp/scripts/on-post-tool-use.sh`

- [ ] **Step 1: Add failing tests for jq detection and the CodeAgent manifest path**

Add to `plugins/warp/tests/test-hooks.sh`:

```bash
echo ""
echo "=== jq-guard.sh ==="

source "$SCRIPT_DIR/jq-guard.sh"
assert_eq "jq is available in the test environment" "0" "$(has_jq; echo $?)"
ORIGINAL_PATH="$PATH"
PATH="/definitely-missing"
assert_eq "missing jq is detected" "1" "$(has_jq; echo $?)"
PATH="$ORIGINAL_PATH"

MISSING_JQ_MESSAGE=$(missing_jq_system_message)
assert_json_field \
    "missing jq warning names CodeAgent" \
    "$MISSING_JQ_MESSAGE" \
    ".systemMessage" \
    "Warp notifications for CodeAgent require jq. Install jq with your system package manager."

SESSION_START_SCRIPT=$(cat "$SCRIPT_DIR/on-session-start.sh")
case "$SESSION_START_SCRIPT" in
    *'../.cac-plugin/plugin.json'*) SESSION_MANIFEST_OK=true ;;
    *) SESSION_MANIFEST_OK=false ;;
esac
assert_eq "SessionStart reads CodeAgent manifest" "true" "$SESSION_MANIFEST_OK"

for HOOK in \
    on-session-start.sh \
    on-stop.sh \
    on-stop-failure.sh \
    on-notification.sh \
    on-permission-request.sh \
    on-prompt-submit.sh \
    on-post-tool-use.sh; do
    HOOK_CONTENT=$(cat "$SCRIPT_DIR/$HOOK")
    case "$HOOK_CONTENT" in
        *'jq-guard.sh'*'has_jq'*) HOOK_GUARD_OK=true ;;
        *) HOOK_GUARD_OK=false ;;
    esac
    assert_eq "$HOOK uses the shared jq guard" "true" "$HOOK_GUARD_OK"
done
```

- [ ] **Step 2: Run the tests and verify the helper and manifest-path assertions fail**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: FAIL because `jq-guard.sh` does not exist and SessionStart still reads `.claude-plugin/plugin.json`.

- [ ] **Step 3: Create the jq guard helper**

Create `plugins/warp/scripts/jq-guard.sh` with:

```bash
#!/bin/bash

has_jq() {
    command -v jq >/dev/null 2>&1
}

missing_jq_system_message() {
    printf '%s\n' '{"systemMessage":"Warp notifications for CodeAgent require jq. Install jq with your system package manager."}'
}
```

- [ ] **Step 4: Apply the shared guard to every event entrypoint**

After computing `SCRIPT_DIR`, source the helper in all seven `on-*.sh` scripts:

```bash
source "$SCRIPT_DIR/jq-guard.sh"
```

In `on-session-start.sh`, add:

```bash
if ! has_jq; then
    missing_jq_system_message
    exit 0
fi
```

In the other six entrypoints, add before any legacy routing or stdin processing:

```bash
has_jq || exit 0
```

- [ ] **Step 5: Remove Claude version caching from SessionStart**

Delete the `CLAUDE_ENV_FILE`, `CLAUDE_CODE_VERSION`, and `claude --version` block. Change the version read to:

```bash
PLUGIN_VERSION=$(jq -r '.version // "unknown"' "$SCRIPT_DIR/../.cac-plugin/plugin.json" 2>/dev/null)
```

- [ ] **Step 6: Run the tests and confirm jq and SessionStart behavior is green**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: PASS, including both jq detection paths and the `.cac-plugin` assertion.

- [ ] **Step 7: Commit the dependency guard**

```bash
git add plugins/warp/scripts/jq-guard.sh plugins/warp/scripts/on-*.sh plugins/warp/tests/test-hooks.sh
git commit -m "fix: 【AI】【Codex】统一 Hook 的 jq 降级"
```

### Task 5: Use CodeAgent Stop Data and Shared Transcript Extraction

**Files:**
- Create: `plugins/warp/scripts/transcript.sh`
- Modify: `plugins/warp/tests/test-hooks.sh`
- Modify: `plugins/warp/scripts/on-stop.sh`
- Modify: `plugins/warp/scripts/on-stop-failure.sh`
- Modify: `plugins/warp/scripts/legacy/on-stop.sh`

- [ ] **Step 1: Add failing transcript helper tests**

Add to `plugins/warp/tests/test-hooks.sh`:

```bash
echo ""
echo "=== transcript.sh ==="

source "$SCRIPT_DIR/transcript.sh"
TRANSCRIPT_FILE=$(mktemp)
printf '%s\n' \
    '{"type":"user","message":{"content":"first prompt"}}' \
    '{"type":"user","message":{"content":[{"type":"tool_result","content":"ignored"}]}}' \
    '{"type":"user","message":{"content":[{"type":"text","text":"latest"},{"type":"text","text":"prompt"}]}}' \
    '{"type":"assistant","message":{"content":[{"type":"text","text":"transcript response"}]}}' \
    > "$TRANSCRIPT_FILE"

assert_eq "extracts latest human prompt" "latest prompt" "$(extract_last_user_prompt "$TRANSCRIPT_FILE")"
assert_eq "extracts last assistant response" "transcript response" "$(extract_last_assistant_response "$TRANSCRIPT_FILE")"
assert_eq "missing transcript returns empty prompt" "" "$(extract_last_user_prompt "$TRANSCRIPT_FILE.missing")"
assert_eq "truncates text to requested length" "1234567..." "$(truncate_text '123456789012' 10)"
```

- [ ] **Step 2: Add failing Stop routing tests**

Add after the existing routing tests:

```bash
echo ""
echo "--- CodeAgent Stop routing ---"

TTY_FILE=$(mktemp)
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
assert_eq "StopFailure sends CodeAgent error type" "true" "$FAILURE_TYPE_OK"

: > "$TTY_FILE"
printf '%s' 'not-json' | bash "$HOOK_DIR/on-permission-request.sh"
PERMISSION_OSC=$(cat "$TTY_FILE")
case "$PERMISSION_OSC" in *'"tool_input":{}'*) PERMISSION_INPUT_OK=true ;; *) PERMISSION_INPUT_OK=false ;; esac
assert_eq "invalid permission input falls back to an empty object" "true" "$PERMISSION_INPUT_OK"

rm -f "$TTY_FILE" "$TRANSCRIPT_FILE"
unset WARP_CLI_AGENT_PROTOCOL_VERSION WARP_CLIENT_VERSION WARP_TERMINAL_DEVICE
```

- [ ] **Step 3: Run the tests and verify transcript and Stop assertions fail**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: FAIL because `transcript.sh` does not exist and Stop does not prefer `last_assistant_message`.

- [ ] **Step 4: Create the transcript helper**

Create `plugins/warp/scripts/transcript.sh` with:

```bash
#!/bin/bash

extract_last_user_prompt() {
    local transcript_path="$1"
    [ -f "$transcript_path" ] || return 0
    jq -rs '
        [
            .[] | select(.type == "user") |
            if .message.content | type == "string" then .
            elif [.message.content[] | select(.type == "text")] | length > 0 then .
            else empty
            end
        ] | last |
        if .message.content | type == "array"
        then [.message.content[] | select(.type == "text") | .text] | join(" ")
        else .message.content // empty
        end
    ' "$transcript_path" 2>/dev/null
}

extract_last_assistant_response() {
    local transcript_path="$1"
    [ -f "$transcript_path" ] || return 0
    jq -rs '
        [.[] | select(.type == "assistant" and .message.content)] | last |
        [.message.content[] | select(.type == "text") | .text] | join(" ")
    ' "$transcript_path" 2>/dev/null
}

truncate_text() {
    local value="$1"
    local max_length="$2"
    if [ "${#value}" -gt "$max_length" ]; then
        printf '%s...\n' "${value:0:$((max_length - 3))}"
    else
        printf '%s\n' "$value"
    fi
}
```

- [ ] **Step 5: Refactor structured Stop and StopFailure**

Source `transcript.sh` from both scripts. In `on-stop.sh`, replace inline transcript parsing with:

```bash
TRANSCRIPT_PATH=$(echo "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
QUERY=$(extract_last_user_prompt "$TRANSCRIPT_PATH")
RESPONSE=$(echo "$INPUT" | jq -r '.last_assistant_message // empty' 2>/dev/null)
[ -n "$RESPONSE" ] || RESPONSE=$(extract_last_assistant_response "$TRANSCRIPT_PATH")
QUERY=$(truncate_text "$QUERY" 200)
RESPONSE=$(truncate_text "$RESPONSE" 200)
```

In `on-stop-failure.sh`, use:

```bash
TRANSCRIPT_PATH=$(echo "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
QUERY=$(truncate_text "$(extract_last_user_prompt "$TRANSCRIPT_PATH")" 200)
ERROR_TYPE=$(echo "$INPUT" | jq -r '.error // "unknown"' 2>/dev/null)
ERROR_MESSAGE=$(echo "$INPUT" | jq -r '.last_assistant_message // "Task failed"' 2>/dev/null)
```

Preserve the existing payload event names and fields.

- [ ] **Step 6: Refactor legacy Stop to use the same extraction functions**

Source `../transcript.sh`, set `PROMPT=$(extract_last_user_prompt "$TRANSCRIPT_PATH")`, and set `RESPONSE=$(extract_last_assistant_response "$TRANSCRIPT_PATH")`. Keep the legacy 50/120/175 character display limits and OSC format unchanged.

- [ ] **Step 7: Run the tests and confirm Stop behavior is green**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: PASS, including latest-prompt extraction, CodeAgent response preference, duplicate-Stop suppression, and StopFailure payload checks.

- [ ] **Step 8: Commit the Stop mapping change**

```bash
git add plugins/warp/scripts/transcript.sh plugins/warp/scripts/on-stop.sh plugins/warp/scripts/on-stop-failure.sh plugins/warp/scripts/legacy/on-stop.sh plugins/warp/tests/test-hooks.sh
git commit -m "feat: 【AI】【Codex】适配 CodeAgent Stop 数据"
```

### Task 6: Remove Claude Branding and Rewrite User Documentation

**Files:**
- Modify: `plugins/warp/tests/test-hooks.sh`
- Modify: `plugins/warp/scripts/on-session-start.sh`
- Modify: `plugins/warp/scripts/on-stop.sh`
- Modify: `plugins/warp/scripts/on-stop-failure.sh`
- Modify: `plugins/warp/scripts/on-notification.sh`
- Modify: `plugins/warp/scripts/on-permission-request.sh`
- Modify: `plugins/warp/scripts/on-prompt-submit.sh`
- Modify: `plugins/warp/scripts/on-post-tool-use.sh`
- Modify: `plugins/warp/scripts/legacy/on-session-start.sh`
- Modify: `plugins/warp/scripts/legacy/on-notification.sh`
- Modify: `plugins/warp/scripts/legacy/on-stop.sh`
- Modify: `README.md`

- [ ] **Step 1: Add a failing runtime-brand scan**

Add before the test summary in `plugins/warp/tests/test-hooks.sh`:

```bash
echo ""
echo "=== CodeAgent-only branding ==="

BRAND_MATCHES=$(
    grep -R -n -E 'Claude Code|CLAUDE_|claude-code-warp' \
        "$REPO_ROOT/README.md" \
        "$PLUGIN_ROOT/.cac-plugin" \
        "$PLUGIN_ROOT/hooks" \
        "$PLUGIN_ROOT/scripts" \
        2>/dev/null || true
)
assert_eq "runtime and README have no Claude branding" "" "$BRAND_MATCHES"
```

- [ ] **Step 2: Run the tests and verify the brand scan fails**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: FAIL and list the remaining Claude comments, legacy titles, variables, and README text.

- [ ] **Step 3: Update runtime comments and legacy titles**

Change hook comments from Claude Code to CodeAgent. Change both legacy notification titles to:

```bash
"$SCRIPT_DIR/warp-notify.sh" "CodeAgent" "$MSG"
```

Change the idle summary fixture and any visible fallback text from Claude to CodeAgent. Do not alter Warp protocol event names.

- [ ] **Step 4: Replace README with CodeAgent-only documentation**

Use this structure and commands in `README.md`:

````markdown
# CodeAgent + Warp

Warp terminal integration for CodeAgent.

## Features

- Native Warp notifications when CodeAgent completes a task, fails, needs input, or requests permission.
- Session status updates when a prompt is submitted or a tool completes.
- Legacy plain-text notifications for Warp clients without structured CLI-agent notifications.

## Installation

```bash
codeagentcli plugin marketplace add Aspartame-z/codeagent-code-warp
codeagentcli plugin install warp@codeagent-code-warp
```

Restart CodeAgent after installation so the new hooks are loaded.

## Requirements

- Warp terminal on macOS, Linux, or Windows
- CodeAgent CLI with plugin and hook support
- Bash and `jq`

## How It Works

The plugin registers SessionStart, Stop, StopFailure, Notification,
PermissionRequest, UserPromptSubmit, and PostToolUse hooks. Hook scripts map
CodeAgent event JSON to the Warp CLI-agent payload and send it through OSC 777.

Structured payloads include the negotiated protocol version, `agent: "codeagent"`,
session ID, working directory, project name, and event-specific fields.

## Configuration

Notification sounds and system notification behavior are controlled by Warp's
notification settings.

## Uninstall

```bash
codeagentcli plugin uninstall warp@codeagent-code-warp
codeagentcli plugin marketplace remove codeagent-code-warp
```

## Versioning

The plugin version is stored in `plugins/warp/.cac-plugin/plugin.json` and must
match the marketplace entry in `.cac-plugin/marketplace.json`.

## License

MIT License. See [LICENSE](LICENSE).
````

- [ ] **Step 5: Run tests and a focused residual scan**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
rg -n "Claude Code|CLAUDE_|claude-code-warp|oz-harness-support" \
    README.md .cac-plugin plugins/warp/.cac-plugin plugins/warp/hooks plugins/warp/scripts
```

Expected: the Bash suite passes; `rg` exits 1 with no matches. Historical migration names remain allowed only under `docs/superpowers`.

- [ ] **Step 6: Commit the branding and documentation change**

```bash
git add README.md plugins/warp
git commit -m "docs: 【AI】【Codex】更新 CodeAgent Warp 使用说明"
```

### Task 7: Validate with CodeAgent and Perform Final Verification

**Files:**
- Verify only; modify implementation or tests only if a verification command exposes a defect.

- [ ] **Step 1: Run the complete Bash test suite from a clean shell**

Run:

```bash
bash plugins/warp/tests/test-hooks.sh
```

Expected: exit 0 and the final summary reports zero failures.

- [ ] **Step 2: Validate the marketplace with the provided CodeAgent build**

Run from PowerShell:

```powershell
& 'D:\playground\CodeAgent\packages\codeagent\codeagentcli-dev.exe' plugin validate 'D:\playground\codeagent-code-warp'
```

Expected: exit 0 with `Validation passed`, including marketplace, plugin manifest, and hooks validation.

- [ ] **Step 3: Validate JSON and version consistency independently**

Run:

```bash
jq -e '.name == "codeagent-code-warp" and (.plugins | length == 1) and .plugins[0].version == "3.0.0"' .cac-plugin/marketplace.json
jq -e '.name == "warp" and .version == "3.0.0"' plugins/warp/.cac-plugin/plugin.json
```

Expected: both commands print `true` and exit 0.

- [ ] **Step 4: Run the final runtime residual scan**

Run:

```bash
rg -n "Claude Code|CLAUDE_|claude-code-warp|oz-harness-support" \
    README.md .cac-plugin plugins/warp/.cac-plugin plugins/warp/hooks plugins/warp/scripts
```

Expected: exit 1 with no output.

- [ ] **Step 5: Smoke-test the plugin in an interactive Warp session**

Run from Warp at the repository root:

```bash
codeagentcli --plugin-dir plugins/warp
```

Verify these actions in order:

1. SessionStart shows the Warp plugin active message.
2. Submit `Reply with done without using tools`; Warp marks the session running and then shows a completion notification.
3. Submit `Run pwd in the shell` under the default permission mode; when CodeAgent requests permission, Warp shows the permission notification.
4. Approve the command; after PostToolUse, Warp returns the session status to running and Stop produces the final notification.

Expected: all notifications are associated with a CodeAgent CLI-agent session, no hook error appears in CodeAgent, and no OSC text appears in the conversation.

- [ ] **Step 6: Inspect repository state and commits**

Run:

```bash
git diff --check upstream/main...HEAD
git status --short
git log --oneline --decorate upstream/main..HEAD
```

Expected: `git diff --check` exits 0, `git status --short` is empty, and every new commit title contains both `【AI】` and `【Codex】`.

- [ ] **Step 7: Keep the verified commit local pending user review**

Run:

```bash
git status --short --branch
git log -1 --oneline
```

Expected: the verified commit exists locally and the branch is not pushed. Do not run `gup` or create a PR until the user requests it after reviewing the complete implementation.

### Task 8: Final-review Detached Hook Remediation

**Files:**
- Modify: `plugins/warp/tests/test-hooks.sh`
- Create: `plugins/warp/tests/test-windows-terminal-sequence.ps1`
- Modify: `plugins/warp/hooks/hooks.json`
- Modify: `plugins/warp/scripts/emit-terminal-sequence.sh`
- Create: `plugins/warp/scripts/write-windows-terminal-sequence.ps1`
- Modify: `plugins/warp/scripts/legacy/warp-notify.sh`
- Modify: `README.md`
- Modify: `docs/superpowers/specs/2026-07-25-codeagent-warp-design.md`
- Modify: `docs/superpowers/plans/2026-07-25-codeagent-warp-implementation.md`

Final review established that detached CodeAgent hooks cannot rely on a controlling terminal or an inherited Windows console. It also found that replacing an unquoted plugin-root variable does not preserve a script path containing spaces.

- [x] Add exact quoted-route, shared-emitter, PowerShell parser, ancestor TTY, loop, and unsafe-device regression tests.
- [x] Run the full Git Bash suite before production edits: expected RED was `200 passed, 6 failed`.
- [x] Implement override-first output, Unix ancestor TTY resolution, Windows ancestor console attachment, and shared legacy emission.
- [x] Run the full Git Bash suite after implementation and follow-up review: final GREEN was `212 passed, 0 failed`.
- [x] Run root/plugin/installed validators, 18 shell syntax checks, PowerShell parsing, diff checks, brand scans, and manifest/version checks.
- [x] Run the formal Windows helper from a detached CodeAgent hook: Windows PowerShell returned 0 with empty stderr in 1357 ms.
- [x] Copy the plugin to a repository-local path containing spaces and verify real SessionStart, UserPromptSubmit, and Stop hook traces through `--plugin-dir`; all three returned success and the 366-byte override output had valid OSC framing.
- [x] Run the formal emitter without `WARP_TERMINAL_DEVICE`; SessionStart, UserPromptSubmit, and Stop each returned success with no hook errors.
- [x] Commit without pushing, using `fix: 【AI】【Codex】适配 CodeAgent detached Hook 终端`.
- [x] Add RED regressions for shell-metacharacter plugin roots, Toolhelp/cache contracts, and gated Windows runtime behavior: the ordinary suite reported `211 passed, 12 failed`; the gated suite reported `215 passed, 17 failed`.
- [x] Change all seven commands to expand `$CODEAGENT3_PLUGIN_ROOT` from the hook environment after shell parsing, so spaces, `$()`, and backticks remain literal path characters.
- [x] Replace per-ancestor CIM queries with one Toolhelp32 process snapshot. Keep native compilation in-process after confirming that Application Control rejects a generated DLL in the user-writable plugin data directory; do not bypass that control with byte-loaded executable caches.
- [x] Add RED regressions for asynchronous transport hooks and partial Windows writes: the suite reported `222 passed, 4 failed`.
- [x] Mark `Notification`, `PermissionRequest`, `UserPromptSubmit`, and `PostToolUse` asynchronous. Keep `SessionStart` synchronous for `systemMessage`, and keep `Stop`/`StopFailure` synchronous for final delivery.
- [x] Continue partial writes on the same console handle and never retry the full frame against another ancestor after any bytes were emitted.
- [x] Run the gated suite after remediation: `246 passed, 0 failed`; five independent production helper runs completed in 304/293/290/299/296 ms, with a median below 700 ms and every run below 2500 ms.
- [x] Run a real CodeAgent session from a plugin directory containing spaces and poll `WARP_TERMINAL_DEVICE`: capture `session_start`, `prompt_submit`, `tool_complete`, and `stop`; confirm `UserPromptSubmit` and `PostToolUse:Read` are backgrounded and both finish with exit code 0.

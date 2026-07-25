# CodeAgent Warp 适配 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将 warp 插件从 Claude Code 适配改造为 CodeAgent，使其在 Warp 终端中运行 CodeAgent 时提供相同的原生通知与会话状态集成。

**Architecture:** CodeAgent 的 hook 系统与 Claude Code 同源兼容，hook 业务逻辑不动；改造集中在路径/环境变量名替换（`CLAUDE_*`→`CODEAGENT3_*`）、OSC 投递简化（codeagent 无 `terminalSequence` 字段，统一 `/dev/tty`）、移除 legacy 回退与 Oz 插件、更新元数据与文档。

**Tech Stack:** Bash hook 脚本、jq、OSC 777 转义序列、CodeAgent 插件格式（plugin.json/hooks.json/marketplace.json）。

## Global Constraints

- 只支持 CodeAgent，不保留 Claude Code 兼容。
- 通知 payload `agent` 字段保持 `"claude"`（Warp 协议兼容）。
- marketplace `name` = `codeagent-code-warp`，插件名保留 `warp`。
- plugin.json `author` 保持 Warp（原维护者）。
- 版本号重置为 `1.0.0`（marketplace warp 条目与 plugin.json 均如此）。
- 仓库 fork remote：`https://github.com/Aspartame-z/codeagent-code-warp`。
- 提交信息 title 加【AI】前缀，commit message 简短含有效信息。
- 当前分支：`feat/codeagent-support`（已创建）。

---

### Task 1: 更新 hooks.json 插件根变量

**Files:**
- Modify: `plugins/warp/hooks/hooks.json`

**Interfaces:**
- Produces: hooks.json 中所有 hook 命令改用 `${CODEAGENT3_PLUGIN_ROOT}`，codeagent 的 hook 执行器（`utils/hooks.ts`）会将其替换为插件安装根路径。

- [ ] **Step 1: 替换变量**

将 `plugins/warp/hooks/hooks.json` 中全部 7 处 `${CLAUDE_PLUGIN_ROOT}` 替换为 `${CODEAGENT3_PLUGIN_ROOT}`。可用以下命令验证替换彻底：

```bash
grep -c "CLAUDE_PLUGIN_ROOT" plugins/warp/hooks/hooks.json
```
Expected: `0`

```bash
grep -c "CODEAGENT3_PLUGIN_ROOT" plugins/warp/hooks/hooks.json
```
Expected: `7`

- [ ] **Step 2: 确认 JSON 合法**

Run: `jq . plugins/warp/hooks/hooks.json > /dev/null && echo OK`
Expected: `OK`

- [ ] **Step 3: Commit**

```bash
git add plugins/warp/hooks/hooks.json
git commit -m "fix: 【AI】hooks.json 改用 CODEAGENT3_PLUGIN_ROOT"
```

---

### Task 2: 简化 should-use-structured.sh 及其测试

**Files:**
- Modify: `plugins/warp/scripts/should-use-structured.sh`
- Modify: `plugins/warp/tests/test-hooks.sh:146-197`

**Interfaces:**
- Produces: `should_use_structured()` 仅依据 `WARP_CLI_AGENT_PROTOCOL_VERSION` 是否设置返回 0（true）/1（false）；移除 `WARP_CLIENT_VERSION` 与 `LAST_BROKEN_*` 门控。

- [ ] **Step 1: 更新测试为新预期**

替换 `plugins/warp/tests/test-hooks.sh` 中 `=== should-use-structured.sh ===` 段落（原 146-197 行，从 `echo ""` `echo "=== should-use-structured.sh ==="` 到该段末尾 `unset WARP_CLI_AGENT_PROTOCOL_VERSION` 与 `unset WARP_CLIENT_VERSION`）为：

```bash
echo ""
echo "=== should-use-structured.sh ==="

source "$SCRIPT_DIR/../scripts/should-use-structured.sh"

echo ""
echo "--- No protocol version → not structured ---"
unset WARP_CLI_AGENT_PROTOCOL_VERSION
should_use_structured
assert_eq "no protocol version returns false" "1" "$?"

echo ""
echo "--- Protocol set → structured ---"
export WARP_CLI_AGENT_PROTOCOL_VERSION=1
should_use_structured
assert_eq "protocol version set returns true" "0" "$?"

# Clean up
unset WARP_CLI_AGENT_PROTOCOL_VERSION
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash plugins/warp/tests/test-hooks.sh 2>&1 | tail -20`
Expected: 有断言失败（旧逻辑在 `WARP_CLIENT_VERSION` 未设置时即使 protocol 已设置也返回 false，与新预期「Protocol set → true」冲突）。

- [ ] **Step 3: 简化实现**

将 `plugins/warp/scripts/should-use-structured.sh` 全文替换为：

```bash
#!/bin/bash
# Determines whether the current Warp build supports structured CLI agent notifications.
#
# Usage:
#   source "$SCRIPT_DIR/should-use-structured.sh"
#   if should_use_structured; then
#       # ... send structured notification
#   else
#       # ... exit silently
#   fi
#
# Returns 0 (true) when Warp advertises structured CLI agent notifications
# (WARP_CLI_AGENT_PROTOCOL_VERSION set), 1 (false) otherwise.

should_use_structured() {
    [ -n "${WARP_CLI_AGENT_PROTOCOL_VERSION:-}" ]
}
```

- [ ] **Step 4: 运行测试确认通过**

Run: `bash plugins/warp/tests/test-hooks.sh 2>&1 | tail -20`
Expected: should-use-structured 段全部 ✓（注意：此时 emit-terminal-sequence 段仍会失败，因为尚未改造，属预期，看 should-use-structured 段即可）。

- [ ] **Step 5: Commit**

```bash
git add plugins/warp/scripts/should-use-structured.sh plugins/warp/tests/test-hooks.sh
git commit -m "refactor: 【AI】简化 should-use-structured 仅判断协议版本"
```

---

### Task 3: 简化 emit-terminal-sequence.sh 及其测试

**Files:**
- Modify: `plugins/warp/scripts/emit-terminal-sequence.sh`
- Modify: `plugins/warp/scripts/warp-notify.sh:1-11`（头部注释）
- Modify: `plugins/warp/tests/test-hooks.sh`（emit-terminal-sequence 段）

**Interfaces:**
- Produces: `emit_terminal_sequence <seq>` 将 OSC 序列写入 `/dev/tty`（不可用则静默放弃）；不再输出 `terminalSequence` JSON。

- [ ] **Step 1: 更新测试为新预期**

替换 `plugins/warp/tests/test-hooks.sh` 中 `=== emit-terminal-sequence.sh ===` 段落（从 `echo ""` `echo "=== emit-terminal-sequence.sh ==="` 到 `unset CLAUDE_CODE_VERSION` 之后、`# --- Routing tests ---` 之前）为：

```bash
echo ""
echo "=== emit-terminal-sequence.sh ==="

source "$SCRIPT_DIR/../scripts/emit-terminal-sequence.sh"

echo ""
echo "--- emit_terminal_sequence ---"

# Empty input is a no-op and returns success.
emit_terminal_sequence ""
assert_eq "empty sequence returns 0" "0" "$?"

# Non-empty sequence writes to /dev/tty (or silently gives up in CI without a tty).
emit_terminal_sequence $'\033]777;notify;title;body\007'
assert_eq "non-empty sequence returns 0" "0" "$?"
```

- [ ] **Step 2: 运行测试确认旧版本测试已移除**

Run: `bash plugins/warp/tests/test-hooks.sh 2>&1 | tail -25`
Expected: 不再出现 `_version_at_least`/`_parse_cc_version`/`_supports_terminal_sequence`/`terminalSequence` 相关断言；新两条 `emit_terminal_sequence` 断言可能已通过（新断言较宽松，旧实现也返回 0）。确认无残留旧测试报错即可进入 Step 3。

- [ ] **Step 3: 简化实现**

将 `plugins/warp/scripts/emit-terminal-sequence.sh` 全文替换为：

```bash
#!/bin/bash
# Emits an OSC terminal escape sequence by writing it to /dev/tty.
#
# CodeAgent hooks do not support a `terminalSequence` stdout field, and hook
# stdout is parsed as JSON (unknown fields are stripped, raw OSC text would
# fail to parse). /dev/tty is therefore the only reliable delivery path.
#
# Usage:
#   source "$SCRIPT_DIR/emit-terminal-sequence.sh"
#   SEQ=$(printf '\033]777;notify;%s;%s\007' "$TITLE" "$BODY")
#   emit_terminal_sequence "$SEQ"

emit_terminal_sequence() {
    local seq="$1"
    [ -z "$seq" ] && return 0
    printf '%s' "$seq" > /dev/tty 2>/dev/null || true
}
```

- [ ] **Step 4: 更新 warp-notify.sh 头部注释**

将 `plugins/warp/scripts/warp-notify.sh` 第 1-11 行的头部注释替换为：

```bash
#!/bin/bash
# Warp notification utility using OSC escape sequences
# Usage: warp-notify.sh <title> <body>
#
# For structured Warp notifications, title should be "warp://cli-agent"
# and body should be a JSON string matching the cli-agent notification schema.
#
# The OSC 777 sequence is delivered to the terminal via /dev/tty.
```

（保留其后 `SCRIPT_DIR=...`、`source` 行与函数体不变。）

- [ ] **Step 5: 运行测试确认通过**

Run: `bash plugins/warp/tests/test-hooks.sh 2>&1 | tail -25`
Expected: emit-terminal-sequence 段全部 ✓。

- [ ] **Step 6: Commit**

```bash
git add plugins/warp/scripts/emit-terminal-sequence.sh plugins/warp/scripts/warp-notify.sh plugins/warp/tests/test-hooks.sh
git commit -m "refactor: 【AI】emit-terminal-sequence 改用 /dev/tty 投递"
```

---

### Task 4: 精简 on-session-start.sh

**Files:**
- Modify: `plugins/warp/scripts/on-session-start.sh`

**Interfaces:**
- Consumes: Task 2 的 `should_use_structured`、Task 3 的 `emit_terminal_sequence`（经 warp-notify.sh）、`build_payload`。
- Produces: SessionStart hook 不再做版本检测、不引用 legacy；直接读 plugin.json 版本并发送结构化通知。

- [ ] **Step 1: 全文替换实现**

将 `plugins/warp/scripts/on-session-start.sh` 全文替换为：

```bash
#!/bin/bash
# Hook script for CodeAgent SessionStart event
# Emits the plugin version so Warp can track it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/should-use-structured.sh"

# Structured notifications require a Warp build that supports them.
if ! should_use_structured; then
    exit 0
fi

if ! command -v jq &>/dev/null; then
    cat << 'EOF'
{
  "systemMessage": "🚨 Warp notifications require jq! Install it with your system package manager (e.g. brew install jq, apt install jq) 🚨"
}
EOF
    exit 0
fi
source "$SCRIPT_DIR/build-payload.sh"

# Read hook input from stdin
INPUT=$(cat)

# Read plugin version from plugin.json
PLUGIN_VERSION=$(jq -r '.version // "unknown"' "$SCRIPT_DIR/../.claude-plugin/plugin.json" 2>/dev/null)

# Emit structured notification with plugin version so Warp can track it
BODY=$(build_payload "$INPUT" "session_start" \
    --arg plugin_version "$PLUGIN_VERSION")
"$SCRIPT_DIR/warp-notify.sh" "warp://cli-agent" "$BODY"
```

- [ ] **Step 2: 移除 SessionStart legacy routing 测试**

Task 4 之后 `on-session-start.sh` 不再有 legacy 回退，`SessionStart legacy routing` 测试会失败，故在此一并移除。

在 `plugins/warp/tests/test-hooks.sh` 的 `# --- Routing tests ---` 段落中，删除以下块（从 `--- SessionStart routing ---` 到其 `assert_eq "legacy Warp shows active message" ...` 结束，含其后一个空 `echo ""`）：

```bash
echo ""
echo "--- SessionStart routing ---"

# Legacy Warp (TERM_PROGRAM=WarpTerminal, no protocol version)
OUTPUT=$(TERM_PROGRAM=WarpTerminal bash "$HOOK_DIR/on-session-start.sh" < /dev/null 2>/dev/null)
SYS_MSG=$(echo "$OUTPUT" | jq -r '.systemMessage // empty' 2>/dev/null)
assert_eq "legacy Warp shows active message" \
    "🔔 Warp plugin active. You'll receive native Warp notifications when tasks complete or input is needed." \
    "$SYS_MSG"

echo ""
```

保留其后的 `# --- Modern-only hooks exit silently without protocol version ---` 段。

- [ ] **Step 3: 运行测试**

Run: `bash plugins/warp/tests/test-hooks.sh 2>&1 | tail -25`
Expected: 全部 ✓，末行 `=== Results: N passed, 0 failed ===`。

- [ ] **Step 4: Commit**

```bash
git add plugins/warp/scripts/on-session-start.sh plugins/warp/tests/test-hooks.sh
git commit -m "refactor: 【AI】on-session-start 移除版本检测与 legacy 回退"
```

---

### Task 5: 移除 on-stop.sh 与 on-notification.sh 的 legacy 回退

**Files:**
- Modify: `plugins/warp/scripts/on-stop.sh:8-12`
- Modify: `plugins/warp/scripts/on-notification.sh:8-12`

**Interfaces:**
- Produces: 这两个脚本在 `should_use_structured` 为 false 时 `exit 0`，不再 exec legacy 脚本。

- [ ] **Step 1: 修改 on-stop.sh**

将 `plugins/warp/scripts/on-stop.sh` 第 8-12 行：

```bash
# Legacy fallback for old Warp versions
if ! should_use_structured; then
    [ "$TERM_PROGRAM" = "WarpTerminal" ] && exec "$SCRIPT_DIR/legacy/on-stop.sh"
    exit 0
fi
```

替换为：

```bash
# Structured notifications require a Warp build that supports them.
if ! should_use_structured; then
    exit 0
fi
```

- [ ] **Step 2: 修改 on-notification.sh**

将 `plugins/warp/scripts/on-notification.sh` 第 8-12 行：

```bash
# Legacy fallback for old Warp versions
if ! should_use_structured; then
    [ "$TERM_PROGRAM" = "WarpTerminal" ] && exec "$SCRIPT_DIR/legacy/on-notification.sh"
    exit 0
fi
```

替换为：

```bash
# Structured notifications require a Warp build that supports them.
if ! should_use_structured; then
    exit 0
fi
```

- [ ] **Step 3: 确认无残留 legacy 引用**

Run: `grep -rn "legacy/" plugins/warp/scripts/*.sh`
Expected: 无输出（legacy 目录引用已全部移除）。

- [ ] **Step 4: 运行测试**

Run: `bash plugins/warp/tests/test-hooks.sh 2>&1 | tail -25`
Expected: 全部 ✓。

- [ ] **Step 5: Commit**

```bash
git add plugins/warp/scripts/on-stop.sh plugins/warp/scripts/on-notification.sh
git commit -m "refactor: 【AI】on-stop/on-notification 移除 legacy 回退"
```

---

### Task 6: 删除 legacy 目录与 oz-harness-support 插件

**Files:**
- Delete: `plugins/warp/scripts/legacy/`（整个目录）
- Delete: `plugins/oz-harness-support/`（整个目录）

**Interfaces:**
- Produces: 仓库仅保留 `warp` 一个插件，无 legacy 脚本。

- [ ] **Step 1: 删除 legacy 目录**

```bash
git rm -r plugins/warp/scripts/legacy
```

- [ ] **Step 2: 删除 oz-harness-support 插件**

```bash
git rm -r plugins/oz-harness-support
```

- [ ] **Step 3: 确认目录已删除**

Run: `ls plugins/warp/scripts/legacy 2>&1; ls plugins/oz-harness-support 2>&1`
Expected: 两条 "No such file or directory"（或等价错误）。

- [ ] **Step 4: Commit**

```bash
git commit -m "chore: 【AI】移除 legacy 脚本与 oz-harness-support 插件"
```

---

### Task 7: 更新 marketplace.json 与 plugin.json 元数据

**Files:**
- Modify: `.claude-plugin/marketplace.json`
- Modify: `plugins/warp/.claude-plugin/plugin.json`

**Interfaces:**
- Produces: marketplace `name`=`codeagent-code-warp`，仅含 warp 插件（version `1.0.0`）；plugin.json version `1.0.0`、description 指向 CodeAgent、homepage 指向 fork。

- [ ] **Step 1: 重写 marketplace.json**

将 `.claude-plugin/marketplace.json` 全文替换为：

```json
{
  "name": "codeagent-code-warp",
  "description": "Warp terminal integrations for CodeAgent",
  "owner": {
    "name": "Warp",
    "url": "https://warp.dev"
  },
  "plugins": [
    {
      "name": "warp",
      "description": "Native Warp notifications when CodeAgent completes tasks or needs input",
      "source": "./plugins/warp",
      "version": "1.0.0",
      "category": "productivity",
      "tags": ["notifications", "terminal", "warp", "codeagent"]
    }
  ]
}
```

- [ ] **Step 2: 确认 oz 条目已移除**

Run: `grep -c "oz-harness-support" .claude-plugin/marketplace.json`
Expected: `0`

- [ ] **Step 3: 更新 plugin.json**

将 `plugins/warp/.claude-plugin/plugin.json` 全文替换为：

```json
{
  "name": "warp",
  "description": "Warp terminal integration for CodeAgent - native notifications, and more to come",
  "version": "1.0.0",
  "author": {
    "name": "Warp",
    "url": "https://warp.dev"
  },
  "homepage": "https://github.com/Aspartame-z/codeagent-code-warp"
}
```

- [ ] **Step 4: 确认 JSON 合法**

Run: `jq . .claude-plugin/marketplace.json > /dev/null && jq . plugins/warp/.claude-plugin/plugin.json > /dev/null && echo OK`
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add .claude-plugin/marketplace.json plugins/warp/.claude-plugin/plugin.json
git commit -m "feat: 【AI】更新 marketplace/plugin 元数据为 CodeAgent"
```

---

### Task 8: 重写 README.md

**Files:**
- Modify: `README.md`

- [ ] **Step 1: 重写 README**

将 `README.md` 全文替换为：

````markdown
# CodeAgent + Warp

[Warp](https://warp.dev) terminal integration for [CodeAgent](https://github.com/Aspartame-z/codeagent-code-warp) (codeagentcli).

> This is a fork of [warpdotdev/claude-code-warp](https://github.com/warpdotdev/claude-code-warp), adapted for CodeAgent.

## Features

### 🔔 Native Notifications

Get native Warp notifications when CodeAgent:
- **Completes a task** — with a summary showing your prompt and CodeAgent's response
- **Needs your input** — when CodeAgent has been idle and is waiting for you
- **Requests permission** — when CodeAgent wants to run a tool and needs your approval

Notifications appear in Warp's notification center and as system notifications, so you can context-switch while CodeAgent works and get alerted when attention is needed.

### 📡 Session Status

The plugin keeps Warp informed of CodeAgent's current state by emitting structured events on every session transition:
- **Prompt submitted** — you sent a prompt, CodeAgent is working
- **Tool completed** — a tool call finished, CodeAgent is back to running

This powers Warp's inline status indicators for CodeAgent sessions.

## Installation

```bash
# In CodeAgent, add the marketplace
/plugin marketplace add Aspartame-z/codeagent-code-warp

# Install the Warp plugin
/plugin install warp@codeagent-code-warp
```

> ⚠️ **Important**: After installing, **restart CodeAgent or run /reload-plugins** for the plugin to activate.

Once restarted, you'll see a confirmation message and notifications will appear automatically.

## Requirements

- [Warp terminal](https://warp.dev) (macOS, Linux, or Windows)
- [CodeAgent](https://github.com/Aspartame-z/codeagent-code-warp) (codeagentcli) CLI
- `jq` for JSON parsing (install via `brew install jq` or your package manager)

## How It Works

The plugin communicates with Warp via OSC 777 escape sequences. Each hook script builds a structured JSON payload (via `build-payload.sh`) and sends it to `warp://cli-agent`, where Warp parses it to drive notifications and session UI. The OSC sequences are written to `/dev/tty`.

Payloads include a protocol version negotiated between the plugin and Warp (`min(plugin_version, warp_version)`), the session ID, working directory, and event-specific fields.

The plugin registers seven hooks:
- **SessionStart** — emits the plugin version
- **Stop** — reads the transcript to extract your prompt and CodeAgent's response, then sends a task-complete notification
- **StopFailure** — fires when CodeAgent's turn ends due to an API error
- **Notification** (`idle_prompt`) — fires when CodeAgent has been idle and needs your input
- **PermissionRequest** — fires when CodeAgent wants to run a tool, includes the tool name and a preview of its input
- **UserPromptSubmit** — fires when you submit a prompt, signaling the session is active again
- **PostToolUse** — fires when a tool call completes, signaling the session is no longer blocked

## Configuration

Notifications work out of the box. To customize Warp's notification behavior (sounds, system notifications, etc.), see [Warp's notification settings](https://docs.warp.dev/features/notifications).

## Uninstall

```bash
/plugin uninstall warp@codeagent-code-warp
/plugin marketplace remove codeagent-code-warp
```

## Versioning

The plugin version in `plugins/warp/.claude-plugin/plugin.json` is checked by the Warp client to detect outdated installations. Note: Warp's client-side `MINIMUM_PLUGIN_VERSION` check was designed for the upstream Claude Code plugin; if Warp flags this fork's version as outdated, bump the version here accordingly.

## License

MIT License — see [LICENSE](LICENSE) for details.
````

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: 【AI】重写 README 为 CodeAgent 版本"
```

---

### Task 9: 更新剩余脚本注释并清理 legacy 路由测试

**Files:**
- Modify: `plugins/warp/scripts/on-permission-request.sh:2`
- Modify: `plugins/warp/scripts/on-post-tool-use.sh:2`
- Modify: `plugins/warp/scripts/on-prompt-submit.sh:2`
- Modify: `plugins/warp/scripts/on-stop-failure.sh:2-3`
- Modify: `plugins/warp/scripts/on-stop.sh:2,26`
- Modify: `plugins/warp/scripts/on-notification.sh:2-3`

- [ ] **Step 1: 更新脚本头部注释中的 Claude Code 引用**

逐一将以下脚本第 2 行（及注明的额外行）的 `Claude Code` 替换为 `CodeAgent`，`Claude has`/`Claude's` 替换为 `CodeAgent has`/`CodeAgent's`：

- `on-permission-request.sh:2` → `# Hook script for CodeAgent PermissionRequest event`
- `on-post-tool-use.sh:2` → `# Hook script for CodeAgent PostToolUse event`
- `on-prompt-submit.sh:2` → `# Hook script for CodeAgent UserPromptSubmit event`
- `on-stop-failure.sh:2-3` → `# Hook script for CodeAgent StopFailure event` 与 `# Sends a structured Warp notification when CodeAgent's turn ends due to an API error`
- `on-stop.sh:2` → `# Hook script for CodeAgent Stop event`
- `on-stop.sh:26` → `# Small delay to allow CodeAgent to flush the current turn to the transcript file.`
- `on-notification.sh:2-3` → `# Hook script for CodeAgent Notification event (idle_prompt only)` 与 `# Sends a structured Warp notification when CodeAgent has been idle`

- [ ] **Step 2: 确认脚本中无 Claude Code 残留**

Run: `grep -rn "Claude Code\|Claude's\|Claude has" plugins/warp/scripts/*.sh`
Expected: 无输出。

- [ ] **Step 3: 运行完整测试**

Run: `bash plugins/warp/tests/test-hooks.sh`
Expected: 末行 `=== Results: N passed, 0 failed ===`，退出码 0。

- [ ] **Step 4: Commit**

```bash
git add plugins/warp/scripts
git commit -m "docs: 【AI】更新脚本注释为 CodeAgent"
```

---

### Task 10: 全量验证

- [ ] **Step 1: 运行测试套件**

Run: `bash plugins/warp/tests/test-hooks.sh; echo "exit=$?"`
Expected: 末行 `=== Results: N passed, 0 failed ===`，`exit=0`。

- [ ] **Step 2: 确认无 Claude Code / legacy / oz 残留（代码与配置）**

Run: `grep -rn "CLAUDE_PLUGIN_ROOT\|CLAUDE_ENV_FILE\|CLAUDE_CODE_VERSION\|claude --version\|Claude Code\|legacy/\|oz-harness-support\|terminalSequence" plugins .claude-plugin`
Expected: 无输出（README 合法引用上游 Claude Code plugin 不计入此检查）。

- [ ] **Step 3: 确认 JSON 合法**

Run: `jq . .claude-plugin/marketplace.json > /dev/null && jq . plugins/warp/.claude-plugin/plugin.json > /dev/null && jq . plugins/warp/hooks/hooks.json > /dev/null && echo OK`
Expected: `OK`

- [ ] **Step 4: 确认 git 状态干净**

Run: `git status --short`
Expected: 无输出（工作区干净）。

- [ ] **Step 5: 查看提交历史**

Run: `git log --oneline main..HEAD`
Expected: 看到 Task 1-9 的提交。

无需额外提交（本任务仅验证）。

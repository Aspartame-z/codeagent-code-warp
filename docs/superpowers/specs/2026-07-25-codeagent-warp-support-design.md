# 设计：将插件改造为支持 CodeAgent

日期：2026-07-25
状态：待实现
方案：B（最小外科式替换 + legacy/脚本精简）

## 1. 背景与目标

当前仓库 `codeagent-code-warp` 是 `warpdotdev/claude-code-warp` 的 fork，原插件让 Claude Code 在 Warp 终端中运行时向 Warp 发送原生通知（任务完成、需要输入、权限请求）与会话状态，通信方式为 OSC 777 转义序列，目标地址 `warp://cli-agent`。

目标：将插件改造为支持 CodeAgent（codeagentcli，Claude Code 的 fork），使 CodeAgent 在 Warp 终端中运行时获得相同的 Warp 通知与状态集成。

**范围决策（已确认）**：
- 只支持 CodeAgent，不再兼容 Claude Code（上游 warpdotdev/claude-code-warp 继续维护 Claude Code 支持）。
- 通知 payload 中 `agent` 字段保持 `"claude"`，以确保 Warp 客户端正确渲染通知（Warp 的 cli-agent 协议已能处理 "claude"）。
- 移除 `oz-harness-support` 插件（Warp Oz 云 agent 专用，与 CodeAgent 无关）。
- marketplace `name` 改为 `codeagent-code-warp`，插件名保留 `warp`。
- plugin.json `author` 保持 Warp（原维护者归属）。
- 版本号从 `1.0.0` 重新开始（作为新 fork 产线）。

## 2. 兼容性分析结论

CodeAgent 的 hook 系统与 Claude Code 完全同源，以下方面格式兼容，已逐一对照 codeagent 源码（`D:\playground\CodeAgent\packages\codeagent`）验证：

- 插件清单格式：`plugin.json`、`hooks/hooks.json`、`marketplace.json` 结构相同。
- Hook 事件名：`SessionStart`、`Stop`、`Notification`、`PermissionRequest`、`UserPromptSubmit`、`PostToolUse`、`StopFailure` 均存在。
- Hook stdin JSON 字段：`session_id`、`transcript_path`、`cwd`、`hook_event_name`、`stop_hook_active`，以及各事件特有字段（`notification_type`、`message`、`tool_name`、`tool_input`、`prompt`、`error`、`last_assistant_message`）全部一致。
- `Notification` matcher `idle_prompt` 有效（codeagent `notification_type` 含 `idle_prompt`，见 `screens/REPL.tsx`、`utils/hooks/hooksConfigManager.ts`）。
- `SessionStart` matcher `startup|resume` 有效（codeagent `source` 枚举含 startup/resume/clear/compact）。
- `StopFailure` 的 `error` 字段为字符串枚举（`SDKAssistantMessageErrorSchema` = `z.enum([...])`），非对象，与脚本 `jq -r '.error'` 兼容。
- transcript JSONL 格式一致：`{type:"user"/"assistant", message:{role, content: string | [{type:"text"|"tool_use"|"tool_result", ...}]}}`。已用 `~/.cac/projects/**/*.jsonl` 实际样本验证。

**不兼容点（需改造）**：

| # | 项 | Claude Code | CodeAgent |
|---|---|---|---|
| 1 | hook 命令中的插件根变量 | `${CLAUDE_PLUGIN_ROOT}` | `${CODEAGENT3_PLUGIN_ROOT}`（codeagent `hooks.ts` 仅替换此变量） |
| 2 | 跨 hook 环境缓存文件 | `CLAUDE_ENV_FILE` | `CODEAGENT3_ENV_FILE` |
| 3 | agent 版本检测 | `claude --version` → `CLAUDE_CODE_VERSION` | codeagent 二进制为 `codeagentcli`；且无需版本检测（见 #4） |
| 4 | OSC 序列投递 | `terminalSequence` hook stdout 字段（CC 2.1.141+）或 `/dev/tty` | codeagent **不支持** `terminalSequence`；hook stdout 按 `SyncHookJSONOutputSchema` 解析（zod 默认 strip 未知字段，原始 OSC 文本不会转发到终端），只能走 `/dev/tty` |

## 3. 改动清单

### 3.1 hooks.json

7 个 hook 命令中的 `${CLAUDE_PLUGIN_ROOT}` → `${CODEAGENT3_PLUGIN_ROOT}`。其余（事件名、matcher）不变。

### 3.2 emit-terminal-sequence.sh（大幅简化）

移除：`TERMINAL_SEQUENCE_MIN_VERSION`、`_version_at_least`、`_parse_cc_version`、`_supports_terminal_sequence`、`CLAUDE_CODE_VERSION` 分支与 `terminalSequence` JSON 输出。

简化为：

```bash
emit_terminal_sequence() {
    local seq="$1"
    [ -z "$seq" ] && return 0
    printf '%s' "$seq" > /dev/tty 2>/dev/null || true
}
```

理由：codeagent 无 `terminalSequence` 支持，`/dev/tty` 是唯一可靠投递路径。`/dev/tty` 不可用（如无 controlling tty 的 SSH 会话）时静默放弃——这是可接受的简化限制。

### 3.3 on-session-start.sh（精简）

移除 `CLAUDE_ENV_FILE` / `claude --version` / `CLAUDE_CODE_VERSION` 缓存逻辑（不再需要版本判断）。

保留：`should_use_structured` 门控、jq 存在性检查、读 `plugin.json` 版本、`build_payload` + `warp-notify`。

### 3.4 should-use-structured.sh（简化）

移除 `LAST_BROKEN_DEV/STABLE/PREVIEW` 与 `WARP_CLIENT_VERSION` 版本门控逻辑。

简化为：

```bash
should_use_structured() {
    [ -n "${WARP_CLI_AGENT_PROTOCOL_VERSION:-}" ]
}
```

理由：legacy 回退已移除，broken-build 门控针对的 Warp 版本（2026-03）已过时，简化降低维护负担。

### 3.5 所有 hook 脚本

`on-stop.sh`、`on-notification.sh`、`on-permission-request.sh`、`on-post-tool-use.sh`、`on-prompt-submit.sh`、`on-stop-failure.sh`、`on-session-start.sh`：

移除 legacy 回退分支 `if ! should_use_structured; then exec "$SCRIPT_DIR/legacy/..."; fi`，统一改为 `if ! should_use_structured; then exit 0; fi`（部分脚本已是此形式，仅需删除 legacy 目录引用注释）。

stdin JSON 解析与 `build_payload` 调用逻辑全部保留不变。

### 3.6 build-payload.sh、warp-notify.sh

不变。`agent="claude"` 保留；协议版本协商（`WARP_CLI_AGENT_PROTOCOL_VERSION`）保留。

### 3.7 移除 legacy 与 Oz

- 删除 `plugins/warp/scripts/legacy/` 目录（on-notification.sh、on-session-start.sh、on-stop.sh、warp-notify.sh）。
- 删除整个 `plugins/oz-harness-support/` 目录。
- 从 `.claude-plugin/marketplace.json` 移除 oz-harness-support 条目。

### 3.8 元数据

**`.claude-plugin/marketplace.json`**：
- `name`: `claude-code-warp` → `codeagent-code-warp`
- `description`: 更新为 CodeAgent 表述
- 移除 oz-harness-support 条目
- warp 插件 `version`: `2.2.0` → `1.0.0`

**`plugins/warp/.claude-plugin/plugin.json`**：
- `description`: "Warp terminal integration for CodeAgent - native notifications, and more to come"
- `version`: `2.2.0` → `1.0.0`
- `author`: 保持 Warp
- `homepage`: → `https://github.com/Aspartame-z/codeagent-code-warp`

### 3.9 README.md

重写为 CodeAgent 版本：
- 标题/介绍改为 CodeAgent + Warp。
- 安装命令：`/plugin marketplace add Aspartame-z/codeagent-code-warp` 与 `/plugin install warp@codeagent-code-warp`。
- 「How It Works」：更新 `${CLAUDE_PLUGIN_ROOT}` → `${CODEAGENT3_PLUGIN_ROOT}` 表述；移除 Legacy Support 与 Oz Cloud Agent Support 章节。
- 注明本仓库是 warpdotdev/claude-code-warp 的 fork。
- Requirements 中 Claude Code CLI → CodeAgent CLI。

### 3.10 测试 tests/test-hooks.sh

- `build-payload.sh` 测试保留（`agent=claude` 断言不变、协议版本协商测试不变）。
- `should-use-structured.sh` 测试简化：仅保留「无 protocol → false」「有 protocol → true」，移除 broken-build 版本门控测试。
- 移除 `emit-terminal-sequence.sh` 的版本比较/解析/`terminalSequence` 输出测试（对应函数已删）。
- 移除「SessionStart legacy routing」测试。
- 保留「modern hooks 无 protocol 时静默 exit 0」测试。

## 4. 不在范围内（YAGNI）

- 不引入 CodeAgent 版本检测（无 `terminalSequence` 需求）。
- 不为 Stop hook 启用 codeagent 的 `last_assistant_message` 优化（保留现有 transcript 解析，行为与上游一致）。
- 不新增 SessionStart `systemMessage`（原属 legacy 专属，随 legacy 一并移除）。

## 5. 风险

- **Warp `MINIMUM_PLUGIN_VERSION` 检测**：README Versioning 章节指出 Warp 客户端会用 plugin.json 版本号检测过期插件。版本重置为 `1.0.0`，若低于 Warp 当前要求的最低版本，可能触发过期提示。需知悉；如出现问题，可上调版本号或移除/调整 Versioning 章节。
- **`/dev/tty` 投递限制**：无 controlling tty 的环境下（某些 SSH/CI 场景）通知无法投递。CodeAgent 在 Warp 终端内运行时 tty 存在，目标场景不受影响。
- **`agent="claude"` 语义**：CodeAgent 通知在 Warp 侧显示为 claude agent。这是为确保 Warp 渲染而做的有意识取舍。

## 6. 验证计划

- `bash plugins/warp/tests/test-hooks.sh` 全部通过。
- 在 Warp 终端中运行 CodeAgent，确认 SessionStart/Stop/Notification/PermissionRequest/PostToolUse/UserPromptSubmit/StopFailure 各事件触发 Warp 通知中心与系统通知。
- 确认 `/plugin marketplace add` 与 `/plugin install` 在 CodeAgent 中可用。

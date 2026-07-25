# CodeAgent Warp 插件改造设计

## 背景

当前仓库源自 Claude Code 的 Warp 集成，使用 `.claude-plugin` 清单、
`${CLAUDE_PLUGIN_ROOT}` 和 Claude Code 专用的 hook 输出能力。目标是将仓库改为
仅支持 CodeAgent 的 Warp 插件，不再维持 Claude Code 兼容层，同时删除
`oz-harness-support` 插件。

CodeAgent 已支持 marketplace、plugin manifest、`hooks/hooks.json` 以及本插件使用的
`SessionStart`、`Stop`、`StopFailure`、`Notification`、`PermissionRequest`、
`UserPromptSubmit` 和 `PostToolUse` 事件。改造集中在插件身份、运行时变量、OSC 输出
方式、文档和测试，不修改 CodeAgent 源码或 Warp 通信协议。

## 目标

- 仓库只发布 CodeAgent 的 `warp` 插件。
- CodeAgent 能发现、校验、安装并执行全部 Warp hooks。
- Warp 收到的结构化 payload 使用 `agent: "codeagent"`。
- 保持任务完成、失败、等待输入、权限请求和会话状态通知能力。
- 保持不支持结构化通知的旧版 Warp 的基础通知能力。
- hook 在非 Warp 环境或终端设备不可用时安全降级，不影响 CodeAgent 会话。

## 非目标

- 不继续支持 Claude Code。
- 不修改 CodeAgent 的插件加载器或 hook 协议。
- 不修改 Warp 的 OSC 777 或 `warp://cli-agent` payload 协议版本。
- 不扩展新的 Warp 通知类型。
- 不保留 `oz-harness-support` 的任何功能或安装入口。

## 仓库结构

根 marketplace 从 `.claude-plugin/marketplace.json` 迁移到
`.cac-plugin/marketplace.json`，marketplace 名称改为 `codeagent-code-warp`。清单只包含
`warp`，删除 `oz-harness-support` 条目。

插件 manifest 从 `plugins/warp/.claude-plugin/plugin.json` 迁移到
`plugins/warp/.cac-plugin/plugin.json`。marketplace 和 plugin manifest 的版本同时提升为
`3.0.0`，用于表达从 Claude Code 插件到 CodeAgent 专用插件的破坏性变化。

`plugins/oz-harness-support` 整个目录删除。`plugins/warp` 保留现有 hooks、脚本和测试
布局，避免与 CodeAgent 已支持的插件结构产生额外差异。

## Hook 注册与运行时

`plugins/warp/hooks/hooks.json` 保留现有七个事件和 matcher，但所有命令都通过
`"$CODEAGENT3_PLUGIN_ROOT/scripts/..."` 引用脚本。CodeAgent 在 hook 子进程环境中提供该
变量，shell 在解析命令后再展开变量值，因此含空格、`$()` 或反引号字面量的插件目录既
保持为单个路径，也不会被当作新的 shell 语法执行。

SessionStart 不再探测 `claude --version`，也不再读写 `CLAUDE_ENV_FILE`。本插件不需要
跨 hook 缓存 CodeAgent 版本，因此不会向 `CODEAGENT3_ENV_FILE` 写入无用状态。

`Notification`、`PermissionRequest`、`UserPromptSubmit` 和 `PostToolUse` 只负责发送通知，
在 `hooks.json` 中设置 `async: true`，避免 Windows helper 延迟阻塞 CodeAgent 主流程。
CodeAgent 会先完整写入 stdin，再让同一个 hook shell/子进程在后台继续运行，因此异步事件
仍能读取完整 payload。`SessionStart` 保持同步以返回 `systemMessage`；`Stop` 和
`StopFailure` 保持同步，确保会话结束前完成最终通知交付。

各事件继续从 CodeAgent 提供的 stdin JSON 读取以下字段：

- 公共字段：`session_id`、`cwd`、`transcript_path`。
- `SessionStart`：`source`。
- `Stop`：`stop_hook_active`、`last_assistant_message`。
- `StopFailure`：`error`、`last_assistant_message`。
- `Notification`：`notification_type`、`message`。
- `PermissionRequest`：`tool_name`、`tool_input`。
- `UserPromptSubmit`：`prompt`。
- `PostToolUse`：`tool_name`。

## Payload 数据流

1. CodeAgent 触发 hook 并将事件 JSON 写入脚本 stdin。
2. 事件脚本提取字段并调用 `build-payload.sh`。
3. `build-payload.sh` 生成统一公共字段：协议版本、`agent: "codeagent"`、事件、会话、
   工作目录和项目名，再合并事件专属字段。
4. `warp-notify.sh` 将 JSON 包装为 `warp://cli-agent` 的 OSC 777 通知。
5. OSC 序列直接写入控制终端，不作为 hook stdout 返回。

`Stop` 在 `stop_hook_active` 为 true 时直接退出，防止递归通知。响应文本优先使用
CodeAgent 的 `last_assistant_message`；用户问题仍从 transcript 的最后一条文本型 user
消息提取。若 `last_assistant_message` 缺失，则从 transcript 提取最后一条 assistant
文本作为降级。通知中的问题和响应继续限制为 200 个字符。

`StopFailure` 使用 `error` 作为错误类型，使用 `last_assistant_message` 作为用户可读错误
信息，并从 transcript 提取最后一条用户问题。transcript 不可用时仍发送带错误类型和
错误信息的通知。

## OSC 输出与旧版 Warp

CodeAgent 当前不接受 Claude Code 的 `terminalSequence` hook JSON 字段，因此删除
Claude Code 版本比较和 `terminalSequence` stdout 降级。CodeAgent 以 detached 方式执行
hook，Unix 子进程没有 controlling terminal，Windows 子进程也不继承 console，因此
`emit-terminal-sequence.sh` 不能假设 `/dev/tty` 可用。

显式设置 `WARP_TERMINAL_DEVICE` 时，emitter 直接向该路径精确写入原始字节，用于测试和
受控覆盖。未设置时，macOS/Linux 从 hook PID 开始沿真实父 PID 链最多检查 12 层，选择
第一个通过安全格式校验的 TTY 并写入 `/dev/<tty>`。Windows Git Bash 将 OSC 的原始
UTF-8 字节编码为 base64，调用内置 Windows PowerShell helper。helper 在当前进程内编译
Win32 native methods，通过单次 `CreateToolhelp32Snapshot` 建立父 PID 映射，从最近父进程
开始逐一 attach console，通过 `CONOUT$` 写入且仅在全部字节成功写入后返回成功。helper
不把可执行 assembly 写入用户目录，也不绕过 Windows Application Control 的路径加载策略；
所有路径都保持 stdout/stderr 静默并采用 best-effort 降级。若 `WriteFile` 只写入部分字节，
helper 会在同一个 console handle 上续写剩余字节；一旦已输出部分 frame 后发生失败，不会
再向其他祖先 console 重发完整 frame，以免产生损坏或重复的 OSC 序列。

无法打开终端设备时，脚本返回成功且不写 stdout，避免 CodeAgent 将 OSC 当成 hook 文本
或无效 JSON。Warp 未声明结构化协议、Warp 版本缺失或处于已知不兼容版本时，继续进入
legacy 分支。legacy 通知复用同一 emitter，标题和协议保持不变。

## 错误处理

- 非 Warp 环境中不发送通知并成功退出。
- 缺少 `jq` 时，SessionStart 返回一次明确的 `systemMessage`；其他事件静默退出，避免
  每个 hook 重复报错。
- stdin JSON 缺少可选字段时使用空字符串、空对象或现有默认文案。
- transcript 路径为空、文件不存在或内容无法解析时，不阻止通知和 CodeAgent 会话。
- Warp 终端设备不可写时不输出无效 hook 响应，hook 仍以成功状态结束。
- `tool_input` 无法解析时按空对象处理，避免生成无效结构化 payload。

## 文档与安装

README 的产品名称、功能说明、运行原理、要求、安装、卸载和版本说明全部改为
CodeAgent。安装命令使用 CodeAgent CLI：

```bash
codeagentcli plugin marketplace add Aspartame-z/codeagent-code-warp
codeagentcli plugin install warp@codeagent-code-warp
```

卸载命令使用 `codeagentcli plugin uninstall warp@codeagent-code-warp`。README 不再描述
Claude Code 重启、`/reload-plugins` 或 Oz cloud agent。

## 测试策略

扩展 `plugins/warp/tests/test-hooks.sh`，覆盖以下行为：

- 公共 payload 使用 `agent: "codeagent"`，事件字段与 CodeAgent hook 输入正确映射。
- Warp 协议版本协商继续取插件和 Warp 声明版本的较小值。
- `Stop` 使用 `last_assistant_message`，并在 transcript 缺失或不可解析时降级。
- `stop_hook_active` 不产生重复通知。
- 结构化与 legacy 路由符合 Warp 环境变量和版本判断。
- OSC 完整写入测试终端设备，stdout 保持为空；设备不可写时仍成功退出。
- detached Unix hook 能从模拟父 PID 链解析最近的安全 TTY，并拒绝循环和非法设备名。
- Windows helper 通过 Windows PowerShell 5.1 parser；可注入回归覆盖同一句柄的部分写入
  续传，以及部分输出失败后不向其他祖先重发。gated runtime 测试执行五次独立 native
  compile 和祖先 console 写入，要求中位数低于 700 ms、每次低于 2500 ms，并逐次验证
  exit code 为 0 且 stdout/stderr 为空；真实 detached CodeAgent 会话也能发送 OSC。
- 插件目录包含空格、`$()` 和反引号字面量时，七个 hook 命令仍能成功执行且不会触发
  二次 shell 解析。
- 四个仅传输通知的高频 hook 标记为异步；需要返回 `systemMessage` 或保证最终交付的
  `SessionStart`、`Stop` 和 `StopFailure` 保持同步。
- 缺少 `jq` 和无效可选字段不会导致 hook 失败。

增加仓库结构检查，验证：

- 根目录和 `plugins/warp` 只使用 `.cac-plugin` 清单。
- marketplace 名称为 `codeagent-code-warp` 且只包含 `warp`。
- 所有 hook 命令使用 shell 延迟展开的 `$CODEAGENT3_PLUGIN_ROOT`。
- marketplace 与 plugin manifest 版本一致且均为 `3.0.0`。
- 仓库不存在 `plugins/oz-harness-support`；运行时清单、脚本和 README 中不存在 Claude
  Code 变量或产品文案。设计文档可保留迁移背景所需的历史名称。

完成实现后运行：

```bash
bash plugins/warp/tests/test-hooks.sh
codeagentcli plugin validate .
```

最后在 Warp 中以 CodeAgent 启动一次交互会话，手工验证 SessionStart、
UserPromptSubmit、PermissionRequest 和 Stop 通知能够显示，且 payload 被识别为
CodeAgent 会话。

## 完成标准

- 自动化测试和 CodeAgent plugin validate 全部通过。
- CodeAgent 能从本 marketplace 安装并加载 `warp` 插件。
- Warp 能收到 `agent: "codeagent"` 的结构化通知和旧版纯文本通知。
- 仓库不再包含 Oz 插件或 Claude Code 专用清单、变量、脚本分支和用户文档。

## Final-review remediation

最终整体审查确认原设计中的 `/dev/tty` 默认假设与 CodeAgent detached hook 模型冲突，
并确认未引用的 hook 脚本路径在含空格安装目录中会被 shell 拆分。本轮补救将终端传输
改为祖先 TTY/console 解析、统一 legacy 与 structured emitter，并将七个 hook 命令完整
引用。回归测试先得到 `200 passed, 6 failed` 的预期 RED 和 `209 passed, 0 failed` 的初始
GREEN。真实 attach 随后发现 P/Invoke 类型可见性问题，补充测试得到
`209 passed, 2 failed` 的 RED；安全自审又以 `211 passed, 1 failed` 证明内部空白 TTY
必须拒绝，最终完整 suite 为 `212 passed, 0 failed`。开发版根/插件 validator、已安装版
根 validator、18 个 shell 语法和 Windows PowerShell parser 均通过；含空格插件目录与
无 override 的真实 CodeAgent 会话三个事件均成功。内置 Windows PowerShell helper 的
生产等价测量为 1357 ms，exit code 为 0 且 stderr 为空。

Task 8 质量复审进一步确认同步 Windows helper 的 1357 ms 会累积到每个高频
`PostToolUse`，并发现双引号无法保护 CodeAgent 预替换路径中的 shell 元字符。补充回归
测试先得到普通 suite `211 passed, 12 failed`、Windows gated suite
`215 passed, 17 failed` 的预期 RED。七个命令随后改为 shell 延迟展开环境变量；Windows
实现改用单次 Toolhelp32 快照。缓存实验确认 Application Control 会阻止从用户可写目录
加载生成的 DLL；为避免绕过该策略，最终实现只在进程内编译 native methods，不持久化
assembly。后续回归以 `222 passed, 4 failed` 验证异步配置和部分写入测试会先失败，再实现
四个异步 hook、同一句柄续写以及部分输出后的禁止重试。最终 gated suite 为
`246 passed, 0 failed`；五次独立生产 helper 测量为 304/293/290/299/296 ms，中位数低于
700 ms，且每次均低于 2500 ms 自动门槛。真实 CodeAgent 从含空格的插件目录加载后，
轮询 `WARP_TERMINAL_DEVICE` 依次捕获 `session_start`、`prompt_submit`、`tool_complete` 和
`stop` frame；debug 日志确认 `UserPromptSubmit` 与 `PostToolUse:Read` 均注册为后台 hook，
两者最终 exit code 均为 0。

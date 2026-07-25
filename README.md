# CodeAgent + Warp

Warp terminal integration for CodeAgent.

## Features

- Native Warp notifications when CodeAgent completes a task, fails, needs input, or requests permission.
- Session status updates when a prompt is submitted or a tool completes.
- Legacy plain-text notifications for older Warp clients without structured CLI-agent notifications.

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
- Windows PowerShell 5.1 (included with Windows) when running on Windows

## How It Works

The plugin registers these CodeAgent hooks:

- `SessionStart`
- `Stop`
- `StopFailure`
- `Notification`
- `PermissionRequest`
- `UserPromptSubmit`
- `PostToolUse`

On modern Warp clients with structured CLI-agent notification support, all seven CodeAgent hook events are mapped to CLI-agent payloads and sent through OSC 777.

Transport-only `Notification`, `PermissionRequest`, `UserPromptSubmit`, and `PostToolUse` hooks run in the background. `SessionStart`, `Stop`, and `StopFailure` remain synchronous because they return session output or guarantee final notification delivery.

CodeAgent runs hooks as detached processes. On macOS and Linux, the plugin walks the hook's ancestor process chain to find the nearest terminal device. On Windows, its Windows PowerShell helper follows the real parent-process chain, attaches to the nearest available ancestor console, and writes the same raw OSC bytes. This transport stays silent and never uses hook stdout.

Structured payloads include the negotiated protocol version (`v`), `agent: "codeagent"`, session ID (`session_id`), working directory (`cwd`), project name (`project`), and event-specific fields.

On legacy Warp clients, only `Stop` and `Notification` send plain-text OSC 777 notifications. `SessionStart` returns an activation `systemMessage`; `PermissionRequest`, `UserPromptSubmit`, `PostToolUse`, and `StopFailure` exit silently.

## Configuration

Notification sounds and system notification behavior are controlled by [Warp's notification settings](https://docs.warp.dev/features/notifications).

## Uninstall

```bash
codeagentcli plugin uninstall warp@codeagent-code-warp
codeagentcli plugin marketplace remove codeagent-code-warp
```

## Versioning

The plugin version in `plugins/warp/.cac-plugin/plugin.json` must match the marketplace entry in `.cac-plugin/marketplace.json`.

## License

MIT License. See [LICENSE](LICENSE).

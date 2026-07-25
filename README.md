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

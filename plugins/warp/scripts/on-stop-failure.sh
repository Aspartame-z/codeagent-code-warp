#!/bin/bash
# Hook script for CodeAgent StopFailure event
# Sends a structured Warp notification when CodeAgent's turn ends due to an API error

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/jq-guard.sh"
has_jq || exit 0

source "$SCRIPT_DIR/should-use-structured.sh"

# Legacy Warp clients that don't support structured events don't get a
# stop_failure notification — they have no UI to act on it.
if ! should_use_structured; then
    exit 0
fi

source "$SCRIPT_DIR/build-payload.sh"
source "$SCRIPT_DIR/transcript.sh"

# Read hook input from stdin
INPUT=$(cat)

TRANSCRIPT_PATH=$(echo "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
QUERY=$(truncate_text "$(extract_last_user_prompt "$TRANSCRIPT_PATH")" 200)
ERROR_TYPE=$(echo "$INPUT" | jq -r '.error // "unknown"' 2>/dev/null)
ERROR_MESSAGE=$(echo "$INPUT" | jq -r '.last_assistant_message // "Task failed"' 2>/dev/null)

BODY=$(build_payload "$INPUT" "stop_failure" \
    --arg query "$QUERY" \
    --arg response "$ERROR_MESSAGE" \
    --arg error_type "$ERROR_TYPE" \
    --arg transcript_path "$TRANSCRIPT_PATH")

"$SCRIPT_DIR/warp-notify.sh" "warp://cli-agent" "$BODY"

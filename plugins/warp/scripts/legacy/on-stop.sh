#!/bin/bash
# Hook script for Claude Code Stop event
# Sends a Warp notification when Claude completes a task

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../transcript.sh"

# Read hook input from stdin
INPUT=$(cat)

# Extract transcript path from the hook input
TRANSCRIPT_PATH=$(echo "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)

# Default message
MSG="Task completed"

# Try to extract prompt and response from the transcript (JSONL format)
if [ -n "$TRANSCRIPT_PATH" ] && [ -f "$TRANSCRIPT_PATH" ]; then
    PROMPT=$(extract_last_user_prompt "$TRANSCRIPT_PATH")
    RESPONSE=$(extract_last_assistant_response "$TRANSCRIPT_PATH")
    
    if [ -n "$PROMPT" ] && [ -n "$RESPONSE" ]; then
        # Truncate prompt to 50 chars
        if [ ${#PROMPT} -gt 50 ]; then
            PROMPT="${PROMPT:0:47}..."
        fi
        # Truncate response to 120 chars
        if [ ${#RESPONSE} -gt 120 ]; then
            RESPONSE="${RESPONSE:0:117}..."
        fi
        MSG="\"${PROMPT}\" → ${RESPONSE}"
    elif [ -n "$RESPONSE" ]; then
        # Fallback to just response if no prompt found
        if [ ${#RESPONSE} -gt 175 ]; then
            RESPONSE="${RESPONSE:0:172}..."
        fi
        MSG="$RESPONSE"
    fi
fi

"$SCRIPT_DIR/warp-notify.sh" "Claude Code" "$MSG"

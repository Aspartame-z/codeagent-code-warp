#!/bin/bash

_extract_last_message_text() {
    local transcript_path="$1"
    local role="$2"
    [ -f "$transcript_path" ] || return 0
    jq -rs --arg role "$role" '
        [
            .[] | select(.type == $role) | .message.content? |
            if type == "string" then .
            elif type == "array" then
                [.[] | objects | select(.type == "text" and (.text | type) == "string") | .text] |
                join(" ")
            else empty
            end |
            select(length > 0)
        ] | last // empty
    ' "$transcript_path" 2>/dev/null || true
}

extract_last_user_prompt() {
    _extract_last_message_text "$1" "user"
}

extract_last_assistant_response() {
    _extract_last_message_text "$1" "assistant"
}

truncate_text() {
    local value="$1"
    local max_length="$2"
    if [ "$max_length" -le 0 ]; then
        printf '\n'
    elif [ "${#value}" -le "$max_length" ]; then
        printf '%s\n' "$value"
    elif [ "$max_length" -le 3 ]; then
        printf '%.*s\n' "$max_length" "..."
    else
        printf '%s...\n' "${value:0:$((max_length - 3))}"
    fi
}

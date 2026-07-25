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

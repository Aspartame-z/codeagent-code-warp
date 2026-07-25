#!/bin/bash

has_jq() {
    command -v jq >/dev/null 2>&1
}

missing_jq_system_message() {
    printf '%s\n' '{"systemMessage":"Warp notifications for CodeAgent require jq. Install jq with your system package manager."}'
}

#!/bin/bash
# Warp notification utility using OSC escape sequences
# Usage: warp-notify.sh <title> <body>

TITLE="${1:-Notification}"
BODY="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../emit-terminal-sequence.sh"

# OSC 777 format: \033]777;notify;<title>;<body>\007
printf -v SEQ '\033]777;notify;%s;%s\007' "$TITLE" "$BODY"
emit_terminal_sequence "$SEQ"

#!/bin/bash
# Warp notification utility using OSC escape sequences
# Usage: warp-notify.sh <title> <body>

TITLE="${1:-Notification}"
BODY="${2:-}"

# OSC 777 format: \033]777;notify;<title>;<body>\007
# Write directly to the terminal device as a silent best-effort notification
TERMINAL_DEVICE="${WARP_TERMINAL_DEVICE:-/dev/tty}"
printf '\033]777;notify;%s;%s\007' "$TITLE" "$BODY" 2>/dev/null > "$TERMINAL_DEVICE" || true

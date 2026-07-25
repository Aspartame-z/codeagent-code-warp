#!/bin/bash
# Writes an OSC terminal sequence without using hook stdout.

emit_terminal_sequence() {
    local seq="$1"
    local terminal_device="${WARP_TERMINAL_DEVICE:-/dev/tty}"

    [ -z "$seq" ] && return 0
    # Terminal output is best-effort and stays silent if the device is unavailable.
    printf '%s' "$seq" 2>/dev/null > "$terminal_device" || true
}

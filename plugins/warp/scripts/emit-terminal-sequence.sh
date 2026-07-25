#!/bin/bash
# Emits an OSC terminal escape sequence by writing it to /dev/tty.
#
# CodeAgent hooks do not support a `terminalSequence` stdout field, and hook
# stdout is parsed as JSON (unknown fields are stripped, raw OSC text would
# fail to parse). /dev/tty is therefore the only reliable delivery path.
#
# Usage:
#   source "$SCRIPT_DIR/emit-terminal-sequence.sh"
#   SEQ=$(printf '\033]777;notify;%s;%s\007' "$TITLE" "$BODY")
#   emit_terminal_sequence "$SEQ"

emit_terminal_sequence() {
    local seq="$1"
    [ -z "$seq" ] && return 0
    printf '%s' "$seq" 2>/dev/null > /dev/tty || true
}

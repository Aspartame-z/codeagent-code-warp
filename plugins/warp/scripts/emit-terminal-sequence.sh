#!/bin/bash
# Writes an OSC terminal sequence without using hook stdout.

_WARP_EMITTER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

_trim_ps_field() {
    local value="$1"

    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

_is_safe_terminal_name() {
    local tty="$1"
    local suffix

    case "$tty" in
        ''|'?'|/*|*'..'*|*//*|*/|*[!A-Za-z0-9._/-]*) return 1 ;;
    esac

    case "$tty" in
        pts/*)
            suffix="${tty#pts/}"
            case "$suffix" in
                ''|*[!0-9]*) return 1 ;;
            esac
            ;;
        tty*)
            suffix="${tty#tty}"
            case "$suffix" in
                ''|*[!A-Za-z0-9._-]*) return 1 ;;
            esac
            ;;
        console) ;;
        *) return 1 ;;
    esac
}

resolve_ancestor_terminal_device() {
    local current_pid="$1"
    local parent_pid tty
    local seen=' '
    local depth=0

    case "$current_pid" in
        ''|*[!0-9]*) return 0 ;;
    esac

    while [ "$depth" -lt 12 ]; do
        case "$seen" in
            *" $current_pid "*) return 0 ;;
        esac
        seen="${seen}${current_pid} "

        tty=$(ps -o tty= -p "$current_pid" 2>/dev/null)
        tty=$(_trim_ps_field "$tty")
        if _is_safe_terminal_name "$tty"; then
            printf '/dev/%s\n' "$tty"
            return 0
        fi

        parent_pid=$(ps -o ppid= -p "$current_pid" 2>/dev/null)
        parent_pid=$(_trim_ps_field "$parent_pid")
        case "$parent_pid" in
            ''|*[!0-9]*|0) return 0 ;;
        esac

        current_pid="$parent_pid"
        depth=$((depth + 1))
    done
}

_emit_windows_terminal_sequence() {
    local seq="$1"
    local helper_path encoded_sequence

    command -v base64 >/dev/null 2>&1 || return 0
    command -v cygpath >/dev/null 2>&1 || return 0
    command -v powershell.exe >/dev/null 2>&1 || return 0

    helper_path=$(cygpath -w "$_WARP_EMITTER_DIR/write-windows-terminal-sequence.ps1" 2>/dev/null) || return 0
    encoded_sequence=$(printf '%s' "$seq" | base64 | tr -d '\r\n') || return 0
    [ -n "$encoded_sequence" ] || return 0

    MSYS2_ARG_CONV_EXCL='*' powershell.exe \
        -NoProfile -NonInteractive -ExecutionPolicy Bypass \
        -File "$helper_path" -SequenceBase64 "$encoded_sequence" \
        >/dev/null 2>&1 || true
}

emit_terminal_sequence() {
    local seq="$1"
    local terminal_device platform

    [ -z "$seq" ] && return 0

    if [ "${WARP_TERMINAL_DEVICE+x}" = x ]; then
        printf '%s' "$seq" 2>/dev/null > "$WARP_TERMINAL_DEVICE" || true
        return 0
    fi

    platform=$(uname -s 2>/dev/null)
    case "$platform" in
        MINGW*|MSYS*|CYGWIN*)
            _emit_windows_terminal_sequence "$seq"
            ;;
        *)
            terminal_device=$(resolve_ancestor_terminal_device "$$")
            [ -n "$terminal_device" ] && \
                printf '%s' "$seq" 2>/dev/null > "$terminal_device" || true
            ;;
    esac

    return 0
}

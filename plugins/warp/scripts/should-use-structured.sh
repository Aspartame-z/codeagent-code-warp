#!/bin/bash
# Determines whether the current Warp build supports structured CLI agent notifications.
#
# Usage:
#   source "$SCRIPT_DIR/should-use-structured.sh"
#   if should_use_structured; then
#       # ... send structured notification
#   else
#       # ... exit silently
#   fi
#
# Returns 0 (true) when Warp advertises structured CLI agent notifications
# (WARP_CLI_AGENT_PROTOCOL_VERSION set), 1 (false) otherwise.

should_use_structured() {
    [ -n "${WARP_CLI_AGENT_PROTOCOL_VERSION:-}" ]
}

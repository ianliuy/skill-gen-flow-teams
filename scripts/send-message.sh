#!/usr/bin/env bash
# send-message.sh — Send a Teams message via teams_draft.py
# Usage: send-message.sh --mode <draft|direct|dry-run> --message-file <path> [--chat-id <id>] [--recipient <name>]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Load config
CONFIG_FILE="$PLUGIN_ROOT/config/default_config.json"

# Defaults
MODE="draft"
MESSAGE_FILE=""
CHAT_ID=""
RECIPIENT=""

# Parse args
while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode) MODE="$2"; shift 2 ;;
        --message-file) MESSAGE_FILE="$2"; shift 2 ;;
        --chat-id) CHAT_ID="$2"; shift 2 ;;
        --recipient) RECIPIENT="$2"; shift 2 ;;
        *) echo "Unknown arg: $1" >&2; exit 1 ;;
    esac
done

# Validate
if [[ -z "$MESSAGE_FILE" ]]; then
    echo "Error: --message-file is required" >&2
    exit 1
fi

if [[ ! -f "$MESSAGE_FILE" ]]; then
    echo "Error: Message file not found: $MESSAGE_FILE" >&2
    exit 1
fi

MESSAGE_CONTENT=$(cat "$MESSAGE_FILE")

# Resolve teams_draft.py path from config or env
TEAMS_DRAFT_PY="${TEAMS_DRAFT_SCRIPT:-}"
if [[ -z "$TEAMS_DRAFT_PY" && -f "$CONFIG_FILE" ]]; then
    # Try to read from config (requires python or jq)
    if command -v python3 &>/dev/null; then
        TEAMS_DRAFT_PY=$(python3 -c "import json; c=json.load(open('$CONFIG_FILE')); print(c.get('teams_draft_script',''))" 2>/dev/null || true)
    elif command -v python &>/dev/null; then
        TEAMS_DRAFT_PY=$(python -c "import json; c=json.load(open('$CONFIG_FILE')); print(c.get('teams_draft_script',''))" 2>/dev/null || true)
    fi
fi

if [[ -z "$TEAMS_DRAFT_PY" ]]; then
    echo "Error: teams_draft.py path not configured. Set TEAMS_DRAFT_SCRIPT env var or configure in config/default_config.json" >&2
    exit 1
fi

if [[ ! -f "$TEAMS_DRAFT_PY" ]]; then
    echo "Error: teams_draft.py not found at: $TEAMS_DRAFT_PY" >&2
    exit 1
fi

# Resolve draft chat ID from config if needed
if [[ "$MODE" == "draft" && -z "$CHAT_ID" ]]; then
    if [[ -f "$CONFIG_FILE" ]]; then
        if command -v python3 &>/dev/null; then
            CHAT_ID=$(python3 -c "import json; c=json.load(open('$CONFIG_FILE')); print(c.get('draft_chat_id',''))" 2>/dev/null || true)
        elif command -v python &>/dev/null; then
            CHAT_ID=$(python -c "import json; c=json.load(open('$CONFIG_FILE')); print(c.get('draft_chat_id',''))" 2>/dev/null || true)
        fi
    fi
fi

# Log audit trail
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
HISTORY_DIR="$PLUGIN_ROOT/.genflow/teams/history"
mkdir -p "$HISTORY_DIR"

AUDIT_FILE="$HISTORY_DIR/$TIMESTAMP.json"

# Execute based on mode
case "$MODE" in
    dry-run)
        echo "🏁 DRY RUN — message NOT sent" >&2
        echo "Recipient: $RECIPIENT" >&2
        echo "Message:" >&2
        echo "$MESSAGE_CONTENT" >&2
        # Log
        cat > "$AUDIT_FILE" <<EOF
{
  "timestamp": "$(date -Iseconds)",
  "recipient": "$RECIPIENT",
  "message": $(echo "$MESSAGE_CONTENT" | python3 -c "import sys,json; print(json.dumps(sys.stdin.read()))" 2>/dev/null || echo "\"$MESSAGE_CONTENT\""),
  "send_mode": "dry-run",
  "status": "not_sent"
}
EOF
        echo "Audit logged: $AUDIT_FILE"
        ;;

    draft)
        if [[ -z "$CHAT_ID" ]]; then
            # Fallback: use recipient name for 1:1 draft
            echo "Sending to draft chat for: $RECIPIENT" >&2
            python3 "$TEAMS_DRAFT_PY" "$RECIPIENT" "$MESSAGE_CONTENT"
        else
            echo "Sending to draft chat: $CHAT_ID" >&2
            python3 "$TEAMS_DRAFT_PY" send "$CHAT_ID" "$MESSAGE_CONTENT"
        fi
        SEND_STATUS=$?
        cat > "$AUDIT_FILE" <<EOF
{
  "timestamp": "$(date -Iseconds)",
  "recipient": "$RECIPIENT",
  "chat_id": "$CHAT_ID",
  "message": $(echo "$MESSAGE_CONTENT" | python3 -c "import sys,json; print(json.dumps(sys.stdin.read()))" 2>/dev/null || echo "\"$MESSAGE_CONTENT\""),
  "send_mode": "draft",
  "status": "$([ $SEND_STATUS -eq 0 ] && echo 'sent' || echo 'failed')"
}
EOF
        echo "Audit logged: $AUDIT_FILE"
        ;;

    direct)
        if [[ -z "$CHAT_ID" ]]; then
            echo "Error: --chat-id required for direct mode" >&2
            exit 1
        fi
        echo "Direct sending to: $CHAT_ID" >&2
        python3 "$TEAMS_DRAFT_PY" send "$CHAT_ID" "$MESSAGE_CONTENT"
        SEND_STATUS=$?
        cat > "$AUDIT_FILE" <<EOF
{
  "timestamp": "$(date -Iseconds)",
  "recipient": "$RECIPIENT",
  "chat_id": "$CHAT_ID",
  "message": $(echo "$MESSAGE_CONTENT" | python3 -c "import sys,json; print(json.dumps(sys.stdin.read()))" 2>/dev/null || echo "\"$MESSAGE_CONTENT\""),
  "send_mode": "direct",
  "status": "$([ $SEND_STATUS -eq 0 ] && echo 'sent' || echo 'failed')"
}
EOF
        echo "Audit logged: $AUDIT_FILE"
        ;;

    *)
        echo "Error: Unknown mode: $MODE (use draft|direct|dry-run)" >&2
        exit 1
        ;;
esac

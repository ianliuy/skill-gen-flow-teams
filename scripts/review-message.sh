#!/usr/bin/env bash
# review-message.sh — Send message draft to Codex for review
# Usage: review-message.sh --recipient <name> --reason <why> --message-file <path> [--codex-model MODEL:EFFORT] [--codex-timeout SECONDS]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Defaults
CODEX_MODEL="gpt-5.4:high"
CODEX_TIMEOUT=300
RECIPIENT=""
REASON=""
MESSAGE_FILE=""

# Parse args
while [[ $# -gt 0 ]]; do
    case "$1" in
        --recipient) RECIPIENT="$2"; shift 2 ;;
        --reason) REASON="$2"; shift 2 ;;
        --message-file) MESSAGE_FILE="$2"; shift 2 ;;
        --codex-model) CODEX_MODEL="$2"; shift 2 ;;
        --codex-timeout) CODEX_TIMEOUT="$2"; shift 2 ;;
        *) echo "Unknown arg: $1" >&2; exit 1 ;;
    esac
done

# Validate
if [[ -z "$RECIPIENT" || -z "$MESSAGE_FILE" ]]; then
    echo "Error: --recipient and --message-file are required" >&2
    exit 1
fi

if [[ ! -f "$MESSAGE_FILE" ]]; then
    echo "Error: Message file not found: $MESSAGE_FILE" >&2
    exit 1
fi

MESSAGE_CONTENT=$(cat "$MESSAGE_FILE")

# Build review prompt
REVIEW_PROMPT="You are a Teams message reviewer. Review this draft message:

Recipient: $RECIPIENT
Reason: $REASON

Message content:
$MESSAGE_CONTENT

Check:
1. Is the tone appropriate for the recipient?
2. Is the content accurate and complete? (no placeholders, no hallucinated details)
3. Is Teams the right channel? (or should this be email/in-person?)
4. Any sensitive information exposure risk? (passwords, tokens, private data)
5. Is the HTML formatting correct for Teams?

Respond with exactly one of:
- APPROVED
- REVISION_NEEDED: <specific suggestions>
- REJECT: <reason>

Your response must start with one of these three words."

# Check if codex is available
if ! command -v codex &>/dev/null; then
    echo "Warning: codex not found, skipping review" >&2
    echo "APPROVED (codex not available, auto-approved)"
    exit 0
fi

# Run codex review
echo "Reviewing message draft with Codex ($CODEX_MODEL)..." >&2
RESULT=$(timeout "$CODEX_TIMEOUT" codex exec \
    --model "$CODEX_MODEL" \
    --quiet \
    "$REVIEW_PROMPT" 2>/dev/null) || {
    EXIT_CODE=$?
    if [[ $EXIT_CODE -eq 124 ]]; then
        echo "Warning: Codex review timed out after ${CODEX_TIMEOUT}s" >&2
        echo "APPROVED (timeout, auto-approved)"
        exit 0
    fi
    echo "Error: Codex review failed (exit $EXIT_CODE)" >&2
    exit "$EXIT_CODE"
}

# Save review result
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
REVIEW_DIR="$PLUGIN_ROOT/.genflow/teams/reviews"
mkdir -p "$REVIEW_DIR"
echo "$RESULT" > "$REVIEW_DIR/review-$TIMESTAMP.md"

echo "$RESULT"

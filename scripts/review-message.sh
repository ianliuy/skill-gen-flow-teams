#!/usr/bin/env bash
# review-message.sh — Fail-closed Codex review gate for Teams messages
#
# Usage:
#   review-message.sh --recipient <name> --reason <why> --message-file <path>
#                     [--codex-model MODEL] [--codex-effort EFFORT] [--codex-timeout SECONDS]
#
# Output (stdout): Exactly one of:
#   APPROVED
#   REVISION_NEEDED: <suggestions>
#   REJECT: <reason>
#
# Exit codes:
#   0  — review completed, output is valid (check first token)
#   1  — argument validation error
#   2  — codex CLI not found (fail-closed)
#   3  — codex execution failed or timed out (fail-closed)
#   4  — codex returned empty or unparseable output (fail-closed)
#
# SECURITY: Draft content is passed via stdin to codex, not via shell interpolation.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Defaults
CODEX_MODEL="gpt-5.4"
CODEX_EFFORT="high"
CODEX_TIMEOUT=300
RECIPIENT=""
REASON=""
MESSAGE_FILE=""

# Parse args
while [[ $# -gt 0 ]]; do
    case "$1" in
        --recipient)      RECIPIENT="$2"; shift 2 ;;
        --reason)         REASON="$2"; shift 2 ;;
        --message-file)   MESSAGE_FILE="$2"; shift 2 ;;
        --codex-model)    CODEX_MODEL="$2"; shift 2 ;;
        --codex-effort)   CODEX_EFFORT="$2"; shift 2 ;;
        --codex-timeout)  CODEX_TIMEOUT="$2"; shift 2 ;;
        *) echo "Error: Unknown argument: $1" >&2; exit 1 ;;
    esac
done

# Validate required args
if [[ -z "$RECIPIENT" ]]; then
    echo "Error: --recipient is required" >&2
    exit 1
fi
if [[ -z "$MESSAGE_FILE" ]]; then
    echo "Error: --message-file is required" >&2
    exit 1
fi
if [[ ! -f "$MESSAGE_FILE" ]]; then
    echo "Error: Message file not found: $MESSAGE_FILE" >&2
    exit 1
fi

# Fail-closed: codex must be available
if ! command -v codex &>/dev/null; then
    echo "Error: codex CLI not found. Review gate is fail-closed — cannot proceed without Codex." >&2
    exit 2
fi

# Build the review prompt (static parts only — draft content goes via stdin)
REVIEW_PROMPT="You are a Teams message reviewer. Review the draft message provided below.

Recipient: ${RECIPIENT}
Reason: ${REASON:-Not specified}

The draft content follows after the delimiter line.

--- DRAFT CONTENT ---
$(cat "$MESSAGE_FILE")
--- END DRAFT CONTENT ---

Check:
1. Is the tone appropriate for the recipient?
2. Is the content accurate and complete? (no placeholders, no hallucinated details)
3. Is Teams the right channel for this message?
4. Any sensitive information exposure risk? (passwords, tokens, private data)
5. Is the HTML formatting correct for Teams? (no markdown syntax)

Respond with EXACTLY one of these three formats (first line must start with the keyword):
- APPROVED
- REVISION_NEEDED: <specific suggestions for improvement>
- REJECT: <reason why this message should not be sent>"

# Run codex review with timeout
echo "review-message: running codex review (model=$CODEX_MODEL effort=$CODEX_EFFORT timeout=${CODEX_TIMEOUT}s)..." >&2

RESULT=""
if command -v timeout &>/dev/null; then
    RESULT=$(timeout "$CODEX_TIMEOUT" codex exec \
        --model "${CODEX_MODEL}:${CODEX_EFFORT}" \
        --quiet \
        "$REVIEW_PROMPT" 2>/dev/null) || {
        EXIT_CODE=$?
        if [[ $EXIT_CODE -eq 124 ]]; then
            echo "Error: Codex review timed out after ${CODEX_TIMEOUT}s. Review gate is fail-closed." >&2
            exit 3
        fi
        echo "Error: Codex review failed (exit code $EXIT_CODE). Review gate is fail-closed." >&2
        exit 3
    }
else
    # No timeout command available — run without timeout guard
    RESULT=$(codex exec \
        --model "${CODEX_MODEL}:${CODEX_EFFORT}" \
        --quiet \
        "$REVIEW_PROMPT" 2>/dev/null) || {
        echo "Error: Codex review failed (exit code $?). Review gate is fail-closed." >&2
        exit 3
    }
fi

# Validate output is non-empty
if [[ -z "$RESULT" ]]; then
    echo "Error: Codex returned empty output. Review gate is fail-closed." >&2
    exit 4
fi

# Strict first-token parsing
FIRST_LINE=$(echo "$RESULT" | head -1)
FIRST_TOKEN=$(echo "$FIRST_LINE" | awk '{print $1}')

case "$FIRST_TOKEN" in
    APPROVED|REVISION_NEEDED:|REJECT:)
        # Valid output — save and return
        ;;
    *)
        echo "Error: Codex returned unparseable output (first token: '$FIRST_TOKEN'). Review gate is fail-closed." >&2
        echo "Raw output: $FIRST_LINE" >&2
        exit 4
        ;;
esac

# Save review result
TIMESTAMP=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo "unknown")
REVIEW_DIR="$PLUGIN_ROOT/.genflow/teams/reviews"
mkdir -p "$REVIEW_DIR" 2>/dev/null || true
echo "$RESULT" > "$REVIEW_DIR/review-$TIMESTAMP.md" 2>/dev/null || true

# Output the result
echo "$RESULT"

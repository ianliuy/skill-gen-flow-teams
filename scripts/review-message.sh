#!/usr/bin/env bash
# review-message.sh — Fail-closed review gate for Teams messages
#
# Review backend priority: copilot CLI (-p -s) → codex CLI (exec) → fail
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
#   2  — neither copilot nor codex CLI found (fail-closed)
#   3  — review execution failed or timed out (fail-closed)
#   4  — review returned empty or unparseable output (fail-closed)
#
# SECURITY: Draft content is read from file and embedded in the prompt string.
# The file path is validated before use. Content is not passed through shell expansion.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Defaults
CODEX_MODEL="gpt-5.5"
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

# Detect review backend: copilot (preferred) → codex (fallback)
REVIEW_BACKEND=""
if command -v copilot &>/dev/null; then
    REVIEW_BACKEND="copilot"
elif command -v codex &>/dev/null; then
    REVIEW_BACKEND="codex"
else
    echo "Error: Neither copilot CLI nor codex CLI found. Review gate is fail-closed." >&2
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

# Run review with timeout
echo "review-message: running review via $REVIEW_BACKEND (model=$CODEX_MODEL timeout=${CODEX_TIMEOUT}s)..." >&2

# Build the review command based on backend
run_review() {
    if [[ "$REVIEW_BACKEND" == "copilot" ]]; then
        copilot -p "$REVIEW_PROMPT" --model "$CODEX_MODEL" --allow-all -s 2>/dev/null
    else
        codex exec --model "${CODEX_MODEL}:${CODEX_EFFORT}" --quiet "$REVIEW_PROMPT" 2>/dev/null
    fi
}

RESULT=""
if command -v timeout &>/dev/null; then
    RESULT=$(timeout "$CODEX_TIMEOUT" bash -c "$(declare -f run_review); REVIEW_BACKEND='$REVIEW_BACKEND'; CODEX_MODEL='$CODEX_MODEL'; CODEX_EFFORT='$CODEX_EFFORT'; REVIEW_PROMPT='$(echo "$REVIEW_PROMPT" | sed "s/'/'\\''/g")'; run_review") || {
        EXIT_CODE=$?
        if [[ $EXIT_CODE -eq 124 ]]; then
            echo "Error: Review timed out after ${CODEX_TIMEOUT}s. Review gate is fail-closed." >&2
            exit 3
        fi
        echo "Error: Review failed (exit code $EXIT_CODE). Review gate is fail-closed." >&2
        exit 3
    }
else
    # No GNU timeout — use background process + wait as portable fallback
    run_review > /tmp/genflow-review-$$.out &
    REVIEW_PID=$!
    SECONDS=0
    while kill -0 "$REVIEW_PID" 2>/dev/null; do
        if [[ $SECONDS -ge $CODEX_TIMEOUT ]]; then
            kill "$REVIEW_PID" 2>/dev/null || true
            wait "$REVIEW_PID" 2>/dev/null || true
            rm -f /tmp/genflow-review-$$.out
            echo "Error: Review timed out after ${CODEX_TIMEOUT}s (portable). Review gate is fail-closed." >&2
            exit 3
        fi
        sleep 1
    done
    wait "$REVIEW_PID" || {
        rm -f /tmp/genflow-review-$$.out
        echo "Error: Review failed (exit code $?). Review gate is fail-closed." >&2
        exit 3
    }
    RESULT=$(cat /tmp/genflow-review-$$.out)
    rm -f /tmp/genflow-review-$$.out
fi

# Validate output is non-empty
if [[ -z "$RESULT" ]]; then
    echo "Error: Codex returned empty output. Review gate is fail-closed." >&2
    exit 4
fi

# Strict first-token AND full-line parsing for APPROVED
FIRST_LINE=$(echo "$RESULT" | head -1)
FIRST_TOKEN=$(echo "$FIRST_LINE" | awk '{print $1}')

case "$FIRST_TOKEN" in
    APPROVED)
        # APPROVED must be the ONLY content in the entire response (single word, single line)
        TRIMMED_FULL=$(echo "$RESULT" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        if [[ "$TRIMMED_FULL" != "APPROVED" ]]; then
            echo "Error: APPROVED must be the sole content of the response (no extra lines/text). Review gate is fail-closed." >&2
            exit 4
        fi
        ;;
    REVISION_NEEDED:|REJECT:)
        # Valid — these have trailing content by design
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

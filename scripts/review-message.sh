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
# SECURITY: Draft content is passed to the review backend via stdin (not argv),
# so it is not visible in process listings or /proc/*/cmdline.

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
        --recipient|--reason|--message-file|--codex-model|--codex-effort|--codex-timeout)
            if [[ $# -lt 2 ]]; then
                echo "Error: $1 requires a value" >&2; exit 1
            fi
            ;;&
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

# Validate timeout is a positive integer
if ! [[ "$CODEX_TIMEOUT" =~ ^[0-9]+$ ]] || [[ "$CODEX_TIMEOUT" -lt 10 ]]; then
    echo "Error: --codex-timeout must be a positive integer >= 10 (got: '$CODEX_TIMEOUT')" >&2
    exit 1
fi

# Detect available review backends
HAS_COPILOT=false
HAS_CODEX=false
command -v copilot &>/dev/null && HAS_COPILOT=true
command -v codex &>/dev/null && HAS_CODEX=true

if [[ "$HAS_COPILOT" == "false" && "$HAS_CODEX" == "false" ]]; then
    echo "Error: Neither copilot CLI nor codex CLI found. Review gate is fail-closed." >&2
    exit 2
fi

# Build the review prompt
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

# Write prompt to secure temp file (mktemp for unpredictable name + restrictive perms)
PROMPT_FILE=$(mktemp /tmp/genflow-review-prompt-XXXXXX.txt) || {
    echo "Error: Failed to create temp file for review prompt." >&2
    exit 3
}
chmod 600 "$PROMPT_FILE"
echo "$REVIEW_PROMPT" > "$PROMPT_FILE"
trap 'rm -f "$PROMPT_FILE"' EXIT

# Timeout budget: copilot gets the full budget (preferred backend).
# If copilot fails quickly, codex gets the remaining time.
# Tracked via SECONDS built-in (auto-incrementing).
BUDGET_START=$SECONDS

# Run a single backend with timeout. Args: backend_name timeout_seconds
run_single_backend() {
    local backend="$1"
    local backend_timeout="$2"
    local out_file
    out_file=$(mktemp /tmp/genflow-review-out-XXXXXX.txt)
    chmod 600 "$out_file"

    if [[ "$backend" == "copilot" ]]; then
        echo "review-message: trying copilot CLI (model=$CODEX_MODEL, timeout=${backend_timeout}s)..." >&2
        if command -v timeout &>/dev/null; then
            timeout "$backend_timeout" copilot -p - --model "$CODEX_MODEL" -s < "$PROMPT_FILE" > "$out_file" 2>/dev/null
        else
            copilot -p - --model "$CODEX_MODEL" -s < "$PROMPT_FILE" > "$out_file" 2>/dev/null &
            local pid=$!
            local elapsed=0
            while kill -0 "$pid" 2>/dev/null; do
                [[ $elapsed -ge $backend_timeout ]] && { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; rm -f "$out_file"; return 1; }
                sleep 1; elapsed=$((elapsed + 1))
            done
            wait "$pid" || { rm -f "$out_file"; return 1; }
        fi
    else
        echo "review-message: trying codex CLI (model=${CODEX_MODEL}:${CODEX_EFFORT}, timeout=${backend_timeout}s)..." >&2
        if command -v timeout &>/dev/null; then
            timeout "$backend_timeout" codex exec --model "${CODEX_MODEL}:${CODEX_EFFORT}" --quiet - < "$PROMPT_FILE" > "$out_file" 2>/dev/null
        else
            codex exec --model "${CODEX_MODEL}:${CODEX_EFFORT}" --quiet - < "$PROMPT_FILE" > "$out_file" 2>/dev/null &
            local pid=$!
            local elapsed=0
            while kill -0 "$pid" 2>/dev/null; do
                [[ $elapsed -ge $backend_timeout ]] && { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; rm -f "$out_file"; return 1; }
                sleep 1; elapsed=$((elapsed + 1))
            done
            wait "$pid" || { rm -f "$out_file"; return 1; }
        fi
    fi

    local exit_code=$?
    if [[ $exit_code -eq 0 && -s "$out_file" ]]; then
        cat "$out_file"
        rm -f "$out_file"
        return 0
    fi
    rm -f "$out_file"
    return 1
}

# Execute review: copilot gets full budget, codex gets remaining time
RESULT=""
echo "review-message: running review (total budget=${CODEX_TIMEOUT}s)..." >&2

if [[ "$HAS_COPILOT" == "true" ]]; then
    RESULT=$(run_single_backend "copilot" "$CODEX_TIMEOUT") && true || {
        echo "review-message: copilot failed, trying codex fallback..." >&2
        RESULT=""
    }
fi

if [[ -z "$RESULT" && "$HAS_CODEX" == "true" ]]; then
    ELAPSED=$(( SECONDS - BUDGET_START ))
    REMAINING=$(( CODEX_TIMEOUT - ELAPSED ))
    if [[ $REMAINING -le 0 ]]; then
        echo "Error: No time remaining for codex fallback (${ELAPSED}s elapsed). Review gate is fail-closed." >&2
        exit 3
    fi
    echo "review-message: ${REMAINING}s remaining for codex fallback..." >&2
    RESULT=$(run_single_backend "codex" "$REMAINING") || {
        echo "Error: Both copilot and codex failed. Review gate is fail-closed." >&2
        exit 3
    }
fi

if [[ -z "$RESULT" ]]; then
    echo "Error: Review produced no output. Review gate is fail-closed." >&2
    exit 3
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

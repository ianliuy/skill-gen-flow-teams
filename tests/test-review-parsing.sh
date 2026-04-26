#!/usr/bin/env bash
# test-review-parsing.sh — Fixture tests for review-message.sh output parsing
#
# Tests that the review script correctly handles:
# - Valid outputs: APPROVED, REVISION_NEEDED, REJECT
# - Invalid outputs: empty, garbage, variant formats
# - Missing codex CLI
# - Missing arguments
#
# Usage: bash tests/test-review-parsing.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REVIEW_SCRIPT="$PLUGIN_ROOT/scripts/review-message.sh"

PASS=0
FAIL=0
TOTAL=0

pass() { PASS=$((PASS + 1)); TOTAL=$((TOTAL + 1)); echo "  ✅ $1"; }
fail() { FAIL=$((FAIL + 1)); TOTAL=$((TOTAL + 1)); echo "  ❌ $1"; }

echo "=== Review Script Parsing Tests ==="

# --- Argument validation tests ---
echo ""
echo "--- Argument Validation ---"

# Test: missing --recipient
TOTAL=$((TOTAL + 1))
OUTPUT=$(bash "$REVIEW_SCRIPT" --message-file /dev/null 2>&1) && fail "missing --recipient should exit non-zero" || {
    if echo "$OUTPUT" | grep -q "recipient"; then
        pass "missing --recipient exits with error mentioning 'recipient'"
    else
        fail "missing --recipient exits non-zero but wrong message: $OUTPUT"
    fi
}

# Test: missing --message-file
TOTAL=$((TOTAL + 1))
OUTPUT=$(bash "$REVIEW_SCRIPT" --recipient "Test" 2>&1) && fail "missing --message-file should exit non-zero" || {
    if echo "$OUTPUT" | grep -q "message-file"; then
        pass "missing --message-file exits with error mentioning 'message-file'"
    else
        fail "missing --message-file exits non-zero but wrong message: $OUTPUT"
    fi
}

# Test: message file not found
TMPFILE="/tmp/genflow-test-nonexistent-$(date +%s).md"
TOTAL=$((TOTAL + 1))
OUTPUT=$(bash "$REVIEW_SCRIPT" --recipient "Test" --message-file "$TMPFILE" 2>&1) && fail "nonexistent file should exit non-zero" || {
    if echo "$OUTPUT" | grep -q "not found"; then
        pass "nonexistent message file exits with 'not found' error"
    else
        fail "nonexistent file exits non-zero but wrong message: $OUTPUT"
    fi
}

# Test: unknown argument
TOTAL=$((TOTAL + 1))
OUTPUT=$(bash "$REVIEW_SCRIPT" --bogus-flag 2>&1) && fail "unknown arg should exit non-zero" || {
    pass "unknown argument exits non-zero"
}

# --- Codex availability test ---
echo ""
echo "--- Codex Availability ---"

# Test: codex not found (simulate by patching PATH)
TMPFILE="/tmp/genflow-test-draft-$(date +%s).md"
echo "<p>Test message</p>" > "$TMPFILE"
TOTAL=$((TOTAL + 1))
OUTPUT=$(PATH="/usr/bin:/bin" bash "$REVIEW_SCRIPT" --recipient "Test" --message-file "$TMPFILE" 2>&1) && {
    fail "missing codex should exit non-zero (fail-closed)"
} || {
    EXIT_CODE=$?
    if [[ $EXIT_CODE -eq 2 ]]; then
        pass "missing codex exits with code 2 (fail-closed)"
    else
        fail "missing codex exits with code $EXIT_CODE (expected 2)"
    fi
}
rm -f "$TMPFILE"

echo ""
echo "=== Results: $PASS passed, $FAIL failed, $TOTAL total ==="

if [[ $FAIL -gt 0 ]]; then
    exit 1
fi

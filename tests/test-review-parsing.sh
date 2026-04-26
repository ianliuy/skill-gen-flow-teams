#!/usr/bin/env bash
# test-review-parsing.sh — Fixture tests for review-message.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REVIEW_SCRIPT="$PLUGIN_ROOT/scripts/review-message.sh"

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); echo "  ✅ $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  ❌ $1"; }

echo "=== Review Script Parsing Tests ==="

# --- Argument validation tests ---
echo ""
echo "--- Argument Validation ---"

# Test: missing --recipient
OUTPUT=$(bash "$REVIEW_SCRIPT" --message-file /dev/null 2>&1) && fail "missing --recipient should exit non-zero" || {
    echo "$OUTPUT" | grep -q "recipient" && pass "missing --recipient → error" || fail "wrong error message"
}

# Test: missing --message-file
OUTPUT=$(bash "$REVIEW_SCRIPT" --recipient "Test" 2>&1) && fail "missing --message-file should exit non-zero" || {
    echo "$OUTPUT" | grep -q "message-file" && pass "missing --message-file → error" || fail "wrong error message"
}

# Test: message file not found
TMPFILE="/tmp/genflow-test-nonexistent-$$.md"
OUTPUT=$(bash "$REVIEW_SCRIPT" --recipient "Test" --message-file "$TMPFILE" 2>&1) && fail "nonexistent file should exit non-zero" || {
    echo "$OUTPUT" | grep -q "not found" && pass "nonexistent file → 'not found' error" || fail "wrong error message"
}

# Test: unknown argument
OUTPUT=$(bash "$REVIEW_SCRIPT" --bogus-flag 2>&1) && fail "unknown arg should exit non-zero" || {
    pass "unknown argument → exits non-zero"
}

# --- Codex availability test ---
echo ""
echo "--- Codex Availability (fail-closed) ---"

TMPFILE="/tmp/genflow-test-draft-$$.md"
echo "<p>Test message</p>" > "$TMPFILE"

# Test: neither copilot nor codex found → exit 2
OUTPUT=$(PATH="/usr/bin:/bin" bash "$REVIEW_SCRIPT" --recipient "Test" --message-file "$TMPFILE" 2>&1) && {
    fail "missing both CLIs should exit non-zero (fail-closed)"
} || {
    EXIT_CODE=$?
    [[ $EXIT_CODE -eq 2 ]] && pass "missing both CLIs → exit 2 (fail-closed)" || fail "expected exit 2, got $EXIT_CODE"
}

# --- Output parsing tests (simulated) ---
echo ""
echo "--- Output Parsing Logic ---"

# Test the parsing logic directly (we can't run codex in tests, but we can test the case statement)
# Simulate by testing the awk+case logic

# Valid: APPROVED (sole word, sole line)
RESULT_FULL="APPROVED"
FIRST_TOKEN=$(echo "$RESULT_FULL" | head -1 | awk '{print $1}')
TRIMMED_FULL=$(echo "$RESULT_FULL" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
[[ "$FIRST_TOKEN" == "APPROVED" && "$TRIMMED_FULL" == "APPROVED" ]] && pass "APPROVED (sole content) → valid" || fail "APPROVED parsing"

# Invalid: APPROVED with extra text on same line
RESULT_FULL="APPROVED (timeout, auto-approved)"
FIRST_TOKEN=$(echo "$RESULT_FULL" | head -1 | awk '{print $1}')
TRIMMED_FULL=$(echo "$RESULT_FULL" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
[[ "$FIRST_TOKEN" == "APPROVED" && "$TRIMMED_FULL" != "APPROVED" ]] && pass "APPROVED with extra text → rejected" || fail "should reject APPROVED with trailing text"

# Valid: REVISION_NEEDED:
FIRST_LINE="REVISION_NEEDED: please fix the tone"
FIRST_TOKEN=$(echo "$FIRST_LINE" | awk '{print $1}')
[[ "$FIRST_TOKEN" == "REVISION_NEEDED:" ]] && pass "REVISION_NEEDED: → valid" || fail "REVISION_NEEDED parsing"

# Valid: REJECT:
FIRST_LINE="REJECT: contains sensitive information"
FIRST_TOKEN=$(echo "$FIRST_LINE" | awk '{print $1}')
[[ "$FIRST_TOKEN" == "REJECT:" ]] && pass "REJECT: → valid" || fail "REJECT parsing"

# Invalid: random text
FIRST_LINE="I think this message looks fine"
FIRST_TOKEN=$(echo "$FIRST_LINE" | awk '{print $1}')
case "$FIRST_TOKEN" in
    APPROVED|REVISION_NEEDED:|REJECT:) fail "random text should be invalid" ;;
    *) pass "random text → invalid (rejected)" ;;
esac

# Invalid: empty
FIRST_LINE=""
FIRST_TOKEN=$(echo "$FIRST_LINE" | awk '{print $1}')
[[ -z "$FIRST_TOKEN" ]] && pass "empty output → invalid (no token)" || fail "empty should be invalid"

# Shell metacharacter safety
FIRST_LINE='APPROVED; rm -rf /'
FIRST_TOKEN=$(echo "$FIRST_LINE" | awk '{print $1}')
RESULT_FULL="$FIRST_LINE"
TRIMMED_FULL=$(echo "$RESULT_FULL" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
[[ "$TRIMMED_FULL" != "APPROVED" ]] && pass "APPROVED with metacharacters → rejected" || fail "should reject metacharacters"

# Multi-line APPROVED (regression: APPROVED\nextra text should be rejected)
RESULT_FULL=$'APPROVED\nBut also here is some extra commentary'
TRIMMED_FULL=$(echo "$RESULT_FULL" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
[[ "$TRIMMED_FULL" != "APPROVED" ]] && pass "multi-line APPROVED → rejected" || fail "should reject multi-line APPROVED"

rm -f "$TMPFILE"

echo ""
TOTAL=$((PASS + FAIL))
echo "=== Results: $PASS passed, $FAIL failed, $TOTAL total ==="
[[ $FAIL -gt 0 ]] && exit 1 || exit 0

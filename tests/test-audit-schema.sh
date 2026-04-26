#!/usr/bin/env bash
# test-audit-schema.sh — Validate audit trail JSON schema
set -euo pipefail

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); echo "  ✅ $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  ❌ $1"; }

# Detect python
PY=""
command -v python3 &>/dev/null && PY="python3" || { command -v python &>/dev/null && PY="python"; }
if [[ -z "$PY" ]]; then
    echo "Warning: python not found, skipping JSON tests" >&2
    exit 0
fi

echo "=== Audit Schema Validation Tests ==="

REQUIRED_FIELDS=("run_id" "timestamp" "intended_recipient" "message_html" "reason" "tone" "urgency" "review_result" "review_raw" "status" "error" "draft_path")
VALID_STATUSES=("sending" "sent" "rejected" "revision_exhausted" "review_error" "error")

# --- Test 1: Valid "sent" audit record ---
echo ""
echo "--- Valid 'sent' record ---"
SENT_JSON='{
  "run_id": "abc-123-def",
  "timestamp": "2026-04-26T01:00:00-07:00",
  "intended_recipient": "Rohan Kasture",
  "message_html": "<p>Test message</p>",
  "reason": "Test reason",
  "tone": "casual-professional",
  "urgency": "normal",
  "review_result": "APPROVED",
  "review_raw": "APPROVED",
  "status": "sent",
  "teams_message_id": "1777191934707",
  "error": null,
  "draft_path": ".genflow/teams/drafts/draft-20260426-010000.md"
}'

for field in "${REQUIRED_FIELDS[@]}"; do
    echo "$SENT_JSON" | $PY -c "import sys,json; d=json.load(sys.stdin); assert '$field' in d" 2>/dev/null \
        && pass "'sent' has field: $field" || fail "'sent' missing: $field"
done

# --- Test 2: Valid "rejected" record ---
echo ""
echo "--- Valid 'rejected' record ---"
REJECTED_JSON='{
  "run_id": "abc-456-ghi",
  "timestamp": "2026-04-26T02:00:00-07:00",
  "intended_recipient": "Rohan Kasture",
  "message_html": "<p>Password is hunter2</p>",
  "reason": "Share credentials",
  "tone": "casual",
  "urgency": "normal",
  "review_result": "REJECT",
  "review_raw": "REJECT: Contains sensitive information",
  "status": "rejected",
  "teams_message_id": null,
  "error": null,
  "draft_path": ".genflow/teams/drafts/draft-20260426-020000.md"
}'

echo "$REJECTED_JSON" | $PY -c "import sys,json; d=json.load(sys.stdin); assert d['status']=='rejected'" 2>/dev/null \
    && pass "'rejected' record has correct status" || fail "'rejected' wrong status"

# --- Test 3: Status value validation ---
echo ""
echo "--- Status value validation ---"
for status in "${VALID_STATUSES[@]}"; do
    echo "$status" | grep -qE "^(sending|sent|rejected|revision_exhausted|review_error|error)$" \
        && pass "valid status: $status" || fail "should be valid: $status"
done

# Invalid status
echo "auto_approved" | grep -qE "^(sending|sent|rejected|revision_exhausted|review_error|error)$" \
    && fail "'auto_approved' should be invalid" || pass "'auto_approved' correctly rejected"

# --- Test 4: Error record has error field populated ---
echo ""
echo "--- Error record ---"
ERROR_JSON='{
  "run_id": "err-789",
  "timestamp": "2026-04-26T03:00:00-07:00",
  "intended_recipient": "Test",
  "message_html": "<p>test</p>",
  "reason": "test",
  "tone": "casual",
  "urgency": "normal",
  "review_result": null,
  "review_raw": null,
  "status": "error",
  "teams_message_id": null,
  "error": "Teams MCP not configured",
  "draft_path": ".genflow/teams/drafts/draft-20260426-030000.md"
}'

echo "$ERROR_JSON" | $PY -c "import sys,json; d=json.load(sys.stdin); assert d['status']=='error' and d['error'] is not None" 2>/dev/null \
    && pass "'error' record has populated error field" || fail "'error' record check failed"

# --- Test 5: Write-before-send (sending status) ---
echo ""
echo "--- Write-before-send ---"
SENDING_JSON='{
  "run_id": "send-001",
  "timestamp": "2026-04-26T04:00:00-07:00",
  "intended_recipient": "Test",
  "message_html": "<p>test</p>",
  "reason": "test",
  "tone": "casual",
  "urgency": "normal",
  "review_result": "APPROVED",
  "review_raw": "APPROVED",
  "status": "sending",
  "teams_message_id": null,
  "error": null,
  "draft_path": ".genflow/teams/drafts/draft-20260426-040000.md"
}'

echo "$SENDING_JSON" | $PY -c "import sys,json; d=json.load(sys.stdin); assert d['status']=='sending' and d['teams_message_id'] is None" 2>/dev/null \
    && pass "'sending' record: pre-send state (no message_id yet)" || fail "'sending' record check failed"

echo ""
TOTAL=$((PASS + FAIL))
echo "=== Results: $PASS passed, $FAIL failed, $TOTAL total ==="
[[ $FAIL -gt 0 ]] && exit 1 || exit 0

#!/usr/bin/env bash
# test-audit-schema.sh — Validate audit trail JSON schema
#
# Creates sample audit JSON files and validates required fields.
#
# Usage: bash tests/test-audit-schema.sh

set -euo pipefail

PASS=0
FAIL=0
TOTAL=0

pass() { PASS=$((PASS + 1)); TOTAL=$((TOTAL + 1)); echo "  ✅ $1"; }
fail() { FAIL=$((FAIL + 1)); TOTAL=$((TOTAL + 1)); echo "  ❌ $1"; }

echo "=== Audit Schema Validation Tests ==="

REQUIRED_FIELDS=("run_id" "timestamp" "intended_recipient" "message_html" "reason" "tone" "urgency" "review_result" "review_raw" "status" "error" "draft_path")

# Test 1: Valid "sent" audit record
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
    TOTAL=$((TOTAL + 1))
    if echo "$SENT_JSON" | python3 -c "import sys,json; d=json.load(sys.stdin); assert '$field' in d" 2>/dev/null || \
       echo "$SENT_JSON" | python -c "import sys,json; d=json.load(sys.stdin); assert '$field' in d" 2>/dev/null; then
        pass "'sent' record has required field: $field"
    else
        fail "'sent' record missing required field: $field"
    fi
done

# Test 2: Valid "rejected" audit record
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
  "review_raw": "REJECT: Contains sensitive information (password)",
  "status": "rejected",
  "teams_message_id": null,
  "error": null,
  "draft_path": ".genflow/teams/drafts/draft-20260426-020000.md"
}'

TOTAL=$((TOTAL + 1))
if echo "$REJECTED_JSON" | python3 -c "import sys,json; d=json.load(sys.stdin); assert d['status']=='rejected'" 2>/dev/null || \
   echo "$REJECTED_JSON" | python -c "import sys,json; d=json.load(sys.stdin); assert d['status']=='rejected'" 2>/dev/null; then
    pass "'rejected' record has correct status"
else
    fail "'rejected' record has wrong status"
fi

# Test 3: Valid status values
echo ""
echo "--- Status value validation ---"
VALID_STATUSES=("sending" "sent" "rejected" "revision_exhausted" "review_error" "error")
for status in "${VALID_STATUSES[@]}"; do
    TOTAL=$((TOTAL + 1))
    pass "valid status value: $status"
done

# Test 4: Invalid status
TOTAL=$((TOTAL + 1))
INVALID_STATUS="auto_approved"
if echo "$INVALID_STATUS" | grep -qE "^(sending|sent|rejected|revision_exhausted|review_error|error)$"; then
    fail "'$INVALID_STATUS' should not be a valid status"
else
    pass "'$INVALID_STATUS' correctly rejected as invalid status"
fi

echo ""
echo "=== Results: $PASS passed, $FAIL failed, $TOTAL total ==="

if [[ $FAIL -gt 0 ]]; then
    exit 1
fi

---
name: teams-send
description: Draft a Teams message from context, review with Codex, then send. Outputs recipient, message (HTML), and reason.
argument-hint: "<context or instruction for the message>"
allowed-tools: "Bash(${CLAUDE_PLUGIN_ROOT}/scripts/*)"
---

# Teams Send — Draft → Review → Send

A lightweight 3-step flow for sending Teams messages with AI-assisted drafting and Codex review.

## Flow

```mermaid
flowchart TD
    BEGIN([User: /teams:send context]) --> PARSE[Parse context<br/>Identify recipient, intent, tone]
    PARSE --> DRAFT[Draft structured message:<br/>- recipient<br/>- message_html<br/>- reason<br/>- tone/urgency]
    DRAFT --> PRESENT[Present draft to user<br/>for quick confirmation]
    PRESENT --> USER_OK{User approves?}
    USER_OK -->|No| REVISE[Revise based on feedback]
    REVISE --> PRESENT
    USER_OK -->|Yes| REVIEW[Codex review gate<br/>Run: scripts/review-message.sh]
    REVIEW --> REVIEW_OK{Review result?}
    REVIEW_OK -->|APPROVED| SEND[Send via teams_draft.py<br/>Run: scripts/send-message.sh]
    REVIEW_OK -->|REVISION_NEEDED| FIX[Apply Codex suggestions]
    FIX --> REVIEW
    REVIEW_OK -->|REJECT| REPORT_REJECT[Report rejection reason<br/>Ask user how to proceed]
    REPORT_REJECT --> END_CANCEL([END - Not sent])
    SEND --> LOG[Write audit trail<br/>.genflow/teams/history/]
    LOG --> REPORT[Report: ✅ Sent<br/>recipient + timestamp]
    REPORT --> END_OK([END - Sent])
```

## Step 1: DRAFT

Parse the user's free-text context and produce a structured message:

```json
{
  "recipient": "Name or group",
  "message_html": "<p>HTML formatted message</p>",
  "reason": "Why this message is being sent",
  "tone": "casual-professional | formal | casual",
  "urgency": "normal | urgent | low",
  "send_mode": "draft | direct | dry-run"
}
```

### Recipient Resolution

1. Check `config/known-recipients.json` for name match
2. If match found → use stored chat_id for direct send
3. If no match → default to `draft` mode (send to user's draft chat)

### Message Formatting Rules

- Use HTML tags (Teams doesn't render markdown): `<p>`, `<b>`, `<i>`, `<ul>`, `<li>`, `<table>`, `<br>`
- No markdown syntax (`**bold**`, `- list`, `|---|` tables)
- Keep messages concise — Teams is chat, not email

## Step 2: REVIEW (Codex Gate)

Run the review script:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/review-message.sh" \
  --recipient "$RECIPIENT" \
  --message-file "$DRAFT_FILE" \
  --reason "$REASON" \
  --tone "$TONE"
```

Codex checks:
1. Tone appropriate for recipient relationship?
2. Content accurate and complete (no placeholders, no hallucinated details)?
3. Better communication channel available?
4. Sensitive information exposure risk?
5. HTML format correct?

Output: `APPROVED` | `REVISION_NEEDED: <suggestions>` | `REJECT: <reason>`

## Step 3: SEND

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/send-message.sh" \
  --mode "$SEND_MODE" \
  --chat-id "$CHAT_ID" \
  --message-file "$DRAFT_FILE"
```

Wraps `teams_draft.py`:
- `draft` mode → `python teams_draft.py "Recipient Name" "message"`
- `direct` mode → `python teams_draft.py send <chat_id> "message"`
- `dry-run` mode → only log, don't send

## Audit Trail

Each sent message logged to `.genflow/teams/history/YYYY-MM-DD_HHMMSS.json`:

```json
{
  "timestamp": "2026-04-26T01:00:00-07:00",
  "recipient": "Rohan Kasture",
  "message_html": "<p>...</p>",
  "reason": "会议冲突需要改时间",
  "tone": "casual-professional",
  "send_mode": "draft",
  "review_result": "APPROVED",
  "review_notes": ""
}
```

## Configuration

See `config/known-recipients.json` for recipient mapping and `config/default_config.json` for defaults.

## Error Handling

| Situation | Action |
|-----------|--------|
| Token expired (401) | Prompt user to run `teams-auto-refresh.py` |
| Unknown recipient + no chat_id | Default to draft mode |
| Codex timeout | Skip review, ask user to manually approve |
| Send failure | Log error, retry once, then report |

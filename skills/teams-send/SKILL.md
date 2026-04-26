---
name: teams-send
description: Draft a Teams message from context, review with Codex, then send to self via Teams MCP. Outputs recipient, message (HTML), and reason.
argument-hint: "<context: who to message and what to say>"
allowed-tools: "Bash(${CLAUDE_PLUGIN_ROOT}/scripts/*)"
---

# Teams Send — Draft → Review → Send

A lightweight 3-step flow for sending Teams messages with AI-assisted drafting and Codex review.

**Prerequisite**: Teams MCP must be configured (via agency or mcp.json). The skill uses Teams MCP tools directly to send messages — no external scripts or token hacking needed.

## Flow

```mermaid
flowchart TD
    BEGIN([User invokes skill with context]) --> PARSE[Parse context<br/>Identify recipient, intent, tone]
    PARSE --> DRAFT[Draft structured message:<br/>- recipient<br/>- message_html<br/>- reason<br/>- tone/urgency]
    DRAFT --> SAVE[Save draft to<br/>.genflow/teams/drafts/]
    SAVE --> REVIEW[Codex review gate<br/>Run: scripts/review-message.sh]
    REVIEW --> REVIEW_OK{Review result?}
    REVIEW_OK -->|APPROVED| SEND[Send to self via Teams MCP<br/>Use: teams_send_message tool]
    REVIEW_OK -->|REVISION_NEEDED| FIX[Apply Codex suggestions<br/>Update draft]
    FIX --> REVIEW
    REVIEW_OK -->|REJECT| REPORT_REJECT[Report rejection reason<br/>Stop — do not send]
    REPORT_REJECT --> END_CANCEL([END - Not sent])
    SEND --> LOG[Write audit trail<br/>.genflow/teams/history/]
    LOG --> REPORT[Report: ✅ Sent to self<br/>recipient + timestamp]
    REPORT --> END_OK([END - Sent])
```

## Step 1: DRAFT

Parse the user's free-text context and produce a structured message draft.

Write the draft to `.genflow/teams/drafts/draft-YYYYMMDD-HHMMSS.md`:

```markdown
# Teams Message Draft

## Recipient
<intended recipient name — who this message is ultimately for>

## Message (HTML)
<p>HTML formatted message content</p>

## Reason
<why this message is being sent — context for audit trail and Codex review>

## Tone
casual-professional | formal | casual

## Urgency
normal | urgent | low
```

### Message Formatting Rules

- **MUST use HTML tags** — Teams does NOT render markdown
- Use: `<p>`, `<b>`, `<i>`, `<ul>`, `<li>`, `<ol>`, `<table>`, `<tr>`, `<td>`, `<br>`, `<h3>`
- Do NOT use: `**bold**`, `- list items`, `|---|` tables, `` `backticks` ``
- Keep messages concise — Teams is chat, not email

## Step 2: REVIEW (Codex Gate)

Run the review script with the draft:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-message.sh" \
  --recipient "<name>" \
  --reason "<why>" \
  --message-file "<path-to-draft>"
```

Codex checks:
1. Tone appropriate for the intended recipient?
2. Content accurate and complete? (no placeholders, no hallucinated details)
3. Is Teams the right channel? (or should this be email/in-person?)
4. Any sensitive information? (passwords, tokens, private data)
5. HTML formatting correct for Teams?

Output: `APPROVED` | `REVISION_NEEDED: <suggestions>` | `REJECT: <reason>`

If `REVISION_NEEDED`: apply suggestions, update the draft file, re-run review.
If `REJECT`: stop, report the reason to the user, do NOT send.

## Step 3: SEND (via Teams MCP)

After Codex approval, send the message **to the user's own chat** (self-note / draft inbox pattern).

Use the Teams MCP tools directly:

1. **Find or create a self-chat**: Use `teams_send_message` or equivalent Teams MCP tool to send the message to the user themselves
2. **Message format**: The HTML content from the draft, prefixed with a header showing the intended recipient and reason:

```html
<b>📧 To:</b> {recipient}<br>
<b>💡 Why:</b> {reason}<br>
<hr>
{message_html}
```

3. The user can then review the message in their Teams and manually forward/copy it to the actual recipient

### Why send to self?

- **Safe by default**: No accidental sends to wrong people
- **No `Chat.Create` scope needed**: Sending to self or known group chats works with standard Teams MCP auth
- **Audit trail**: Message appears in user's Teams history
- **Future**: Can upgrade to direct send once recipient resolution is confident

## Audit Trail

Each message (sent or rejected) is logged to `.genflow/teams/history/YYYYMMDD-HHMMSS.json`:

```json
{
  "timestamp": "2026-04-26T01:00:00-07:00",
  "intended_recipient": "Rohan Kasture",
  "message_html": "<p>...</p>",
  "reason": "会议冲突需要改时间",
  "tone": "casual-professional",
  "urgency": "normal",
  "review_result": "APPROVED",
  "review_notes": "",
  "sent_to": "self",
  "status": "sent"
}
```

## Error Handling

| Situation | Action |
|-----------|--------|
| Teams MCP not available | Report error: "Teams MCP not configured. Install via agency or mcp.json." |
| Codex not available | Skip review, but warn user: "Codex unavailable, sending without review" |
| Codex timeout | Auto-approve with warning |
| Send failure | Log error, report to user |
| Empty context | Ask user for more details |

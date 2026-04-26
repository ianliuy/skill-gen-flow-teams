---
name: send
description: Draft a Teams message from context, get Codex review, then send to self via Teams MCP.
argument-hint: "<context: who to message and what to say>"
---

# Send Teams Message

Read and execute below with ultrathink.

## Prerequisites

Teams MCP must be available. Check by verifying Teams MCP tools exist (e.g., `teams_send_message`, `teams_list_chats`, or similar). If not available, report error and stop.

## Flow

1. Parse the user's context to identify **recipient**, **message intent**, and **tone**
2. Draft a structured message in HTML format for Teams
3. Save draft to `.genflow/teams/drafts/draft-YYYYMMDD-HHMMSS.md`
4. Run Codex review:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-message.sh" --recipient "<name>" --reason "<why>" --message-file "<path-to-draft>"
```

5. If `APPROVED` → send to self via Teams MCP tools (send the message to the current user's own chat as a self-note)
6. If `REVISION_NEEDED` → apply suggestions, update draft, re-run review
7. If `REJECT` → stop, report reason, do NOT send
8. Log the result to `.genflow/teams/history/`

## Message Draft Format

Write the draft to `.genflow/teams/drafts/draft-YYYYMMDD-HHMMSS.md`:

```markdown
# Teams Message Draft

## Recipient
<intended recipient — who this message is for>

## Message (HTML)
<p>message content here in HTML</p>

## Reason
Why this message is being sent

## Tone
casual-professional | formal | casual

## Urgency
normal | urgent | low
```

## Sending via Teams MCP

After Codex approval, use Teams MCP tools to send the message **to the user themselves** (self-note pattern):

1. The final message sent should include a header: `📧 To: {recipient} | 💡 Why: {reason}` followed by the actual message content
2. Use Teams MCP's send/chat tools to deliver to self
3. The user reviews in their Teams and manually forwards to the actual recipient

## Important Rules

- Messages MUST use HTML tags (`<p>`, `<b>`, `<table>`, etc.), NOT markdown
- Never send without Codex review (unless Codex is unavailable — warn user in that case)
- Always log to `.genflow/teams/history/`, even if review is rejected
- Send to SELF only — never directly to another person without explicit user action

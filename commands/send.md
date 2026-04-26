---
name: send
description: Draft a Teams message from context, get Codex review, then send.
argument-hint: "<context: who to message and what to say>"
---

# Send Teams Message

Read and execute below with ultrathink.

## Flow

1. Parse the user's context to identify **recipient**, **message intent**, and **tone**
2. Check `${CLAUDE_PLUGIN_ROOT}/config/known-recipients.json` for recipient info
3. Draft a structured message (HTML format for Teams)
4. Present the draft to the user and ask for confirmation
5. On approval, run Codex review:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-message.sh" --recipient "<name>" --reason "<why>" --message-file "<path-to-draft>"
```

6. If APPROVED → send:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/send-message.sh" --mode draft --message-file "<path-to-draft>"
```

7. Log the result to `.genflow/teams/history/`

## Message Draft Format

Write the draft to `.genflow/teams/drafts/draft-YYYYMMDD-HHMMSS.md`:

```markdown
# Teams Message Draft

## Recipient
<name>

## Message (HTML)
<p>message content here</p>

## Reason
Why this message is being sent

## Tone
casual-professional | formal | casual

## Send Mode
draft | direct | dry-run
```

## Important Rules

- Messages MUST use HTML tags (`<p>`, `<b>`, `<table>`, etc.), NOT markdown
- Never send without Codex review (unless review times out, in which case ask user)
- Always log to audit trail, even dry-run
- If recipient not in known-recipients.json, default to draft mode (send to user's draft chat)

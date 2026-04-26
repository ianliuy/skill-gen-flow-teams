---
name: send
description: Draft a Teams message from context, get Codex review (fail-closed), then send to self via Teams MCP.
argument-hint: "<context: who to message and what to say>"
---

# Send Teams Message

Read and execute below with ultrathink.

## Prerequisites

1. **Teams MCP** must be available — verify `SendMessageToSelf` tool exists. If not: report "Teams MCP not configured" and STOP.
2. **Copilot CLI** or **Codex CLI** must be installed — review gate uses Copilot CLI (`copilot -p -s`) if available, falls back to Codex CLI (`codex exec`). If neither found, STOP.

## Flow

1. Parse the user's context to identify **recipient**, **message intent**, and **tone**
2. If context is empty or unclear, ask for more details — do NOT proceed with a guess
3. Draft a structured HTML message
4. Save draft to `.genflow/teams/drafts/draft-YYYYMMDD-HHMMSS.md` with these sections:

```markdown
# Teams Message Draft

## Recipient
<intended recipient>

## Message (HTML)
<p>HTML content</p>

## Reason
<why sending>

## Tone
casual-professional | formal | casual

## Urgency
normal | urgent | low
```

5. Run Codex review (fail-closed — if this fails for ANY reason, STOP):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-message.sh" --recipient "<name>" --reason "<why>" --message-file "<draft-path>"
```

6. Parse the FIRST TOKEN of the output:
   - `APPROVED` → proceed to send
   - `REVISION_NEEDED:` → revise draft, re-run review (max 2 retries)
   - `REJECT:` → STOP, report reason, do NOT send
   - Anything else (including errors) → STOP, do NOT send

7. Write audit JSON to `.genflow/teams/history/` with status `sending` BEFORE attempting send

8. Send via `SendMessageToSelf`:
   - `contentType`: `"html"`
   - `content`: Header + message body:
     ```
     <b>📧 To:</b> {recipient}<br>
     <b>💡 Why:</b> {reason}<br>
     <hr>
     {message_html}
     ```

9. Update audit JSON: `status: "sent"` + `teams_message_id` on success, `status: "error"` on failure

10. Report result to user

## Critical Rules

- Messages MUST use HTML tags, NOT markdown — Teams does not render markdown
- Review gate is **fail-closed**: no auto-approve, no skip, no override
- Max 2 revision retries for `REVISION_NEEDED`
- Always write audit JSON, even on failure/rejection
- Send to SELF only — never directly to another person

# genflow-teams

Lightweight Claude Code plugin for sending Teams messages with AI-assisted drafting and Codex review.

## Flow

```
User context → AI draft (recipient + message + reason) → Codex review → Send via Teams
```

## Quick Start

```bash
# In Claude Code:
/teams:send 提醒 Rohan 明天 standup 改到 10am

# Or with more context:
/teams:send 跟 Rohan 说一下昨天 PR review 的 feedback 已经 address 了，让他 re-review
```

## Structure

```
├── .claude-plugin/plugin.json   # Plugin metadata
├── commands/send.md             # /teams:send command
├── skills/teams-send/SKILL.md   # Core skill definition
├── scripts/
│   ├── review-message.sh        # Codex review gate
│   └── send-message.sh          # Send wrapper (teams_draft.py)
├── config/
│   ├── default_config.json      # Paths, defaults
│   └── known-recipients.json    # Recipient → chat_id mapping
└── .genflow/teams/
    ├── drafts/                  # Message drafts
    ├── history/                 # Audit trail (JSON)
    └── reviews/                 # Codex review results
```

## Dependencies

- `teams_draft.py` — Teams Graph API sender (path configured in `config/default_config.json`)
- `teams-auto-refresh.py` — Token refresh from Chrome
- `codex` CLI — For review gate (optional, auto-approves if unavailable)

## Configuration

Edit `config/default_config.json`:
- `teams_draft_script`: Path to teams_draft.py
- `draft_chat_id`: Default draft chat for 1:1 messages
- `default_tone`: casual-professional | formal | casual
- `codex_model`: Model for review (default: gpt-5.4:high)

Edit `config/known-recipients.json` to add recipients with chat IDs for direct send.

## Send Modes

| Mode | Description |
|------|-------------|
| `draft` | Send to your draft chat (default, safe for 1:1) |
| `direct` | Send directly to a group chat (needs chat_id) |
| `dry-run` | Generate draft + review only, don't send |

## Audit Trail

Every message (including dry-run) is logged to `.genflow/teams/history/YYYYMMDD-HHMMSS.json` with full context: recipient, message, reason, review result, timestamp.

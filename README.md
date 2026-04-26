# genflow-teams

Lightweight plugin for sending Teams messages with AI-assisted drafting and Codex review.

Works with both **Copilot CLI** and **Claude Code** — same plugin structure.

## Flow

```
User context → AI draft (recipient + message + reason) → Codex review → Send to self via Teams MCP
```

## Quick Start

```bash
# Invoke the skill:
/genflow-teams:send 提醒 Rohan 明天 standup 改到 10am

# With more context:
/genflow-teams:send 跟 Rohan 说一下昨天 PR review 的 feedback 已经 address 了，让他 re-review
```

## Prerequisites: Teams MCP

This plugin sends messages via **Teams MCP** (not scripts or Graph token hacking).

### Copilot CLI

Add to `~/.copilot/mcp-config.json`:

```json
{
  "mcpServers": {
    "microsoft-teams": {
      "url": "https://agent365.svc.cloud.microsoft/agents/tenants/72f988bf-86f1-41af-91ab-2d7cd011db47/servers/mcp_TeamsServer",
      "type": "http"
    }
  }
}
```

### VS Code

Add to `.vscode/mcp.json` or user-level MCP settings:

```json
{
  "servers": {
    "microsoft-teams": {
      "url": "https://agent365.svc.cloud.microsoft/agents/tenants/72f988bf-86f1-41af-91ab-2d7cd011db47/servers/mcp_TeamsServer",
      "type": "http"
    }
  }
}
```

Auth uses your Microsoft tenant identity automatically — no token scripts needed.

Source: [AccountUX AI Tools (eng.ms)](https://eng.ms/docs/microsoft-security/identity/auth/decentralized-identities/decentralized-identity-services/authentication-experiences-wiki/authx/alc-ad-msa-accountux/accountux-ai-tools)

## Structure

```
├── .claude-plugin/plugin.json   # Plugin metadata
├── commands/send.md             # /genflow-teams:send command
├── skills/teams-send/SKILL.md   # Core skill (flow: draft → review → send)
├── scripts/
│   └── review-message.sh        # Codex review gate
├── config/
│   ├── default_config.json      # Defaults (tone, codex model)
│   └── known-recipients.json    # Recipient metadata (optional)
└── .genflow/teams/
    ├── drafts/                  # Message drafts (md files)
    ├── history/                 # Audit trail (JSON)
    └── reviews/                 # Codex review results
```

## Dependencies

- **Teams MCP** — HTTP MCP server (see Prerequisites above)
- **codex CLI** — For review gate (optional; auto-approves if unavailable)

## Plugin vs Skill

- **Plugin** = the installable package (this repo)
- **Skill** = a capability within the plugin (this plugin has 1 skill: `teams-send`)
- Humanize = 1 plugin with ~5 skills. This = 1 plugin with 1 skill.

## Audit Trail

Every message is logged to `.genflow/teams/history/YYYYMMDD-HHMMSS.json` with: recipient, message, reason, review result, timestamp.

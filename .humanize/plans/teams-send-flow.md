# genflow-teams v1: Self-Send Teams Messaging with Codex Review

## Goal Description

Build a lightweight Copilot CLI / Claude Code plugin (`genflow-teams`) that provides a single skill (`teams-send`). When invoked with free-text context, the skill drafts a Teams message (recipient, HTML content, reason), sends it through a fail-closed Codex review gate, and delivers the approved message to the user's own Teams "Notes to Self" chat via the Teams MCP `SendMessageToSelf` tool. Every invocation is logged to a local JSON audit trail.

v1 scope is **self-send only** — the message is always delivered to the invoking user, who can manually forward it. Direct send to other people is explicitly out of scope.

## Acceptance Criteria

Following TDD philosophy, each criterion includes positive and negative tests for deterministic verification.

- AC-1: Structured draft generation from free-text context
  - Positive Tests (expected to PASS):
    - Input "提醒 Rohan 明天 standup 改到 10am" produces a draft with all 5 fields: recipient, message_html, reason, tone, urgency
    - Input "tell my manager the PR is ready for review" produces a draft where message_html uses HTML tags only (no markdown)
    - Draft file is written to `.genflow/teams/drafts/draft-YYYYMMDD-HHMMSS.md` with deterministic section headers
  - Negative Tests (expected to FAIL):
    - Empty input → skill asks for more context, does NOT produce a draft
    - Draft with markdown syntax (`**bold**`, `- list`) → fails HTML-only validation

- AC-2: Codex review gate is fail-closed
  - Positive Tests (expected to PASS):
    - Draft with clean content → Codex returns `APPROVED` → flow continues to send
    - Draft with placeholder text → Codex returns `REVISION_NEEDED: <suggestions>` → flow revises and re-reviews (max 2 retries)
    - Draft with sensitive info (password, token) → Codex returns `REJECT: <reason>` → flow stops, no send
  - Negative Tests (expected to FAIL):
    - Codex CLI not installed → flow STOPS with error, does NOT auto-approve
    - Codex times out → flow STOPS with error, does NOT auto-approve
    - Codex returns unparseable output → flow STOPS with error, does NOT send
  - AC-2.1: Review output is strictly parseable
    - Positive: Output starts with exactly `APPROVED`, `REVISION_NEEDED:`, or `REJECT:`
    - Negative: Output like `APPROVED (timeout, auto-approved)` is rejected as invalid

- AC-3: Approved message sent to self via Teams MCP
  - Positive Tests (expected to PASS):
    - After `APPROVED`, message is sent via `SendMessageToSelf` with HTML content type
    - Sent message includes header (`📧 To: {recipient}`, `💡 Why: {reason}`) followed by message body
    - Message renders correctly in Teams (bold, lists, line breaks work)
  - Negative Tests (expected to FAIL):
    - Teams MCP not configured → flow STOPS with clear error message, no send attempt
    - Send fails (network error) → error is logged, user is notified

- AC-4: Audit trail for every invocation
  - Positive Tests (expected to PASS):
    - Successful send → JSON file in `.genflow/teams/history/` with: run_id, timestamp, intended_recipient, message_html, reason, tone, urgency, review_result, review_raw, status ("sent"), teams_message_id
    - Rejected send → JSON file with status "rejected", review_result, review_raw
    - Failed send → JSON file with status "error", error field populated
  - Negative Tests (expected to FAIL):
    - Audit file is written BEFORE send attempt (audit must record intent even if send fails)
    - Missing any required field in audit JSON → schema validation fails

- AC-5: Portable review script with Windows parity
  - Positive Tests (expected to PASS):
    - `review-message.sh` runs on Git Bash (Windows) and native bash (Linux/Mac)
    - `review-message.cmd` Windows launcher calls the `.sh` via Git Bash
    - Script parses `--recipient`, `--reason`, `--message-file` args correctly
    - Script exits non-zero when Codex is unavailable or returns invalid output
  - Negative Tests (expected to FAIL):
    - Draft content with shell metacharacters does not break the review script (prompt injection resistance)
    - Missing required args → exits with error, does not call Codex

- AC-6: Plugin installable and functional
  - Positive Tests (expected to PASS):
    - Plugin structure valid: `.claude-plugin/plugin.json`, `skills/`, `commands/`, `scripts/`
    - `/genflow-teams:send <context>` invokes the skill correctly
    - All files consistent: no references to `teams_draft.py`, no auto-approve language
  - Negative Tests (expected to FAIL):
    - Plugin with missing SKILL.md → installation fails or skill not found

## Path Boundaries

Path boundaries define the acceptable range of implementation quality and choices.

### Upper Bound (Maximum Acceptable Scope)
The plugin provides a complete draft-review-send flow with: structured draft generation from any free-text input, fail-closed Codex review with max 2 revision retries, self-send via Teams MCP, per-invocation JSON audit trail with stable schema, Windows `.cmd` launcher parity, automated fixture tests for review parsing and audit schema, and prompt-injection-resistant review script.

### Lower Bound (Minimum Acceptable Scope)
The plugin generates a draft, sends it through Codex review (fail-closed), sends approved messages to self via `SendMessageToSelf`, and logs each invocation to a JSON file. Review script handles basic args and strict output parsing. Plugin is installable.

### Allowed Choices
- Can use: Teams MCP `SendMessageToSelf` tool, `codex exec` for review, bash scripts with `.cmd` launchers, JSON for audit trail, HTML for message formatting
- Cannot use: `teams_draft.py` or Chrome token extraction, auto-approve on Codex failure, markdown in Teams messages, direct send to other users, hardcoded chat IDs

## Feasibility Hints and Suggestions

### Conceptual Approach

The plugin is primarily a set of instruction files (SKILL.md, send.md) that guide the AI through the flow, plus one bash script (review-message.sh) that calls Codex. The AI directly calls Teams MCP tools — no wrapper script needed for send.

Pseudocode for the flow:
```
1. AI parses user context → extracts recipient, intent, tone
2. AI generates HTML message + reason
3. AI writes draft to .genflow/teams/drafts/draft-{timestamp}.md
4. AI calls: bash review-message.sh --recipient X --reason Y --message-file Z
5. IF output starts with "APPROVED":
     AI calls SendMessageToSelf(content=formatted_html, contentType="html")
     AI writes audit JSON with status="sent"
6. ELIF output starts with "REVISION_NEEDED:":
     AI revises draft based on suggestions, re-runs review (max 2 retries)
7. ELIF output starts with "REJECT:":
     AI writes audit JSON with status="rejected", reports to user
8. ELSE:
     AI writes audit JSON with status="error", stops
```

### Relevant References
- `skills/teams-send/SKILL.md` — current flow definition (needs rewrite for v1 scope)
- `commands/send.md` — command entry point (needs update)
- `scripts/review-message.sh` — review gate (needs hardening: fail-closed, strict parsing, prompt injection resistance)
- `config/default_config.json` — defaults
- Teams MCP tool `SendMessageToSelf` — verified working (chatId: 48:notes, message ID returned)

## Dependencies and Sequence

### Milestones

1. **Milestone 1: Core flow rewrite** — Update SKILL.md and send.md for v1 self-send-only scope with fail-closed semantics
   - Phase A: Rewrite SKILL.md with v1 constraints
   - Phase B: Rewrite commands/send.md to match

2. **Milestone 2: Review script hardening** — Make review-message.sh production-ready
   - Phase A: Remove auto-approve paths, add strict output parsing
   - Phase B: Add prompt injection resistance (stdin-fed prompt, not shell interpolation)
   - Phase C: Add Windows `.cmd` launcher
   - Phase D: Add max-retry bound for REVISION_NEEDED loop

3. **Milestone 3: Audit trail** — Implement structured logging
   - Phase A: Define strict JSON schema with all required fields
   - Phase B: Write audit before send attempt (capture intent even on failure)

4. **Milestone 4: Plugin cleanup** — Ensure consistency and installability
   - Phase A: Update README, plugin.json
   - Phase B: Remove stale references (teams_draft.py, auto-approve, direct-send)
   - Phase C: Remove or quarantine known-recipients.json (not used in v1)

5. **Milestone 5: Testing** — Automated fixture tests
   - Phase A: Review parsing tests (APPROVED, REVISION_NEEDED, REJECT, invalid output)
   - Phase B: Audit schema validation tests
   - Phase C: End-to-end manual verification via Teams MCP

## Task Breakdown

Each task must include exactly one routing tag:
- `coding`: implemented by Claude
- `analyze`: executed via Codex (`/humanize:ask-codex`)

| Task ID | Description | Target AC | Tag | Depends On |
|---------|-------------|-----------|-----|------------|
| task1 | Rewrite SKILL.md for v1: self-send only, fail-closed review, SendMessageToSelf, max 2 revision retries, strict review parsing | AC-1, AC-2, AC-3 | coding | - |
| task2 | Rewrite commands/send.md: match v1 flow, reference SendMessageToSelf, no auto-approve | AC-1, AC-6 | coding | task1 |
| task3 | Harden review-message.sh: remove auto-approve, strict first-token parsing, stdin-fed prompt (not shell interpolation), non-zero exit on invalid output, separate model/effort args | AC-2, AC-5 | coding | - |
| task4 | Add review-message.cmd Windows launcher (follow humanize pattern) | AC-5 | coding | task3 |
| task5 | Implement audit trail: define JSON schema, create audit-write helper in review/send flow, write before send | AC-4 | coding | task1 |
| task6 | Update plugin.json, README, config: remove stale refs, quarantine known-recipients.json, document v1 scope | AC-6 | coding | task1 |
| task7 | Add automated tests: review output parsing fixtures, audit schema validation | AC-2, AC-4, AC-5 | coding | task3, task5 |
| task8 | End-to-end verification: invoke skill -> draft -> review -> send to self -> check Teams | AC-1 through AC-6 | analyze | task1-task7 |

## Claude-Codex Deliberation

### Agreements
- v1 = self-send only (removes recipient-resolution risk, proves full loop)
- 3-step flow (DRAFT → REVIEW → SEND) is minimal and correct
- Fail-closed Codex gate is appropriate for messaging side effects
- HTML-only payloads for Teams compatibility
- Per-invocation JSON audit trail for traceability
- One plugin, one skill is right for v1

### Resolved Disagreements
- **Auto-approve on timeout**: First Codex flagged as false safety signal → Claude agreed, made fail-closed. Second Codex confirmed.
- **Hardcoded chatId 48:notes**: Second Codex flagged as brittle → Claude agreed, use `SendMessageToSelf` tool (no hardcoded ID needed).
- **Windows .cmd parity**: Second Codex flagged as REQUIRED → Claude agreed, added task4.
- **Revision loop bound**: Second Codex flagged unbounded loop → Claude agreed, max 2 retries.
- **Automated tests**: Second Codex flagged core safety logic untested → Claude agreed, added task7.
- **Prompt injection**: Second Codex flagged draft as untrusted input → Claude agreed, task3 uses stdin-fed prompt.

### Convergence Status
- Final Status: `converged`
- Rounds: 2 (first-pass analysis + one convergence round)
- All REQUIRED_CHANGES accepted and incorporated

## Pending User Decisions

- DEC-1: Codex outage override for self-send
  - Claude Position: No override in v1. If Codex is down, user can type in Teams directly. The skill's value proposition is reviewed messaging.
  - Codex Position: Consider an explicit `--force` flag for self-send-only mode.
  - Tradeoff Summary: Override adds flexibility but undermines the review gate. Self-send is low-risk but sets precedent.
  - Decision Status: Claude decided: No override in v1. Revisit if user feedback demands it.

## Implementation Notes

### Code Style Requirements
- Implementation code and comments must NOT contain plan-specific terminology such as "AC-", "Milestone", "Step", "Phase", or similar workflow markers
- These terms are for plan documentation only, not for the resulting codebase
- Use descriptive, domain-appropriate naming in code instead

## Output File Convention

This template is used to produce the main output file (e.g., `plan.md`).

### Translated Language Variant

When `alternative_plan_language` resolves to a supported language name through merged config loading, a translated variant of the output file is also written after the main file. Humanize loads config from merged layers in this order: default config, optional user config, then optional project config; `alternative_plan_language` may be set at any of those layers. The variant filename is constructed by inserting `_<code>` (the ISO 639-1 code from the built-in mapping table) immediately before the file extension:

- `plan.md` becomes `plan_<code>.md` (e.g. `plan_zh.md` for Chinese, `plan_ko.md` for Korean)
- `docs/my-plan.md` becomes `docs/my-plan_<code>.md`
- `output` (no extension) becomes `output_<code>`

The translated variant file contains a full translation of the main plan file's current content in the configured language. All identifiers (`AC-*`, task IDs, file paths, API names, command flags) remain unchanged, as they are language-neutral.

When `alternative_plan_language` is empty, absent, set to `"English"`, or set to an unsupported language, no translated variant is written. Humanize does not auto-create `.humanize/config.json` when no project config file is present.

--- Original Design Draft Start ---

# Idea: Teams Contextual Message Skill

## 一句话概述

一个轻量级 Claude Code plugin，接收自由文本上下文后综合分析、草拟 Teams 消息（含收件人、内容、发送理由），经 Codex review gate 通过后自动发送。

## 动机 / Why

当前发 Teams 消息的流程是手动的：用户自己想好内容 → 调用 `teams_draft.py` 发送。问题是：

1. **上下文散落**：需要发消息的原因可能来自多个来源（会议笔记、邮件、代码 review、thread tree 里的计划），用户需要手动综合
2. **质量不一致**：凌晨写的消息和白天写的质量差很多，没有 review gate
3. **Audit trail 缺失**：发了什么、为什么发、什么时候发，没有记录

这个 skill 解决的核心问题是：**把"给某人发条消息"这个意图，变成一个有 AI 辅助综合、有 Codex review、有 audit trail 的结构化流程**。

## 用户体验 / How it feels

```
用户: /teams:send 提醒 Rohan 明天 standup 改到 10am，因为我有个冲突的会议

→ AI 综合上下文，草拟消息：
  📧 收件人: Rohan Kasture
  📝 消息: Hi Rohan, heads up — I have a conflicting meeting tomorrow, 
           so I'd like to move our standup to 10am. Does that work for you?
  💡 理由: 用户有会议冲突，需要协调 standup 时间

→ Codex review: ✅ 语气合适，内容清晰，无敏感信息
→ 发送到 Draft Chat（用户确认后可手动转发给 Rohan）
→ 记录到 .genflow/teams/history/
```

## 核心设计

### 流程（3 步，不是 humanize 的 5+ 步）

```
DRAFT → REVIEW → SEND
```

1. **DRAFT**: AI 分析用户上下文，生成结构化消息草稿（recipient, message, reason）
2. **REVIEW**: Codex 作为独立 reviewer，检查：
   - 语气是否合适（professional? casual? 取决于收件人关系）
   - 内容是否准确（有没有 hallucinate 细节）
   - 是否该发（有没有更好的沟通方式）
   - 有没有敏感信息泄露风险
3. **SEND**: 通过 `teams_draft.py` 发送到 draft chat 或直发群聊

### 消息格式

```json
{
  "recipient": "Rohan Kasture",
  "chat_id": "19:meeting_ZDlm...@thread.v2",  // optional, 已知群聊直发
  "message_html": "<p>Hi Rohan, ...</p>",
  "reason": "用户有会议冲突，需要协调 standup 时间",
  "tone": "casual-professional",
  "urgency": "normal"
}
```

### 发送模式

| 模式 | 说明 | 何时使用 |
|------|------|---------|
| `draft` | 发到自己的 draft chat，手动转发 | 1:1 消息（Graph API 限制） |
| `direct` | 直发群聊/会议聊天 | 已知 chat_id 的群聊 |
| `dry-run` | 只生成草稿不发送 | 调试、批量预览 |

## 技术方案

### 作为 Plugin（Copilot CLI + Claude Code 通用）

Plugin = 可安装的包，Skill = 包里的能力。这个 plugin 只有 1 个 skill（`teams-send`）。

```
skill-gen-flow-teams/
├── .claude-plugin/
│   └── plugin.json          # 插件元数据
├── skills/
│   └── teams-send/
│       └── SKILL.md         # 核心 skill 定义（flow diagram）
├── commands/
│   └── send.md              # /genflow-teams:send 命令入口
├── scripts/
│   └── review-message.sh    # Codex review 脚本
├── config/
│   ├── known-recipients.json # 已知收件人元数据（可选）
│   └── default_config.json   # 默认配置
├── .genflow/
│   └── teams/
│       └── history/          # 发送历史（audit trail）
└── README.md
```

### 发送机制：Teams MCP（不是 teams_draft.py）

使用 Teams MCP server（HTTP 类型），通过正式的 Microsoft 租户认证发送消息。不需要从 Chrome 提取 token、不需要每小时刷新、不需要 hacky 脚本。

Teams MCP 配置（加到 `~/.copilot/mcp-config.json` 或 `.vscode/mcp.json`）：

```json
{
  "microsoft-teams": {
    "url": "https://agent365.svc.cloud.microsoft/agents/tenants/72f988bf-86f1-41af-91ab-2d7cd011db47/servers/mcp_TeamsServer",
    "type": "http"
  }
}
```

Teams MCP 能力（from eng.ms docs）：
- 列出聊天、创建 1:1/群聊
- 发送消息（1:1、群聊、频道）
- 列出频道、创建频道帖子、回复线程
- 列出团队、获取团队详情

AI 直接调用 Teams MCP 工具发消息，不需要包装脚本。

### 依赖

- **Teams MCP** — HTTP MCP server（正式认证，无需本地安装）
- `codex` CLI — Codex review（通过 review-message.sh 脚本）

### 配置：已知收件人（可选）

```json
{
  "recipients": {
    "Rohan Kasture": {
      "display_name": "Rohan Kasture",
      "relationship": "teammate",
      "default_tone": "casual-professional"
    }
  }
}
```

## Codex Review Gate 设计

Codex review 的 prompt 模板：

```
你是 Teams 消息 reviewer。审查以下消息草稿：

收件人: {recipient}
消息: {message_html}
发送理由: {reason}
语气设定: {tone}

请检查：
1. 语气是否适合收件人关系？
2. 内容是否准确、完整？（没有 placeholder、没有 hallucinate 的细节）
3. 是否有更好的沟通方式？（比如应该当面说而不是 Teams？）
4. 有没有敏感信息（密码、token、个人隐私）？
5. HTML 格式是否正确？

输出：
- APPROVED: 如果消息可以发送
- REVISION_NEEDED: 如果需要修改（附具体建议）
- REJECT: 如果不应该发送（附理由）
```

## 边界 / Scope

### 在 scope 内

- 单条消息的 draft → review → send 流程
- 结构化 audit trail（谁、什么、为什么、什么时候）
- 已知收件人的快速匹配
- Codex review gate

### 不在 scope 内（未来可以扩展）

- 批量消息（一次给多人发不同内容）
- 自动 context 拉取（从 calendar/email 自动获取上下文）
- 消息模板系统
- 读取 Teams 回复并自动跟进
- 复杂的多轮对话编排

## 与现有工具的关系

| 工具 | 用途 | 关系 |
|------|------|------|
| **Teams MCP** | 发送消息（1:1、群聊、频道） | 本 skill 的发送层 |
| `workiq-ask_work_iq` | 读取邮件/Teams（只读） | 可作为 context 来源 |
| `codex` CLI | Review gate | 通过 review-message.sh 调用 |
| ~~`teams_draft.py`~~ | ~~底层发送~~ | **已弃用** — Teams MCP 替代 |
| ~~`teams-auto-refresh.py`~~ | ~~Token 刷新~~ | **已弃用** — Teams MCP 自带认证 |

## 成功标准

1. 能通过 `/teams:send <自由文本>` 完成一条消息的发送
2. Codex review gate 能拦住有问题的消息
3. 每条发送的消息有完整 audit trail（recipient, message, reason, timestamp, review_result）
4. 从输入到发送 < 60 秒（不含 Codex review 等待时间）


--- Original Design Draft End ---

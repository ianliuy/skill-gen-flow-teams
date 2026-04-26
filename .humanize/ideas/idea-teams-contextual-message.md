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
用户: /teams:send remind Alice tomorrow's standup is moved to 10am, I have a conflicting meeting

→ AI 综合上下文，草拟消息：
  📧 收件人: Alice Smith
  📝 消息: Hi Alice, heads up — I have a conflicting meeting tomorrow, 
           so I'd like to move our standup to 10am. Does that work for you?
  💡 理由: 用户有会议冲突，需要协调 standup 时间

→ AI review: ✅ 语气合适，内容清晰，无敏感信息
→ 发送到自己的 Notes to Self（用户手动转发给 Alice）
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
  "recipient": "Alice Smith",
  "chat_id": "19:meeting_xxx...@thread.v2",  // optional
  "message_html": "<p>Hi Alice, ...</p>",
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

Teams MCP 能力：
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
    "Alice Smith": {
      "display_name": "Alice Smith",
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

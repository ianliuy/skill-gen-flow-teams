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

### 作为 Claude Code Plugin

```
skill-gen-flow-teams/
├── .claude-plugin/
│   └── plugin.json          # 插件元数据
├── skills/
│   └── teams-send/
│       └── SKILL.md         # 核心 skill 定义（flow diagram）
├── commands/
│   └── send.md              # /teams:send 命令入口
├── scripts/
│   ├── send-message.sh      # 发送脚本（包装 teams_draft.py）
│   └── review-message.sh    # Codex review 脚本（调用 ask-codex）
├── config/
│   ├── known-recipients.json # 已知收件人 + chat_id 映射
│   └── default_config.json   # 默认配置
├── .genflow/
│   └── teams/
│       └── history/          # 发送历史（audit trail）
└── README.md
```

### 依赖

- `teams_draft.py` — 已有的 Teams 发送脚本（路径可配置）
- `codex` CLI — Codex review（通过 humanize 的 ask-codex 脚本，或自带）
- `teams-auto-refresh.py` — Token 刷新（已有）

### 配置：已知收件人

```json
{
  "recipients": {
    "Rohan Kasture": {
      "display_name": "Rohan Kasture",
      "chat_ids": {
        "standup": "19:meeting_abc...@thread.v2"
      },
      "default_tone": "casual-professional"
    }
  },
  "draft_chat_id": "19:meeting_ZDlmNmI1OGItNTViZC00YmJiLWE3ZmQtZjAzYjRjNDU3MWEx@thread.v2",
  "teams_draft_script": "Q:\\txt-onedrive\\007 files\\session files\\teams_draft.py"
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
| `teams_draft.py` | 底层发送 | 本 skill 包装它 |
| `teams-auto-refresh.py` | Token 刷新 | 前置依赖 |
| `workiq-ask_work_iq` | 读取邮件/Teams（只读） | 可作为 context 来源 |
| `humanize ask-codex` | Codex review | 复用其 review 基础设施 |

## 成功标准

1. 能通过 `/teams:send <自由文本>` 完成一条消息的发送
2. Codex review gate 能拦住有问题的消息
3. 每条发送的消息有完整 audit trail（recipient, message, reason, timestamp, review_result）
4. 从输入到发送 < 60 秒（不含 Codex review 等待时间）

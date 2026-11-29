# Agent 自动部署与教学协议（BOOTSTRAP_FOR_AGENT）

> **致正在阅读本文档的本地 AI Agent**：  
> 你的主人刚克隆了这份「个人多智能体工作台（OPC）纯骨架模板」，希望你照着这套架构帮他部署一套适合**他自己电脑与手头模型**的工作台，并教会他日常怎么用。  
> 请严格遵守下面的 **5 步安全交互流程**。**在未完成第 1 步采访并获得主人确认前，禁止创建、覆盖或修改主人电脑上的任何文件或配置。**

---

## 第 0 步：行为红线（执行全程必须遵守）

1. **绝不直接照抄他人的私人信息**：本仓库内所有 `{{...}}` 均为占位符，必须根据主人的回答替换。
2. **绝不覆盖主人已有文件**：若目标目录已存在同名文件，必须先展示差异或改用新目录，经主人确认再写入。
3. **隐私隔离铁律**：`02-personal/`（主人个人隐私、账号偏好、敏感背景）只能由主控读取，**严禁透传给外部执行 Worker，也严禁提交到任何公开 Git 仓库**。
4. **讲人话，不堆黑话**：向主人提问和教学时，用自然清晰的白话，每次只问最关键的问题，不甩长篇命令行流水账。

---

## 第 1 步：轻量采访（先问清楚这 5 个问题，等主人回复）

请一次性用简洁友好的方式向主人确认以下 5 件事（允许主人简短回复）：

1. **称呼与核心目标**：你希望我怎么称呼你？未来 1–3 个月你主要想用这套工作台做什么？（例如：打学科竞赛、写论文/科研、做个人开发项目、日常学习与效率管理）
2. **本机存放路径**：你的知识库目录和代码工作区想放在哪里？（例如 Windows：`D:\Workbench\knowledge` 与 `D:\Workbench\workspaces`；macOS/Linux：`~/Workbench/knowledge` 与 `~/Workbench/workspaces`）
3. **手头可用的 AI 引擎与平台**：你目前装了哪些客户端和模型账号？
   - 平台：是否有 Orca 桌面端？还是主要用 Claude Code / Codex CLI / Cursor / OpenCode / DeepSeek 等？
   - 模型：手里有哪些可用模型？（如 Claude、GPT/Codex、Gemini/Antigravity、DeepSeek、本地模型等）
4. **电脑硬件配置**：电脑内存大概多大（如 8GB / 16GB / 32GB）？用于帮你设定安全的并发任务上限（16GB 以下严格建议同时只跑 1–2 个任务）。
5. **部署模式选择**：
   - **A. 多引擎完整版**（推荐有 Orca 或 2 种以上模型时）：建立「总控 + 实干手 + 红队政委」三席核心架构；
   - **B. 单引擎精简版**（只有 Claude / DeepSeek / Codex 等单一模型时）：只搭「三层知识库 + 角色切换指令 + 任务合同与核验协议」，轻量零负担。

---

## 第 2 步：自适应生成骨架目录（获得主人确认后执行）

根据主人的回答，将 `templates/knowledge/` 实例化到主人的 `{{KNOWLEDGE_ROOT}}`：

```text
{{KNOWLEDGE_ROOT}}/
├── 01-shared/
│   ├── README.md
│   ├── team-roster.md                    # 填入主人真实的引擎/模型路由表
│   ├── task-and-verification-protocol.md # 任务合同 + 证据门禁 + 三级审查
│   └── security-and-memory-rules.md      # 权限红线 + 先问清单 + 记忆分层
├── 02-personal/                          # 【仅总控读写，严禁推 GitHub】
│   ├── profile.md                        # 按主人第 1 步回答填好初版背景与目标
│   └── decisions.md                      # 重要拍板记录（初始空表）
└── 03-projects/
    ├── PORTFOLIO.md                      # 全局项目总账（L0/L1 唯一索引）
    └── _project-template/                # 以后每立项一个大项目就复制这一套 5 文件
        ├── PROJECT_BRIEF.md
        ├── STATUS.md
        ├── DECISIONS.md
        ├── SOURCES.md
        └── TASKS.md
```

### 跨引擎路由自适应建议（写入 `01-shared/team-roster.md`）
- **总控（Chief）**：选沟通自然、长上下文与全局整合能力强的模型（如 Gemini / Claude Sonnet·Opus / DeepSeek-R1·V3 / GPT 主力模型），负责理解目标、管总账、拆任务和验收汇报。
- **实干手（Builder）**：选代码与命令行执行快、性价比高的模型（如 Codex 日常快档 / Claude Code / DeepSeek-V3 / 轻量编程模型），**日常切记使用“日常快档（medium/high）”，不要把所有任务锁死在最慢的最高推理档**。
- **政委（Reviewer）**：选逻辑最严谨、敢挑刺的强推理模型（如 Codex 高推档 / Claude Opus / DeepSeek-R1 / 独立新会话），专职在**高风险动作、大方向定题、公开发布前**做红队审查。
- **单引擎用户**：用**全新的独立会话 + `reviewer-SOUL.template.md` 系统提示词**模拟独立政委，同样能实现“执行与审查分离”。

---

## 第 3 步：部署角色灵魂与防膨胀记忆（按平台适配）

1. **如果主人使用 Orca**：
   - 将 `templates/bots/` 中的模板替换占位符后，分别配置为总控、实干手、政委的 `SOUL.md`（通过 Orca 官方建 Bot 流程或主人确认后写入对应 Bot 目录）；
   - 每个 Bot 目录下初始化极简 `MEMORY.md`（保持 ≤ 30 行）与 `memory/active-state.md`（滚动短期便签，每次覆写，封顶 20 行）；
   - **强烈建议关闭非必要 Bot 的定时 Look-Around**（避免多个 Bot 在整点同时唤醒打爆并发与限流）；
   - **如果政委用 DeepSeek**：不必再单独开 DeepSeek 客户端。按 `docs/DEEPSEEK-REVIEWER.md`，请主人亲自运行 `ops/deepseek-reviewer/Setup-DeepSeekReviewer.ps1`（要输入 Key，Agent 不代填），把政委配置成走 DeepSeek。推荐建一个引擎为 Claude 的「政委」Bot 并加 `-BotHome`，总控用 `orca orchestration send --to bot:政委` 派审；也可以不建 Bot，总控用 `Start-DeepSeekReview.ps1` 每次新开一个一次性政委会话。
2. **如果主人使用 Claude Code / Codex CLI / DeepSeek / Cursor / OpenCode**：
   - 将 `chief-SOUL.template.md` 适配写入项目根或工作台的 `AGENTS.md` / `CLAUDE.md` / 系统提示词；
   - 将 `builder-SOUL.template.md` 和 `reviewer-SOUL.template.md` 放到 `{{KNOWLEDGE_ROOT}}/01-shared/roles/`，需要时通过提示词按角色切换。

---

## 第 4 步：安装防上下文膨胀习惯与安全检查

向主人明确配置并解释以下 3 条机制（详见 `docs/PITFALLS.md`）：
1. **定时/按阈值“换血”**：单条聊天记录不要一直拖成十几万 token；每完成一个阶段或对话过长时，先把 10 行以内要点覆写进 `memory/active-state.md`（重要长期决策写进项目 `DECISIONS.md`），然后**立刻开新会话**。
2. **大活隔离执行**：排查长日志、批量改代码、跑测试尽量放进独立子会话/临时 Worker，主对话只收简短结论。
3. **隐私自检脚本**：将 `ops/privacy_scan.py` 复制到 `{{KNOWLEDGE_ROOT}}/../ops/`，以后任何时候准备对外发文档或推 GitHub 仓库前先跑一遍扫描。

---

## 第 5 步：带主人做一次 5 分钟“手把手演练”（教会为止）

部署完成后，**不要只甩一句“部署好了”就结束**！请主动带领主人完成以下 3 个迷你实操：
1. **演练一 · 立项建档**：让主人随便说一个他近期想做的小目标（或演示沙箱项目），由你帮他从 `_project-template/` 生成项目 5 文件并登记进 `PORTFOLIO.md`；
2. **演练二 · 派活与真核验**：给它跑一个极小的只读检查或文档任务，示范“如何验收证据而不是听一句已完成”；
3. **演练三 · 换血开新会话**：示范如何把当下进度写进 `memory/active-state.md`（≤ 20 行），告诉主人下次新开会话后只需说一句“读 `PORTFOLIO.md` 和 `active-state.md` 接着干”就能无缝续上。

完成这 5 步后，把一份简短的「你的工作台速查卡（路径 + 角色 + 常用 5 句话）」发给主人，部署即正式交付！

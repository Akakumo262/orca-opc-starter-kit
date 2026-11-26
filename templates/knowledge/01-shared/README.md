# 第一层：共通知识（Shared Knowledge）

存放所有角色、所有项目共通的**最小核心宪法**。保持精简，避免拖慢每一次对话。

## 文件索引

| 文件 | 用途 | 读取范围 |
| :--- | :--- | :--- |
| [team-roster.md](team-roster.md) | 角色分工、跨引擎路由表与并发上限 | 所有角色必读 |
| [task-and-verification-protocol.md](task-and-verification-protocol.md) | 任务合同、交付证据清单、真机核验门禁与 L0/L1/L2 审查 | 所有角色必读 |
| [security-and-memory-rules.md](security-and-memory-rules.md) | 权限红线、高风险先问清单、隐私隔离与四层记忆 | 所有角色必读 |

## 五层上下文边界

1. **`{{KNOWLEDGE_ROOT}}/01-shared/`**：共通宪法（只读；仅主人确认后修改）。
2. **`{{KNOWLEDGE_ROOT}}/02-personal/`**：主人长期背景、偏好与私密决策（**仅总控读写，绝不透传给执行 Worker 或公开仓库**）。
3. **`{{KNOWLEDGE_ROOT}}/03-projects/<project>/`**：单项目 5 文件档案（按任务合同按需读取，不跨项目乱读）。
4. **各 Agent 专属目录**：`SOUL.md`、`MEMORY.md`（薄卡）、`memory/active-state.md`（滚动便签）；**禁止跨 Bot 修改他方记忆**。
5. **外部代码工作区（`{{WORKSPACES_ROOT}}/`）**：真实代码与实验目录，与知识库分离。

# DeepSeek 政委：在 Orca 里直接审查

> 适用：用 Orca 当宿主、想让 DeepSeek 担任政委（L2 红队审查）的 Windows 用户。
> 效果：不用再单独打开 DeepSeek 客户端。政委可以是 Orca 里的一个常驻 Bot（总控发邮件派审，推荐），也可以每次在政委工作区新开一个一次性会话；两种都跑在 DeepSeek 上，政委写完 `裁决.md` 总控直接读。

## 原理（一句话）

Orca 启动 Claude 智能体时，会读取所在文件夹里的 `.claude\settings.json`；Bot 的对话则运行在 Bot 自己的家目录（`~/.orca/bots/<文件夹>`）里。我们只在**政委的家目录**或**政委工作区**（例如 `D:\Workbench\reviews\`）里放一份配置，让那里的 Claude Code 把请求发到 DeepSeek 的 Anthropic 兼容接口。所以：

- 只有政委走 DeepSeek，总控、实干手和其他工作区照旧；
- 政委说明以政委工作区里的 `AGENTS.md` 为准：Bot 的 SOUL 规定开审先读它，一次性会话经 `CLAUDE.md`（一行 `@AGENTS.md`）读取它。

## 需要准备

- Orca 桌面端，以及 Claude Code（命令行能运行 `claude --version`）；
- DeepSeek API Key：在 DeepSeek 开放平台的 API Keys 页面创建；
- 政委工作区文件夹，里面已有政委说明 `AGENTS.md`（可由 `templates/bots/reviewer-SOUL.template.md` 改写）。

## 一次性配置（主人亲自运行，因为要输入 Key）

在 PowerShell 里运行（路径按自己的改）：

```powershell
powershell -ExecutionPolicy Bypass -File .\ops\deepseek-reviewer\Setup-DeepSeekReviewer.ps1 `
  -ReviewsDir D:\Workbench\reviews `
  -ProtectedPaths D:\Workbench\knowledge\02-personal `
  -ReadablePaths D:\Workbench\knowledge\01-shared,D:\Workbench\knowledge\03-projects `
  -RegisterInOrca -Verify
```

脚本会提示粘贴 Key（输入不显示），最后真实调用一次 DeepSeek，看到「验证通过」就配好了。

| 参数 | 作用 |
| :--- | :--- |
| `-ReviewsDir` | 政委工作区 |
| `-ProtectedPaths` | 政委**绝对不能读写**的目录（写进 `permissions.deny`）。Bot 的家 `~/.orca/bots` 和 Key 目录会自动加入 |
| `-ReadablePaths` | 政委可以直接读、不用每次点「允许」的目录（只读）。其余工作区外的文件照常弹授权。多个目录用英文逗号隔开，**逗号后不要加空格** |
| `-Model` | `deepseek-flash`（默认，DeepSeek 官方给 Claude Code 的推荐）或 `deepseek-v4-pro` |
| `-Effort` | 推理强度，默认 `max` |
| `-RegisterInOrca` | 把工作区登记成 Orca 的文件夹工作区（已登记会跳过） |
| `-Verify` | 真实调用一次 DeepSeek（消耗极少 token） |
| `-SetKey` | 更换 Key |

### 脚本写了哪些文件

| 位置 | 内容 |
| :--- | :--- |
| `<ReviewsDir>\.claude\settings.json` | DeepSeek 地址、模型、推理强度、权限规则；清空继承来的 Anthropic 凭据，保证发往 DeepSeek 的只有 DeepSeek Key |
| `<ReviewsDir>\CLAUDE.md` | 一行 `@AGENTS.md`（已存在则不动） |
| `%USERPROFILE%\.deepseek\api-key.dpapi` | 加密保存的 Key（Windows DPAPI，只有你这个 Windows 账号能解开）。**不在工作区里，不会被 Git 提交** |
| `%USERPROFILE%\.deepseek\get-deepseek-key.ps1` | Claude Code 的 `apiKeyHelper`，用到时才解密 |

全局的 Claude 配置（`~/.claude/settings.json`）一个字都不改。

## 做成 Orca Bot（推荐）

1. 在 Orca 里新建一个 Bot，名字例如「政委」，**引擎选 Claude**。建好后先别跟它说话；它刚建好时自己跑的那一轮初始化还在用你的 Claude。
2. 用 `orca bot list` 确认它的家目录（`~/.orca/bots/` 下新出现的文件夹，例如 `bot-3`），然后运行：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\ops\deepseek-reviewer\Setup-DeepSeekReviewer.ps1 -ReviewsDir D:\Workbench\reviews -BotHome $HOME\.orca\bots\bot-3 -ProtectedPaths D:\Workbench\knowledge\02-personal -Verify
   ```

   `-BotHome` 模式会把配置写进 Bot 的家目录，把 `ReviewsDir` 加成它可以读写的附加目录，并挡住其他 Bot 的家（不挡它自己的）。
3. 把这个 Bot 的 `SOUL.md` 改成政委说明（可由 `templates/bots/reviewer-SOUL.template.md` 改写），写明「开审前先读 `D:\Workbench\reviews\AGENTS.md`，每次只依据本次材料包」。
4. 在这个 Bot 的工作区点标签栏上的 **「+」→「新的主聊天」**，丢掉配置前在 Claude 上跑的那段初始化对话（不丢 SOUL 和记忆）。不做这一步，旧对话换到 DeepSeek 后会一直报 422（见下文「已知情况」）。
5. 总控派审：

   ```powershell
   orca orchestration send --to bot:政委 --type question --subject "L2 审查 <日期-主题>" --body "请按 D:\Workbench\reviews\AGENTS.md 审查 D:\Workbench\reviews\<日期-主题>\材料.md，裁决写进同一文件夹的 裁决.md，写完回我一句。"
   ```

   政委写完 `裁决.md` 后会用邮件回信。Windows 上发信、回信要用 `orca` 或 `orca.exe`，不要用 `orca.cmd`；而且要在 Orca 的终端或智能体会话里执行，普通终端里会因为找不到发件人被拒绝。

Bot 的对话会一直累积。需要完全干净的独立会话时（例如复审），改用下面的一次性会话。

## 一次性会话（不建 Bot 时，或复审要干净会话时）

**总控在 Orca 里一条命令开审**（材料包已按模板写进 `<ReviewsDir>\<日期-主题>\材料.md`）：

```powershell
powershell -ExecutionPolicy Bypass -File .\ops\deepseek-reviewer\Start-DeepSeekReview.ps1 -ReviewsDir D:\Workbench\reviews -Folder 2026-11-30-主题 -Wait
```

- 会在 Orca 的 reviews 工作区新开一个政委会话，并把「审哪个文件夹、只能写 `裁决.md`」的指令发过去；
- `-Wait` 等 `裁决.md` 写出后打印裁决结论；
- 已有 `裁决.md` 时默认拒绝（复审请新建文件夹，或加 `-Force`，旧裁决自动备份）；
- `-Focus "想重点看的地方"` 给政委补一句重点，`-Show` 切到新开的政委标签页。

**主人也可以手动**：在 Orca 左侧点 reviews 工作区 → 新建 Claude 会话 → 说「审 2026-11-30-主题」。

## 看清政委实际用的是哪个模型

**Orca 聊天框上的模型标签会一直显示 Claude 的名字（例如「Opus 5.5」）**。这个标签取自 Orca 全局的模型目录，只列 Orca 探测到的 Claude 模型，从政委的配置这一侧改不了。实际请求已经由 `modelOverrides` 改写成 DeepSeek 模型。

配置脚本做了两件事来补足：

1. **模型选择器里的名字**：设置 `ANTHROPIC_DEFAULT_*_MODEL_NAME` / `_DESCRIPTION`，在 Claude Code 的 `/model` 和终端界面里显示「DeepSeek V4.1 Flash」；
2. **每次回复附运行模型**：`ops/deepseek-reviewer/Get-ReviewerRuntime.ps1` 输出一行英文，检查两件互相独立的事：进程里实际生效的接口地址和模型；本会话记录里最近一条回复的来源（Anthropic 的回复 ID 以 `msg_` 开头，DeepSeek 的是 36 位 UUID）。两项都指向 DeepSeek 才输出 `OK`，否则输出 `WARN`。

在政委的 SOUL（或政委工作区的 `AGENTS.md`）里加上：

```text
每次回复和每份 裁决.md 末尾附一行运行模型。先运行：
powershell -NoProfile -ExecutionPolicy Bypass -File <路径>\Get-ReviewerRuntime.ps1
- 输出以 OK 开头：写「运行模型：<label>（<model> · <host>；本轮回复来自 <last_reply_provider>）」
- 输出以 WARN 开头或命令失败：写「⚠ 运行模型异常：<原样输出>」，并提醒主人检查 DeepSeek 配置
这一行只认命令输出，不凭记忆填写。
```

效果示例：`运行模型：DeepSeek V4.1 Flash（deepseek-flash · api.deepseek.com；本轮回复来自 DeepSeek）`。配置没生效时，这一行会变成「⚠ 运行模型异常」，不会照常显示 DeepSeek。

## 权限边界（说清楚能挡住什么）

- `permissions.deny` 能从技术上挡住政委用读写工具碰 `02-personal`、Bot 的家、Key 目录和 `.env` 等文件，比单纯写在说明里更硬；
- 但它**不是沙箱**：政委通过命令行起的子进程（比如 Python 脚本）不受这些规则约束。所以 `02-personal` 里照旧不放高敏感资料；
- 默认 `acceptEdits`：政委写本工作区里的文件（`裁决.md`）不用逐次确认；写工作区外的文件、跑有风险的命令，仍会在 Orca 里弹授权。

## 已知情况

- **只在 Orca 里有效**：Claude 桌面端启动的会话会忽略工作区配置里的这些环境变量，在那里打开 reviews 文件夹会照常走 Claude，不是 DeepSeek；
- **Orca 会显式指定 Claude 模型名**：Bot 对话和一部分附带请求会带上 `--model claude-opus-5-5` 之类的名字，覆盖 `ANTHROPIC_MODEL`。配置里的 `modelOverrides` 会把 Orca 用到的 Claude 模型名全部改写成选定的 DeepSeek 模型；映射表之外的新名字，DeepSeek 会自己映射（`claude-opus*` 映射到 `deepseek-v4-pro`，其余映射到 `deepseek-flash`），仍然走 DeepSeek，只是可能按 Pro 计费。Orca 增加新的 Claude 模型后，重跑一次配置脚本、并更新脚本里的映射表；
- **关掉了 inline tools**（`CLAUDE_CODE_INLINE_TOOLS=0`）：对话中途工具变化时，Claude Code 会把工具定义（`tool_definition`）写进消息，DeepSeek 不认识，会报 `422 … unknown variant tool_definition`。在 Claude 上跑过的对话，历史里可能已经存了这种内容，换到 DeepSeek 后会一直报错，开新对话即可；
- **怎么确认是 DeepSeek 在答**：Claude Code 会话记录（`~/.claude/projects/<文件夹>/*.jsonl`）里，Anthropic 的回复 ID 以 `msg_` 开头，DeepSeek 的是 36 位 UUID；
- `deepseek-v4-pro` 不支持图片；需要政委看截图时用默认的 `deepseek-flash`。

## 换 Key、换模型、撤销

- 换 Key：加 `-SetKey` 重新运行配置脚本；
- 换模型：加 `-Model deepseek-v4-pro` 重新运行（原 `settings.json` 自动备份）；
- 撤销：删掉 `<ReviewsDir>\.claude\settings.json` 和 `<ReviewsDir>\CLAUDE.md`（Bot 模式还要删 `<BotHome>\.claude\settings.json`），再删 `%USERPROFILE%\.deepseek\`。这些地方就恢复成普通的 Claude。

## 排错

| 现象 | 处理 |
| :--- | :--- |
| `apiKeyHelper` 报错 / 提示没找到 Key | 重新运行配置脚本输入 Key |
| `401` | Key 不对或已删除，用 `-SetKey` 换 |
| `402` / 余额不足 | 去 DeepSeek 开放平台充值 |
| `422 … unknown variant tool_definition` | 这段对话的历史里有 DeepSeek 不认识的内容：Bot 点「+」→「新的主聊天」，一次性会话直接新开一个 |
| 政委会话一直不动 | 多半在等你批准读取某个文件，去 Orca 的 reviews 工作区点一下 |
| 怀疑没走 DeepSeek | 运行配置脚本加 `-Verify`；或到 DeepSeek 开放平台的用量页看有没有新调用 |

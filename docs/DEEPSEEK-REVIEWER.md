# DeepSeek 政委：在 Orca 里直接审查

> 适用：用 Orca 当宿主、想让 DeepSeek 担任政委（L2 红队审查）的 Windows 用户。
> 效果：不用再单独打开 DeepSeek 客户端，总控一条命令就能在 Orca 里新开一个 DeepSeek 政委会话，政委写完 `裁决.md` 总控直接读。

## 原理（一句话）

Orca 启动 Claude 智能体时，会读取所在工作区里的 `.claude\settings.json`。我们只在**政委工作区**（例如 `D:\Workbench\reviews\`）里放一份配置，让这里的 Claude Code 把请求发到 DeepSeek 的 Anthropic 兼容接口。所以：

- 只有在这个工作区里开的会话走 DeepSeek，总控、实干手和其他工作区照旧；
- 每次审查都是**全新会话**，不建常驻 Bot，保持政委的独立性；
- 政委说明仍以工作区里的 `AGENTS.md` 为准（`CLAUDE.md` 只有一行 `@AGENTS.md`）。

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

## 日常使用

**总控在 Orca 里一条命令开审**（材料包已按模板写进 `<ReviewsDir>\<日期-主题>\材料.md`）：

```powershell
powershell -ExecutionPolicy Bypass -File .\ops\deepseek-reviewer\Start-DeepSeekReview.ps1 -ReviewsDir D:\Workbench\reviews -Folder 2026-11-30-主题 -Wait
```

- 会在 Orca 的 reviews 工作区新开一个政委会话，并把「审哪个文件夹、只能写 `裁决.md`」的指令发过去；
- `-Wait` 等 `裁决.md` 写出后打印裁决结论；
- 已有 `裁决.md` 时默认拒绝（复审请新建文件夹，或加 `-Force`，旧裁决自动备份）；
- `-Focus "想重点看的地方"` 给政委补一句重点，`-Show` 切到新开的政委标签页。

**主人也可以手动**：在 Orca 左侧点 reviews 工作区 → 新建 Claude 会话 → 说「审 2026-11-30-主题」。

## 权限边界（说清楚能挡住什么）

- `permissions.deny` 能从技术上挡住政委用读写工具碰 `02-personal`、Bot 的家、Key 目录和 `.env` 等文件，比单纯写在说明里更硬；
- 但它**不是沙箱**：政委通过命令行起的子进程（比如 Python 脚本）不受这些规则约束。所以 `02-personal` 里照旧不放高敏感资料；
- 默认 `acceptEdits`：政委写本工作区里的文件（`裁决.md`）不用逐次确认；写工作区外的文件、跑有风险的命令，仍会在 Orca 里弹授权。

## 已知情况

- **只在 Orca 里有效**：Claude 桌面端启动的会话会忽略工作区配置里的这些环境变量，在那里打开 reviews 文件夹会照常走 Claude，不是 DeepSeek；
- Orca 和 Claude Code 偶尔会发附带小请求（比如生成会话标题），模型名写死为 `claude-opus-*`。这类请求同样发往 DeepSeek，DeepSeek 按规则映射到 `deepseek-v4-pro` 计费，量很小；
- `deepseek-v4-pro` 不支持图片；需要政委看截图时用默认的 `deepseek-flash`。

## 换 Key、换模型、撤销

- 换 Key：加 `-SetKey` 重新运行配置脚本；
- 换模型：加 `-Model deepseek-v4-pro` 重新运行（原 `settings.json` 自动备份）；
- 撤销：删掉 `<ReviewsDir>\.claude\settings.json` 和 `<ReviewsDir>\CLAUDE.md`，再删 `%USERPROFILE%\.deepseek\`。这个工作区就恢复成普通的 Claude。

## 排错

| 现象 | 处理 |
| :--- | :--- |
| `apiKeyHelper` 报错 / 提示没找到 Key | 重新运行配置脚本输入 Key |
| `401` | Key 不对或已删除，用 `-SetKey` 换 |
| `402` / 余额不足 | 去 DeepSeek 开放平台充值 |
| 政委会话一直不动 | 多半在等你批准读取某个文件，去 Orca 的 reviews 工作区点一下 |
| 怀疑没走 DeepSeek | 运行配置脚本加 `-Verify`；或到 DeepSeek 开放平台的用量页看有没有新调用 |

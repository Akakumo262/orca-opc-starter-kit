<#
.SYNOPSIS
  在 Orca 里为一个审查文件夹新开一个「DeepSeek 政委」会话（每次都是全新会话）。

.DESCRIPTION
  前提：已对 ReviewsDir 运行过 Setup-DeepSeekReviewer.ps1 -RegisterInOrca。
  做的事：
    1. 检查 <ReviewsDir>\<Folder>\材料.md 存在、裁决.md 还不存在；
    2. 用 `orca agent launch --agent claude --worktree path:<ReviewsDir>` 新开会话，
       该工作区的 .claude\settings.json 会让这个 Claude Code 实际调用 DeepSeek；
    3. 可选 -Wait：等 裁决.md 出现后打印裁决行。

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Start-DeepSeekReview.ps1 -ReviewsDir D:\Workbench\reviews -Folder 2026-11-30-c-drive-batch-01 -Wait
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ReviewsDir,

    # 审查文件夹名（如 2026-11-30-主题），必须在 ReviewsDir 下
    [Parameter(Mandatory = $true)]
    [string]$Folder,

    # 补充给政委的一句话重点（可选，不要带引号）
    [string]$Focus = '',

    # 已有 裁决.md 时仍然重新审（旧裁决会被备份）
    [switch]$Force,

    # 切到新开的政委标签页
    [switch]$Show,

    # chat 或 terminal；不填则跟随 Orca 里 Claude 的 Chat | CLI 设置
    [ValidateSet('', 'chat', 'terminal')]
    [string]$Surface = '',

    # 等待 裁决.md 写出
    [switch]$Wait,
    [int]$TimeoutMinutes = 30
)

$ErrorActionPreference = 'Stop'
$materialName = '材料.md'
$verdictName = '裁决.md'

function Write-Step([string]$msg) { Write-Host "[政委] $msg" }

# ---------- 1. 检查工作区与材料 ----------
$ReviewsDir = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $ReviewsDir).Path).TrimEnd('\')
$settingsFile = Join-Path $ReviewsDir '.claude\settings.json'
if (-not (Test-Path -LiteralPath $settingsFile)) {
    throw "政委工作区还没配置 DeepSeek：缺少 $settingsFile。先运行 Setup-DeepSeekReviewer.ps1。"
}
$settings = Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $settings.env -or "$($settings.env.ANTHROPIC_BASE_URL)" -notmatch 'deepseek') {
    Write-Warning "settings.json 里的 ANTHROPIC_BASE_URL 不是 DeepSeek（$($settings.env.ANTHROPIC_BASE_URL)），请确认。"
}

if ([System.IO.Path]::IsPathRooted($Folder)) { $target = $Folder } else { $target = Join-Path $ReviewsDir $Folder }
$target = [System.IO.Path]::GetFullPath($target).TrimEnd('\')
if (-not $target.StartsWith($ReviewsDir + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "审查文件夹必须在 $ReviewsDir 里面：$target"
}
$folderName = $target.Substring($ReviewsDir.Length + 1)
$material = Join-Path $target $materialName
$verdict = Join-Path $target $verdictName
if (-not (Test-Path -LiteralPath $material)) { throw "找不到材料包：$material" }
if (Test-Path -LiteralPath $verdict) {
    if (-not $Force) { throw "$verdict 已存在。复审请新建文件夹，或加 -Force（旧裁决会被备份）。" }
    $bak = Join-Path $target ('裁决.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.md')
    Move-Item -LiteralPath $verdict -Destination $bak
    Write-Step "旧裁决已备份为 $(Split-Path -Leaf $bak)"
}

# ---------- 2. 在 Orca 里新开政委会话 ----------
$prompt = "你是政委。请严格按本工作区 AGENTS.md 的规则，审查文件夹 $folderName 里的 $materialName（L2 材料包）。" +
          "只读材料包以及其中「允许读取的路径」列出的文件；唯一可写的文件是 $folderName\$verdictName，按 AGENTS.md 的格式写出裁决。" +
          "写完后用一句话回复：裁决结论（PASS / PASS_WITH_CHANGES / BLOCKED）和阻断项数量。"
if ($Focus) { $prompt += " 总控希望重点看：$Focus" }
$prompt = $prompt -replace '"', '「'   # Windows PowerShell 5.1 传参不能带英文双引号

$orca = if ($env:ORCA_CLI_COMMAND) { $env:ORCA_CLI_COMMAND } else { (Get-Command orca.exe -ErrorAction SilentlyContinue).Source }
if (-not $orca) { throw '没找到 orca.exe。' }

$launchArgs = @('agent', 'launch', '--agent', 'claude', '--worktree', "path:$ReviewsDir", '--prompt', $prompt, '--json')
if ($Show) { $launchArgs += '--focus' }
if ($Surface) { $launchArgs += @('--surface', $Surface) }

$raw = & $orca @launchArgs | Out-String
$res = $null
try { $res = $raw | ConvertFrom-Json } catch { }
if (-not $res -or -not $res.ok) { throw "Orca 启动政委失败：$($raw.Trim())" }

# agent launch 的结果在 result 下；worktree create 的在 result.launch 下，两种都兼容
$launch = if ($res.result.PSObject.Properties['launch']) { $res.result.launch } else { $res.result }
$kind = $launch.outcome.kind
$handle = $launch.outcome.handle
$sessionId = $launch.outcome.sessionId
Write-Step "已在 Orca 的 reviews 工作区新开政委会话（$kind，$handle）。"
if ($sessionId) { Write-Step "查看政委回复：orca agent read $sessionId --json" }
if ($launch.prompt -and $launch.prompt.outcome) { Write-Step "审查指令送达状态：$($launch.prompt.outcome)" }

# ---------- 3. 等待裁决（可选）----------
if ($Wait) {
    Write-Step "等待 $verdictName（最多 $TimeoutMinutes 分钟）..."
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $lastLen = -1; $stableSince = $null
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 10
        if (-not (Test-Path -LiteralPath $verdict)) { continue }
        $len = (Get-Item -LiteralPath $verdict).Length
        if ($len -ne $lastLen) { $lastLen = $len; $stableSince = Get-Date; continue }
        if (((Get-Date) - $stableSince).TotalSeconds -ge 20) {
            $line = Select-String -LiteralPath $verdict -Pattern '裁决[:：]\s*(PASS_WITH_CHANGES|PASS|BLOCKED)' -Encoding UTF8 | Select-Object -First 1
            if ($line) { Write-Step "裁决已写出：$($line.Matches[0].Groups[1].Value)  ->  $verdict" }
            else { Write-Step "裁决文件已写出，但没找到「裁决：」行，请直接打开：$verdict" }
            exit 0
        }
    }
    Write-Warning "等待超时，政委会话可能还在审或在等你批准权限。去 Orca 的 reviews 工作区看一眼。"
    exit 3
}

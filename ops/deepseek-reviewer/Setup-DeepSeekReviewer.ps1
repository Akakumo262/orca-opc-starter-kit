<#
.SYNOPSIS
  把一个文件夹配置成「DeepSeek 政委」工作区：在 Orca 里用 Claude Code 外壳启动，实际调用 DeepSeek 模型。

.DESCRIPTION
  只改动以下位置，不碰全局 Claude 配置，也不影响其他 Bot / 工作区：
    1. <KeyDir>\api-key.dpapi          DeepSeek API Key（DPAPI 加密，仅当前 Windows 用户可解密）
    2. <KeyDir>\get-deepseek-key.ps1   Claude Code 的 apiKeyHelper，按需解密后输出 Key
    3. <ReviewsDir>\.claude\settings.json   把该文件夹里启动的 Claude Code 指向 DeepSeek
    4. <ReviewsDir>\CLAUDE.md          内容为 @AGENTS.md，让 Claude Code 读取现有政委说明（已存在则不动）
  可选：-RegisterInOrca 把文件夹登记为 Orca 文件夹工作区；-Verify 真实调用一次 DeepSeek 验证。

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Setup-DeepSeekReviewer.ps1 -ReviewsDir D:\Workbench\reviews -ProtectedPaths D:\Workbench\knowledge\02-personal -RegisterInOrca -Verify
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ReviewsDir,

    # deepseek-flash（DeepSeek 官方给 Claude Code 的推荐）或 deepseek-v4-pro
    [ValidateSet('deepseek-flash', 'deepseek-v4-pro')]
    [string]$Model = 'deepseek-flash',

    [ValidateSet('low', 'medium', 'high', 'xhigh', 'max')]
    [string]$Effort = 'max',

    [string]$KeyDir = (Join-Path $HOME '.deepseek'),

    # 政委绝对不能读写的目录（会写进 permissions.deny）。Bot 的家和 Key 目录总是自动加入。
    [string[]]$ProtectedPaths = @(),

    # 政委可以直接读、不用每次点允许的目录（写进 permissions.allow，只读）。其余工作区外的文件照常弹授权。
    [string[]]$ReadablePaths = @(),

    # 重新输入 / 更换 API Key
    [switch]$SetKey,

    # 本次不处理 Key（只写配置）；之后再运行一次本脚本输入 Key
    [switch]$NoKeyPrompt,

    # 把 ReviewsDir 登记为 Orca 文件夹工作区（已登记则跳过）
    [switch]$RegisterInOrca,

    # 配置完成后真实调用一次 DeepSeek（消耗极少量 token）
    [switch]$Verify,

    # 仅用于自测：替换 DeepSeek 地址
    [string]$BaseUrl = 'https://api.deepseek.com/anthropic'
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Write-Step([string]$msg) { Write-Host "[政委配置] $msg" }

function ConvertTo-RulePath([string]$path) {
    # Claude Code 权限规则在 Windows 上使用 POSIX 形式：D:\Workbench\x -> //d/Workbench/x
    $full = [System.IO.Path]::GetFullPath($path).TrimEnd('\')
    # 用户目录下的路径写成 ~/...，配置文件里不出现本机用户名
    $homeFull = [System.IO.Path]::GetFullPath($HOME).TrimEnd('\')
    if ($full.StartsWith($homeFull + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        return '~/' + ($full.Substring($homeFull.Length + 1) -replace '\\', '/')
    }
    if ($full -match '^([A-Za-z]):\\?(.*)$') {
        $rest = $Matches[2] -replace '\\', '/'
        if ($rest) { return '//' + $Matches[1].ToLower() + '/' + $rest }
        return '//' + $Matches[1].ToLower()
    }
    return ($full -replace '\\', '/')
}

function Save-ApiKey([string]$keyFile, [string]$plain) {
    $plain = $plain.Trim()
    if (-not $plain) { throw 'API Key 为空，未保存。' }
    $secure = ConvertTo-SecureString -String $plain -AsPlainText -Force
    $enc = ConvertFrom-SecureString -SecureString $secure   # 不带 -Key => DPAPI（当前用户）
    [System.IO.File]::WriteAllText($keyFile, $enc, $utf8NoBom)
}

# powershell -File 不支持数组语法：允许用逗号或分号写在一个参数里
$ProtectedPaths = @($ProtectedPaths | ForEach-Object { $_ -split '[,;]' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$ReadablePaths = @($ReadablePaths | ForEach-Object { $_ -split '[,;]' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

# ---------- 0. 检查前提 ----------
if (-not (Test-Path -LiteralPath $ReviewsDir -PathType Container)) {
    throw "找不到政委工作区：$ReviewsDir"
}
$ReviewsDir = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $ReviewsDir).Path).TrimEnd('\')
$claudeCmd = Get-Command claude -ErrorAction SilentlyContinue
if (-not $claudeCmd) { throw '没找到 claude 命令（Claude Code）。Orca 的政委要靠它启动。' }

# ---------- 1. API Key（加密保存）----------
if (-not (Test-Path -LiteralPath $KeyDir)) { New-Item -ItemType Directory -Path $KeyDir | Out-Null }
$KeyDir = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $KeyDir).Path).TrimEnd('\')
$keyFile = Join-Path $KeyDir 'api-key.dpapi'
$helper = Join-Path $KeyDir 'get-deepseek-key.ps1'

Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'get-deepseek-key.ps1') -Destination $helper -Force
Write-Step "已放置 Key 读取脚本：$helper"

if ($NoKeyPrompt -and -not (Test-Path -LiteralPath $keyFile)) {
    Write-Warning "还没有保存 DeepSeek Key（$keyFile）。政委会话会因缺 Key 无法启动，之后去掉 -NoKeyPrompt 再运行一次即可。"
}
elseif ($SetKey -or -not (Test-Path -LiteralPath $keyFile)) {
    if ($env:DEEPSEEK_API_KEY -and -not $SetKey) {
        Save-ApiKey $keyFile $env:DEEPSEEK_API_KEY
        Write-Step '已从环境变量 DEEPSEEK_API_KEY 读取并加密保存 Key。'
    }
    else {
        Write-Host ''
        Write-Host '请粘贴你的 DeepSeek API Key（在 platform.deepseek.com 的 API Keys 页面创建）。'
        Write-Host '输入内容不会显示，回车确认：'
        $sec = Read-Host -AsSecureString
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try { $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
        Save-ApiKey $keyFile $plain
        $plain = $null
        Write-Step "Key 已加密保存：$keyFile"
    }
}
else {
    Write-Step "沿用已保存的 Key：$keyFile（要更换请加 -SetKey）"
}

# ---------- 2. 工作区 .claude\settings.json ----------
$claudeDir = Join-Path $ReviewsDir '.claude'
if (-not (Test-Path -LiteralPath $claudeDir)) { New-Item -ItemType Directory -Path $claudeDir | Out-Null }
$settingsFile = Join-Path $claudeDir 'settings.json'

$mainModel = "$Model[1m]"
$fastModel = 'deepseek-flash'
# apiKeyHelper 在 Windows 上由 cmd 执行，%USERPROFILE% 会被展开；这样配置里不出现本机用户名
$homeFull = [System.IO.Path]::GetFullPath($HOME).TrimEnd('\')
$helperPath = $helper
if ($helper.StartsWith($homeFull + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    $helperPath = '%USERPROFILE%\' + $helper.Substring($homeFull.Length + 1)
}
$helperCmd = 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $helperPath + '"'

$ourEnv = [ordered]@{
    ANTHROPIC_BASE_URL              = $BaseUrl
    ANTHROPIC_MODEL                 = $mainModel
    ANTHROPIC_DEFAULT_OPUS_MODEL    = $mainModel
    ANTHROPIC_DEFAULT_SONNET_MODEL  = $mainModel
    ANTHROPIC_DEFAULT_HAIKU_MODEL   = $fastModel
    CLAUDE_CODE_SUBAGENT_MODEL      = $fastModel
    CLAUDE_CODE_EFFORT_LEVEL        = $Effort
    CLAUDE_CODE_AUTO_COMPACT_WINDOW = '786432'
    # 清空可能从父进程继承的 Anthropic 凭据，保证发往 DeepSeek 的只有 DeepSeek Key
    ANTHROPIC_API_KEY               = ''
    ANTHROPIC_AUTH_TOKEN            = ''
}

$denyDirs = @($ProtectedPaths) + @((Join-Path $HOME '.orca\bots'), $KeyDir)
$ourDeny = New-Object System.Collections.Generic.List[string]
foreach ($d in $denyDirs) {
    if (-not $d) { continue }
    $rp = ConvertTo-RulePath $d
    foreach ($tool in 'Read', 'Edit') { $ourDeny.Add("$tool($rp/**)") }
}
foreach ($r in 'Read(**/.env)', 'Read(**/.env.*)', 'Read(**/*.pem)', 'Read(**/*.key)') { $ourDeny.Add($r) }

if (Test-Path -LiteralPath $settingsFile) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    Copy-Item -LiteralPath $settingsFile -Destination "$settingsFile.bak-$stamp"
    Write-Step "已备份原 settings.json -> settings.json.bak-$stamp"
    $settings = Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
}
else {
    $settings = New-Object PSObject
}

# env：保留原有的其他变量，覆盖我们负责的这些
$envObj = [ordered]@{}
if ($settings.PSObject.Properties['env']) {
    foreach ($p in $settings.env.PSObject.Properties) { $envObj[$p.Name] = $p.Value }
}
foreach ($k in $ourEnv.Keys) { $envObj[$k] = $ourEnv[$k] }
$settings | Add-Member -NotePropertyName env -NotePropertyValue ([pscustomobject]$envObj) -Force
$settings | Add-Member -NotePropertyName apiKeyHelper -NotePropertyValue $helperCmd -Force

# permissions：合并 deny；默认 acceptEdits 让政委能直接写 裁决.md（只限本工作区）
$perm = [ordered]@{}
if ($settings.PSObject.Properties['permissions']) {
    foreach ($p in $settings.permissions.PSObject.Properties) { $perm[$p.Name] = $p.Value }
}
$deny = New-Object System.Collections.Generic.List[string]
if ($perm.Contains('deny')) { foreach ($r in @($perm['deny'])) { if (-not $deny.Contains($r)) { $deny.Add($r) } } }
foreach ($r in $ourDeny) { if (-not $deny.Contains($r)) { $deny.Add($r) } }
$perm['deny'] = $deny.ToArray()
$allow = New-Object System.Collections.Generic.List[string]
if ($perm.Contains('allow')) { foreach ($r in @($perm['allow'])) { if (-not $allow.Contains($r)) { $allow.Add($r) } } }
foreach ($d in $ReadablePaths) {
    if (-not $d) { continue }
    $r = 'Read(' + (ConvertTo-RulePath $d) + '/**)'
    if (-not $allow.Contains($r)) { $allow.Add($r) }
}
if ($allow.Count -gt 0) { $perm['allow'] = $allow.ToArray() }
if (-not $perm.Contains('defaultMode')) { $perm['defaultMode'] = 'acceptEdits' }
$settings | Add-Member -NotePropertyName permissions -NotePropertyValue ([pscustomobject]$perm) -Force

$json = $settings | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($settingsFile, $json, $utf8NoBom)
Write-Step "已写入 $settingsFile（模型 $mainModel，推理强度 $Effort）"

# ---------- 3. CLAUDE.md -> AGENTS.md ----------
$agentsMd = Join-Path $ReviewsDir 'AGENTS.md'
$claudeMd = Join-Path $ReviewsDir 'CLAUDE.md'
if (Test-Path -LiteralPath $claudeMd) {
    $cur = Get-Content -LiteralPath $claudeMd -Raw -Encoding UTF8
    if ($cur -notmatch '@AGENTS\.md') {
        Write-Warning "CLAUDE.md 已存在且没有引用 AGENTS.md，未改动。请手动在其中加一行 @AGENTS.md。"
    }
    else { Write-Step 'CLAUDE.md 已引用 AGENTS.md，保持不动。' }
}
elseif (Test-Path -LiteralPath $agentsMd) {
    [System.IO.File]::WriteAllText($claudeMd, "@AGENTS.md`n", $utf8NoBom)
    Write-Step '已创建 CLAUDE.md（@AGENTS.md），政委说明仍以 AGENTS.md 为唯一来源。'
}
else {
    Write-Warning '工作区里没有 AGENTS.md（政委说明）。请先放一份，再创建 CLAUDE.md 引用它。'
}

# ---------- 4. 登记为 Orca 工作区（可选）----------
if ($RegisterInOrca) {
    $orca = if ($env:ORCA_CLI_COMMAND) { $env:ORCA_CLI_COMMAND } else { (Get-Command orca.exe -ErrorAction SilentlyContinue).Source }
    if (-not $orca) { throw '没找到 orca.exe，无法登记 Orca 工作区。' }
    $list = & $orca repo list --json | Out-String | ConvertFrom-Json
    $already = @($list.result.repos | Where-Object { $_.path -and ([System.IO.Path]::GetFullPath($_.path).TrimEnd('\') -ieq $ReviewsDir.TrimEnd('\')) })
    if ($already.Count -gt 0) {
        Write-Step "Orca 里已有这个工作区（$($already[0].displayName)），跳过登记。"
    }
    else {
        $added = & $orca repo add --path $ReviewsDir --kind folder --json | Out-String | ConvertFrom-Json
        if (-not $added.ok) { throw "Orca 登记失败：$($added | ConvertTo-Json -Depth 5 -Compress)" }
        Write-Step '已在 Orca 里登记为文件夹工作区。'
    }
}

# ---------- 5. 真实调用验证（可选）----------
if ($Verify) {
    Write-Step '正在调用 DeepSeek 验证（只问一句话）...'
    $savedClaudeCode = $env:CLAUDECODE
    Remove-Item Env:CLAUDECODE -ErrorAction SilentlyContinue   # 允许在 Claude 会话里运行本脚本
    $savedEap = $ErrorActionPreference
    $savedOutEnc = [Console]::OutputEncoding
    Push-Location -LiteralPath $ReviewsDir
    try {
        # Windows PowerShell 5.1 会把原生命令的 stderr 当成错误；这里只要 stdout 的 JSON
        $ErrorActionPreference = 'Continue'
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        $raw = & $claudeCmd.Source -p 'Reply with exactly: DEEPSEEK_REVIEWER_OK' --output-format json --max-turns 1 2>$null | Out-String
    }
    finally {
        Pop-Location
        [Console]::OutputEncoding = $savedOutEnc
        $ErrorActionPreference = $savedEap
        if ($null -ne $savedClaudeCode) { $env:CLAUDECODE = $savedClaudeCode }
    }
    $res = $null
    try { $res = $raw | ConvertFrom-Json } catch { }
    if ($res -and -not $res.is_error -and "$($res.result)" -match 'DEEPSEEK_REVIEWER_OK') {
        $models = if ($res.PSObject.Properties['modelUsage']) { ($res.modelUsage.PSObject.Properties.Name -join ', ') } else { '?' }
        Write-Step "验证通过：DeepSeek 已应答（模型：$models）。"
    }
    else {
        $msg = if ($res) { "$($res.result)" } else { $raw.Trim() }
        Write-Warning "验证失败：$msg"
        exit 2
    }
}

Write-Step '完成。总控可用 Start-DeepSeekReview.ps1 在 Orca 里新开政委会话。'

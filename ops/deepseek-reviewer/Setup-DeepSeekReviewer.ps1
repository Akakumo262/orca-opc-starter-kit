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
  -BotHome <Bot 的家目录>：改为配置一个引擎为 Claude 的 Orca Bot（第 3 项写到 Bot 的家目录里，
  ReviewsDir 作为它的附加目录，第 4 项跳过）。配置完在 Orca 里给这个 Bot 开「新的主聊天」。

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

    # 把配置写进一个 Orca Bot 的家目录（例如 $HOME\.orca\bots\bot-3），让这个 Bot 走 DeepSeek。
    # 此时 ReviewsDir 作为这个 Bot 可读写的附加目录（读材料包、写 裁决.md）。
    [string]$BotHome = '',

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

# 配置写到哪里：默认是政委工作区；-BotHome 时写到 Bot 的家目录
$targetDir = $ReviewsDir
$botName = $null
if ($BotHome) {
    if (-not (Test-Path -LiteralPath $BotHome -PathType Container)) { throw "找不到 Bot 的家目录：$BotHome" }
    $BotHome = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $BotHome).Path).TrimEnd('\')
    $botJson = Join-Path $BotHome 'bot.json'
    if (-not (Test-Path -LiteralPath $botJson)) { throw "$BotHome 不是 Orca Bot 的家目录（缺 bot.json）。" }
    $botInfo = Get-Content -LiteralPath $botJson -Raw -Encoding UTF8 | ConvertFrom-Json
    if ("$($botInfo.agent)" -ne 'claude') {
        throw "Bot「$($botInfo.name)」的引擎是 $($botInfo.agent)。只有引擎为 Claude 的 Bot 才能改走 DeepSeek，请在 Orca 里新建一个 Claude 引擎的 Bot。"
    }
    $botName = "$($botInfo.name)"
    $targetDir = $BotHome
    Write-Step "目标是 Orca Bot「$botName」：$BotHome"
}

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
$claudeDir = Join-Path $targetDir '.claude'
if (-not (Test-Path -LiteralPath $claudeDir)) { New-Item -ItemType Directory -Path $claudeDir | Out-Null }
$settingsFile = Join-Path $claudeDir 'settings.json'

$mainModel = "$Model[1m]"
$fastModel = 'deepseek-flash'

# Orca 的模型选择器显示 Claude Code 报上来的名字；不设的话会一直显示 “Opus 5.5”
function Get-ModelLabel([string]$id) {
    switch ($id) {
        'deepseek-flash' { return 'DeepSeek V4.1 Flash' }
        'deepseek-v4-pro' { return 'DeepSeek V4 Pro' }
        default { return $id }
    }
}
$mainLabel = Get-ModelLabel $Model
$fastLabel = Get-ModelLabel $fastModel
$mainDesc = "$Model · DeepSeek 官方 API · 推理强度 $Effort"
$fastDesc = "$fastModel · DeepSeek 官方 API · 推理强度 $Effort"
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
    ANTHROPIC_DEFAULT_FABLE_MODEL   = $mainModel
    ANTHROPIC_DEFAULT_HAIKU_MODEL   = $fastModel
    CLAUDE_CODE_SUBAGENT_MODEL      = $fastModel
    # 模型选择器里显示的名字和说明（Orca 界面上看到的就是这些）
    ANTHROPIC_DEFAULT_OPUS_MODEL_NAME          = $mainLabel
    ANTHROPIC_DEFAULT_OPUS_MODEL_DESCRIPTION   = $mainDesc
    ANTHROPIC_DEFAULT_SONNET_MODEL_NAME        = $mainLabel
    ANTHROPIC_DEFAULT_SONNET_MODEL_DESCRIPTION = $mainDesc
    ANTHROPIC_DEFAULT_FABLE_MODEL_NAME         = $mainLabel
    ANTHROPIC_DEFAULT_FABLE_MODEL_DESCRIPTION  = $mainDesc
    ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME         = $fastLabel
    ANTHROPIC_DEFAULT_HAIKU_MODEL_DESCRIPTION  = $fastDesc
    CLAUDE_CODE_EFFORT_LEVEL        = $Effort
    CLAUDE_CODE_AUTO_COMPACT_WINDOW = '786432'
    # 对话中途工具变化时，Claude Code 会把工具定义写进消息（tool_definition），DeepSeek 不认识会报 422
    CLAUDE_CODE_INLINE_TOOLS        = '0'
    # 清空可能从父进程继承的 Anthropic 凭据，保证发往 DeepSeek 的只有 DeepSeek Key
    ANTHROPIC_API_KEY               = ''
    ANTHROPIC_AUTH_TOKEN            = ''
}

$botsRoot = Join-Path $HOME '.orca\bots'
if ($BotHome) {
    # 挡住其他 Bot 的家，但不能挡住自己的家
    $siblings = @(Get-ChildItem -LiteralPath (Split-Path -Parent $BotHome) -Directory -ErrorAction SilentlyContinue |
        Where-Object { [System.IO.Path]::GetFullPath($_.FullName).TrimEnd('\') -ine $BotHome } |
        ForEach-Object { $_.FullName })
    $denyDirs = @($ProtectedPaths) + $siblings + @($KeyDir)
}
else {
    $denyDirs = @($ProtectedPaths) + @($botsRoot, $KeyDir)
}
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

# modelOverrides：Orca 会显式传 --model claude-opus-5-5 之类的 ID（Bot 对话、附带请求），
# 不改写的话 DeepSeek 会把 claude-opus* 映射到 deepseek-v4-pro。这里统一改写成选定的模型。
$ourOverrides = [ordered]@{
    'claude-opus-5-5'   = $Model
    'claude-sonnet-5-5' = $Model
    'claude-fable-5-2'  = $Model
    'claude-haiku-5-5'  = $fastModel
}
$ovr = [ordered]@{}
if ($settings.PSObject.Properties['modelOverrides']) {
    foreach ($p in $settings.modelOverrides.PSObject.Properties) { $ovr[$p.Name] = $p.Value }
}
foreach ($k in $ourOverrides.Keys) { $ovr[$k] = $ourOverrides[$k] }
$settings | Add-Member -NotePropertyName modelOverrides -NotePropertyValue ([pscustomobject]$ovr) -Force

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
if ($BotHome) {
    # Bot 在自己的家里运行；把政委工作区加为附加目录，acceptEdits 才能直接写 裁决.md
    $dirs = New-Object System.Collections.Generic.List[string]
    if ($perm.Contains('additionalDirectories')) { foreach ($x in @($perm['additionalDirectories'])) { if (-not $dirs.Contains($x)) { $dirs.Add($x) } } }
    $rd = $ReviewsDir -replace '\\', '/'
    if (-not $dirs.Contains($rd)) { $dirs.Add($rd) }
    $perm['additionalDirectories'] = $dirs.ToArray()
}
if (-not $perm.Contains('defaultMode')) { $perm['defaultMode'] = 'acceptEdits' }
$settings | Add-Member -NotePropertyName permissions -NotePropertyValue ([pscustomobject]$perm) -Force

$json = $settings | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($settingsFile, $json, $utf8NoBom)
Write-Step "已写入 $settingsFile（模型 $mainModel，推理强度 $Effort）"

# ---------- 3. CLAUDE.md -> AGENTS.md ----------
$agentsMd = Join-Path $ReviewsDir 'AGENTS.md'
$claudeMd = Join-Path $ReviewsDir 'CLAUDE.md'
if ($BotHome) {
    Write-Step 'Bot 的 CLAUDE.md 由 Orca 维护，这里不动；政委说明写在 Bot 的 SOUL.md 里。'
}
elseif (Test-Path -LiteralPath $claudeMd) {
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
if ($RegisterInOrca -and $BotHome) {
    Write-Step 'Bot 已有自己的 Orca 工作区，跳过登记。'
}
elseif ($RegisterInOrca) {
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
    Push-Location -LiteralPath $targetDir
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

if ($BotHome) {
    Write-Step "完成。总控可用 orca orchestration send --to bot:$botName 把审查发给它。"
}
else {
    Write-Step '完成。总控可用 Start-DeepSeekReview.ps1 在 Orca 里新开政委会话。'
}

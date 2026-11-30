# Prints one ASCII line saying what this Claude Code session is really running on,
# so the reviewer can quote it in its replies and verdicts.
#
# It checks two independent things:
#   1. the environment this process actually got from the workspace or bot settings
#      (ANTHROPIC_BASE_URL, ANTHROPIC_MODEL and the display name);
#   2. the newest reply recorded in this session's own transcript under ~/.claude/projects:
#      Anthropic reply ids start with "msg_", DeepSeek's are 36-character UUIDs.
# Output starts with OK only when both point at DeepSeek; otherwise WARN.

param(
    # Working directory of the session (defaults to the current directory)
    [string]$SessionDir = (Get-Location).Path
)

$ErrorActionPreference = 'SilentlyContinue'

$base = $env:ANTHROPIC_BASE_URL
$model = "$env:ANTHROPIC_MODEL" -replace '\[1m\]$', ''
$label = $env:ANTHROPIC_DEFAULT_OPUS_MODEL_NAME
if (-not $label) { $label = 'none' }
if (-not $model) { $model = 'none' }
$hostName = 'api.anthropic.com(default)'
if ($base) { try { $hostName = ([uri]$base).Host } catch { $hostName = $base } }

$configDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
$slug = $SessionDir.TrimEnd('\') -replace '[^A-Za-z0-9]', '-'
$transcriptDir = Join-Path (Join-Path $configDir 'projects') $slug

$replyModel = 'unknown'
$provider = 'unknown'
$latest = Get-ChildItem -LiteralPath $transcriptDir -Filter '*.jsonl' |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($latest) {
    $lines = @(Get-Content -LiteralPath $latest.FullName -Tail 300 -Encoding UTF8)
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $e = $null
        try { $e = $lines[$i] | ConvertFrom-Json } catch { continue }
        if (-not $e -or $e.type -ne 'assistant' -or -not $e.message -or -not $e.message.id) { continue }
        if ("$($e.message.model)" -eq '<synthetic>') { continue }
        $replyModel = "$($e.message.model)"
        $id = "$($e.message.id)"
        if ($id -like 'msg_*') { $provider = 'Anthropic' }
        elseif ($id -match '^[0-9a-fA-F-]{36}$') { $provider = 'DeepSeek' }
        break
    }
}

$ok = ($hostName -like '*deepseek*') -and ($provider -eq 'DeepSeek')
$status = if ($ok) { 'OK' } else { 'WARN' }
"$status label=$label model=$model host=$hostName last_reply_model=$replyModel last_reply_provider=$provider"

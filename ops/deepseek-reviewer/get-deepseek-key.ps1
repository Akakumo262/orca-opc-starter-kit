# Claude Code apiKeyHelper: prints the DeepSeek API key to stdout, nothing else.
#
# Setup-DeepSeekReviewer.ps1 copies this file next to the encrypted key
# (default: $HOME\.deepseek\). The key file is a DPAPI-protected SecureString,
# so only the same Windows user on the same machine can decrypt it.
# If DEEPSEEK_API_KEY is set in the environment, it wins over the file.

$ErrorActionPreference = 'Stop'

if ($env:DEEPSEEK_API_KEY -and $env:DEEPSEEK_API_KEY.Trim()) {
    [Console]::Out.Write($env:DEEPSEEK_API_KEY.Trim())
    exit 0
}

$keyFile = Join-Path $PSScriptRoot 'api-key.dpapi'
if (-not (Test-Path -LiteralPath $keyFile)) {
    [Console]::Error.WriteLine("DeepSeek API key not found at $keyFile. Run Setup-DeepSeekReviewer.ps1 -SetKey first.")
    exit 1
}

$secure = (Get-Content -LiteralPath $keyFile -Raw).Trim() | ConvertTo-SecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try {
    [Console]::Out.Write([Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr))
}
finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
}

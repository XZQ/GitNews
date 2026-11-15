# Setup Android env vars (user-level, idempotent). ASCII only to avoid
# Windows PowerShell 5.1 GBK/UTF-8 encoding issues.
param(
  [string]$Sdk = ''
)

# Resolve the SDK from an explicit argument, existing env vars, or the default
# per-user location; never hardcode a specific machine's profile path.
if (-not $Sdk) { $Sdk = $env:ANDROID_HOME }
if (-not $Sdk) { $Sdk = $env:ANDROID_SDK_ROOT }
if (-not $Sdk) { $Sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$pt = Join-Path $Sdk 'platform-tools'

if (-not (Test-Path (Join-Path $pt 'adb.exe'))) {
  Write-Host "adb.exe not found under $pt - pass -Sdk <path> or set ANDROID_HOME." -ForegroundColor Red
  exit 1
}
$sdk = $Sdk

[Environment]::SetEnvironmentVariable('ANDROID_HOME', $sdk, 'User')
Write-Host "ANDROID_HOME = $sdk"

$p = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($null -eq $p) { $p = '' }
if ($p -notlike "*$pt*") {
  [Environment]::SetEnvironmentVariable('Path', ($p.TrimEnd(';') + ';' + $pt).TrimStart(';'), 'User')
  Write-Host "User PATH appended: $pt" -ForegroundColor Green
} else {
  Write-Host 'User PATH already contains platform-tools, skipped.'
}

Write-Host ''
Write-Host 'Done. Open a NEW terminal window, then run: adb --version' -ForegroundColor Green

param(
  [string]$Root = (Get-Location).Path,
  [string]$BaseRef
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$rootPath = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Root).Path)

# Mirror the changed-format check: prefer an explicit base ref, then the CI
# environment, so committed whitespace errors are caught even though a fresh
# checkout leaves a clean working tree (where `git diff --check` alone is a no-op).
if ([string]::IsNullOrWhiteSpace($BaseRef)) {
  if (-not [string]::IsNullOrWhiteSpace($env:HARNESS_BASE_REF)) {
    $BaseRef = $env:HARNESS_BASE_REF
  } elseif (-not [string]::IsNullOrWhiteSpace($env:GITHUB_BASE_REF)) {
    $BaseRef = "origin/$($env:GITHUB_BASE_REF)"
  }
}

# PS 5.1 wraps native stderr as a terminating ErrorRecord under EAP=Stop; git
# warnings (e.g. CRLF) must not fail the run. Use SilentlyContinue without stderr
# redirection (the redirection itself re-throws under StrictMode). Whitespace
# errors are reported via the exit code, which we collect explicitly.
$previousPreference = $ErrorActionPreference
$ErrorActionPreference = 'SilentlyContinue'
$failed = $false
try {
  & git -C $rootPath diff --check
  if ($LASTEXITCODE -ne 0) { $failed = $true }
  & git -C $rootPath diff --cached --check
  if ($LASTEXITCODE -ne 0) { $failed = $true }

  if (-not [string]::IsNullOrWhiteSpace($BaseRef) -and $BaseRef -notmatch '^0+$') {
    & git -C $rootPath rev-parse --verify "$BaseRef^{commit}" | Out-Null
    if ($LASTEXITCODE -eq 0) {
      & git -C $rootPath diff --check "$BaseRef...HEAD"
      if ($LASTEXITCODE -ne 0) { $failed = $true }
    }
    # An unavailable base (e.g. after a force-push) degrades to the working-tree
    # checks above rather than failing a legitimate push.
  }
} finally {
  $ErrorActionPreference = $previousPreference
}

if ($failed) {
  Write-Error 'Whitespace check failed: git diff --check reported errors.'
  exit 1
}
Write-Output 'Whitespace check passed.'
exit 0

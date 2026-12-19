param(
  [string]$Root = (Get-Location).Path
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).Path
$errors = [System.Collections.Generic.List[string]]::new()

$testRoot = Join-Path $rootPath 'test'
$machineLocalPatterns = @(
  'C:[\\/]Windows[\\/]Fonts',
  '[A-Za-z]:[\\/](flutter_sdk|flutter_pub_cache)([\\/]|$)'
)

Get-ChildItem -LiteralPath $testRoot -Recurse -Filter '*.dart' -File |
  ForEach-Object {
    $file = $_
    $content = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
    foreach ($pattern in $machineLocalPatterns) {
      if ($content -match $pattern) {
        $relative = $file.FullName.Substring($rootPath.Length).TrimStart([char]92, [char]47)
        $errors.Add("${relative}: contains a machine-local font or Flutter path")
        break
      }
    }
  }

$xcodeProject = Join-Path $rootPath 'macos/Runner.xcodeproj/project.pbxproj'
$objectDefinitions = [regex]::Matches(
  (Get-Content -LiteralPath $xcodeProject -Raw -Encoding UTF8),
  '(?m)^\s*(?<id>[A-F0-9]{24}) /\*.*?\*/ = \{isa = '
)
$duplicateObjectIds = @(
  $objectDefinitions |
    ForEach-Object { $_.Groups['id'].Value } |
    Group-Object |
    Where-Object { $_.Count -gt 1 } |
    ForEach-Object { $_.Name }
)
foreach ($objectId in $duplicateObjectIds) {
  $errors.Add("macos/Runner.xcodeproj/project.pbxproj: duplicate object definition $objectId")
}

# Folder-sync tools (e.g. BaiduSync) that mirror a checkout can resurrect
# deleted files as "<name>_<conflict>_<user>_<timestamp>.<ext>" copies. The
# analyzer, pytest and ruff would pick them up and fail with misleading
# diagnostics, so name them here instead. ASCII-only code points for
# the non-ASCII marker keep Windows PowerShell 5.1 parsing intact.
$syncConflictPattern = '_\u51b2\u7a81\u6587\u4ef6_'
$syncRoots = @(
  'lib', 'test', 'tools', 'docs', 'windows', '.github',
  'server/app', 'server/tests', 'server/tools'
) | ForEach-Object { Join-Path $rootPath $_ } | Where-Object { Test-Path -LiteralPath $_ }
$syncCandidates = @(
  Get-ChildItem -LiteralPath $rootPath -File
  Get-ChildItem -LiteralPath $syncRoots -Recurse -File
)
$syncCandidates |
  Where-Object { $_.Name -match $syncConflictPattern -and $_.DirectoryName -notmatch '__pycache__' } |
  ForEach-Object {
    $relative = $_.FullName.Substring($rootPath.Length).TrimStart([char]92, [char]47)
    $errors.Add("${relative}: sync conflict copy; delete it before running the gates")
  }

if ($errors.Count -gt 0) {
  # $ErrorActionPreference='Stop' makes the first Write-Error terminate the
  # script, so report every finding in one record instead of losing the rest.
  Write-Error ("Repository portability check failed:`n" + ($errors -join "`n"))
  exit 1
}

Write-Output 'Repository portability checks passed.'

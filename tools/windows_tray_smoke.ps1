param(
  [string]$ReleaseDir = "build/windows/x64/runner/Release",
  [int]$StartupTimeoutSeconds = 15
)

$ErrorActionPreference = "Stop"
$resolvedRelease = (Resolve-Path -LiteralPath $ReleaseDir).Path
$exe = Join-Path $resolvedRelease "github_news.exe"
if (-not (Test-Path -LiteralPath $exe)) {
  throw "Release executable not found: $exe"
}

$process = $null
try {
  $process = Start-Process -FilePath $exe -WorkingDirectory $resolvedRelease -WindowStyle Hidden -PassThru
  $deadline = [DateTime]::UtcNow.AddSeconds($StartupTimeoutSeconds)
  do {
    Start-Sleep -Milliseconds 250
    $process.Refresh()
    if ($process.HasExited) {
      throw "Application exited before its main window became ready. ExitCode=$($process.ExitCode)"
    }
  } while ($process.MainWindowHandle -eq 0 -and [DateTime]::UtcNow -lt $deadline)

  if ($process.MainWindowHandle -eq 0) {
    throw "Application did not expose a main window within $StartupTimeoutSeconds seconds"
  }
  if (-not $process.CloseMainWindow()) {
    throw "Failed to send the close request to the main window"
  }
  Start-Sleep -Seconds 2
  $process.Refresh()
  if ($process.HasExited) {
    throw "Application exited after window close; tray keep-alive is not active"
  }
  # Process alive is not enough: the window must actually be hidden. A failed
  # hide() leaves the window visible while the process lives, which must fail.
  # .NET MainWindowHandle returns 0 for a hidden window.
  if ($process.MainWindowHandle -ne 0) {
    throw "Main window is still visible after close; hide-to-tray did not take effect"
  }
  Write-Output "Tray smoke test passed. ProcessId=$($process.Id) remained alive with its window hidden after close."
}
finally {
  if ($null -ne $process) {
    if (-not $process.HasExited) {
      # The process may exit between the check and the kill; tolerate that so a
      # finally-block error does not mask the test result.
      Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
    $process.Dispose()
  }
}

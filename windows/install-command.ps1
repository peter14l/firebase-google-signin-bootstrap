# Install a global Windows command for the native PowerShell bootstrap.
param(
  [string]$Name = $(if ($env:FIREBASE_BOOTSTRAP_CMD) { $env:FIREBASE_BOOTSTRAP_CMD } else { 'fgs' }),
  [string]$BinDir = $(if ($env:FIREBASE_BOOTSTRAP_BIN_DIR) { $env:FIREBASE_BOOTSTRAP_BIN_DIR } else { (Join-Path $env:USERPROFILE '.firebase-bootstrap\bin') }),
  [switch]$Uninstall,
  [switch]$Help
)

$ErrorActionPreference = 'Stop'

if ($Help) {
  Write-Host @'
Usage: .\windows\install-command.ps1 [-Name NAME] [-BinDir DIR] [-Uninstall]

Installs a native Windows command (cmd shim) that launches the PowerShell bootstrap.

Examples:
  .\windows\install-command.ps1
  .\windows\install-command.ps1 -Name fgs
  .\windows\install-command.ps1 -Name fgs -Uninstall
'@
  exit 0
}

if ($Name -notmatch '^[A-Za-z0-9._-]+$') {
  Write-Error "Invalid command name '$Name'. Use letters, numbers, dot, underscore, or hyphen."
  exit 1
}

$root = Split-Path -Parent $PSScriptRoot
$targetCmd = Join-Path $BinDir ($Name + '.cmd')
$fgsPs1 = Join-Path $root 'windows\fgs.ps1'

if ($Uninstall) {
  if (Test-Path $targetCmd) {
    Remove-Item -Force $targetCmd
    Write-Host "✔ Removed: $targetCmd"
  } else {
    Write-Host "⚠ Nothing to remove at: $targetCmd"
  }
  exit 0
}

if (-not (Test-Path $fgsPs1)) {
  Write-Error "Bootstrap entrypoint not found: $fgsPs1"
  exit 1
}

if (-not (Test-Path $BinDir)) { New-Item -ItemType Directory -Path $BinDir -Force | Out-Null }

$content = @"
@echo off
setlocal
set "FGS_HOME=$root"
where pwsh >nul 2>nul
if %errorlevel%==0 (
  pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%FGS_HOME%\windows\fgs.ps1" %*
  exit /b %errorlevel%
)
powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%FGS_HOME%\windows\fgs.ps1" %*
exit /b %errorlevel%
"@
[IO.File]::WriteAllText($targetCmd, ($content -replace "`n", "`r`n"), [Text.UTF8Encoding]::new($false))
Write-Host "✔ Installed command: $Name"
Write-Host "  $targetCmd -> $fgsPs1"

$current = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = @($current -split ';' | Where-Object { $_ })
if ($parts -notcontains $BinDir) {
  $parts += $BinDir
  [Environment]::SetEnvironmentVariable('Path', ($parts -join ';'), 'User')
  Write-Host "✔ Added $BinDir to your Windows user PATH (new terminals will see it)."
} else {
  Write-Host "✔ $BinDir is already in your Windows user PATH."
}

Write-Host "`nRun it from any new terminal:"
Write-Host "  $Name"
Write-Host "`nTo uninstall:"
Write-Host "  powershell -ExecutionPolicy Bypass -File `"$root\windows\install-command.ps1`" -Name $Name -Uninstall"

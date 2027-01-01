# Installs Battery Alert for the current user. No administrator rights needed.
#   install.ps1                  install, or update an existing install
#   install.ps1 -Threshold 85    alert at 85% instead of 80%
#   install.ps1 -Uninstall       stop it and remove everything

param(
    [ValidateRange(1, 100)]
    [int]$Threshold = 80,
    [switch]$Uninstall,
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'BatteryAlert'),
    [string]$StartupDir = [Environment]::GetFolderPath('Startup')
)

$ErrorActionPreference = 'Stop'

$script   = Join-Path $InstallDir 'battery_alert.ps1'
$log      = Join-Path $InstallDir 'battery_alert.log'
$shortcut = Join-Path $StartupDir 'Battery Alert.lnk'

# Stop the copy that is already running, if any
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
    Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf("-File `"$script`"", [StringComparison]::OrdinalIgnoreCase) -ge 0 } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

if ($Uninstall) {
    $shortcut, $script, $log | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Remove-Item -LiteralPath $_ }
    if ((Test-Path -LiteralPath $InstallDir) -and -not (Get-ChildItem -LiteralPath $InstallDir -Force)) {
        Remove-Item -LiteralPath $InstallDir
    }
    Write-Host 'Battery Alert was removed.'
    exit
}

New-Item -ItemType Directory -Force $InstallDir | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'battery_alert.ps1') -Destination $script -Force

# A shortcut in the Startup folder runs it at every login.
# conhost --headless runs PowerShell without opening a window.
$link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
$link.TargetPath       = "$env:WINDIR\System32\conhost.exe"
$link.Arguments        = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" -Threshold $Threshold"
$link.WorkingDirectory = $InstallDir
$link.Description      = 'Battery Alert'
$link.Save()

Start-Process -FilePath $shortcut

Write-Host "Battery Alert is running and will start at every login (alerts at $Threshold% while charging)."

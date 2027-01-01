# Installs Overjuice for the current user. No administrator rights needed.
#   install.ps1                  install, or update an existing install
#   install.ps1 -Threshold 85    alert at 85% (saved in the config file)
#   install.ps1 -Uninstall       stop it and remove everything

param(
    [ValidateRange(1, 100)]
    [int]$Threshold,
    [switch]$Uninstall,
    # The tests change these
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'Overjuice'),
    [string]$StartupDir = [Environment]::GetFolderPath('Startup'),
    [string]$AppId = 'Overjuice'
)

$ErrorActionPreference = 'Stop'

$script   = Join-Path $InstallDir 'overjuice.ps1'
$config   = Join-Path $InstallDir 'config.txt'
$png      = Join-Path $InstallDir 'overjuice.png'
$ico      = Join-Path $InstallDir 'overjuice.ico'
$files    = $script, $config, $png, $ico, (Join-Path $InstallDir 'overjuice.log')
$shortcut = Join-Path $StartupDir 'Overjuice.lnk'
$appKey   = "HKCU:\Software\Classes\AppUserModelId\$AppId"    # its name and icon in notifications

# Before version 1.1.0, Overjuice was called Battery Alert
$oldDir      = Join-Path (Split-Path $InstallDir) 'BatteryAlert'
$oldScript   = Join-Path $oldDir 'battery_alert.ps1'
$oldConfig   = Join-Path $oldDir 'config.txt'
$oldFiles    = $oldScript, $oldConfig, (Join-Path $oldDir 'battery_alert.log')
$oldShortcut = Join-Path $StartupDir 'Battery Alert.lnk'

function Close-RunningCopy($Path) {
    # Windows drops the quotes around the path when it has no spaces, so they are optional here
    $pattern = '-File "?' + [regex]::Escape($Path)
    $running = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -match $pattern })
    if ($running) {
        $running | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
        Start-Sleep -Seconds 1    # until it has let go of the install folder
    }
}

# Deletes the files, then the folder if nothing else is in it
function Clear-Install($Dir, $Paths) {
    $Paths | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Remove-Item -LiteralPath $_ }
    if ((Test-Path -LiteralPath $Dir) -and -not (Get-ChildItem -LiteralPath $Dir -Force)) {
        Remove-Item -LiteralPath $Dir
    }
}

Close-RunningCopy $script
Close-RunningCopy $oldScript

if ($Uninstall) {
    Clear-Install $InstallDir ($files + $shortcut)
    Clear-Install $oldDir ($oldFiles + $oldShortcut)
    if (Test-Path $appKey) { Remove-Item $appKey -Recurse }
    Write-Host 'Overjuice was removed.'
    exit
}

New-Item -ItemType Directory -Force $InstallDir | Out-Null

if ((Test-Path -LiteralPath $oldScript) -or (Test-Path -LiteralPath $oldShortcut)) {
    if ((Test-Path -LiteralPath $oldConfig) -and -not (Test-Path -LiteralPath $config)) {
        Copy-Item -LiteralPath $oldConfig -Destination $config
    }
    Clear-Install $oldDir ($oldFiles + $oldShortcut)
    Write-Host 'Moved your Battery Alert install to Overjuice.'
}

$repo = Split-Path $PSScriptRoot
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'overjuice.ps1') -Destination $script -Force
Copy-Item -LiteralPath (Join-Path $repo 'assets\overjuice.png') -Destination $png -Force
Copy-Item -LiteralPath (Join-Path $repo 'assets\overjuice.ico') -Destination $ico -Force

if (-not (Test-Path -LiteralPath $config)) {
    Copy-Item -LiteralPath (Join-Path $repo 'config.example') -Destination $config
}
if ($PSBoundParameters.ContainsKey('Threshold')) {
    $lines = @(Get-Content -LiteralPath $config) -replace '^\s*THRESHOLD\s*=.*', "THRESHOLD=$Threshold"
    if ($lines -notcontains "THRESHOLD=$Threshold") { $lines += "THRESHOLD=$Threshold" }
    Set-Content -LiteralPath $config -Value $lines -Encoding UTF8
}

New-Item $appKey -Force | Out-Null
Set-ItemProperty $appKey -Name DisplayName -Value 'Overjuice'
Set-ItemProperty $appKey -Name IconUri -Value $png

# A shortcut in the Startup folder runs it at every login.
# conhost --headless runs PowerShell without opening a window.
$link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
$link.TargetPath       = "$env:WINDIR\System32\conhost.exe"
$link.Arguments        = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`""
$link.WorkingDirectory = $InstallDir
$link.IconLocation     = $ico
$link.Description      = 'Overjuice'
$link.Save()

Start-Process -FilePath $shortcut

Write-Host 'Overjuice is running and will start at every login.'
Write-Host "Settings: $config"

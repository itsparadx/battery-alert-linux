#Requires -PSEdition Desktop
# Overjuice for Windows: notifies you to unplug the charger at a set battery level.
# Needs only Windows PowerShell 5.1, which ships with Windows.

param(
    # Show one alert now and exit, to check that notifications and sound work
    [switch]$Test,
    # Print the version and exit
    [switch]$Version
)

$ErrorActionPreference = 'Stop'

$AppVersion  = '1.1.0'
$ConfigFile  = Join-Path $PSScriptRoot 'config.txt'
$LogFile     = Join-Path $PSScriptRoot 'overjuice.log'
$SoundFile   = "$env:WINDIR\Media\Alarm01.wav"
$PollSeconds = 10

# Windows only shows notifications from a registered app. The installer registers Overjuice;
# until then, use PowerShell's own ID.
$AppId = 'Overjuice'
if (-not (Test-Path "HKCU:\Software\Classes\AppUserModelId\$AppId")) {
    $AppId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
}
$Tag = 'overjuice'

# Defaults, overridden by the config file
$Settings = @{ THRESHOLD = 80; REPEAT_SECONDS = 20; SOUND = 'on' }

$State = @{ Alerting = $false; BatteryMissing = $false; LastError = '' }

Add-Type -AssemblyName System.Windows.Forms
$null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
$null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]

function Write-AlertLog($Message) {
    # Start over at 1 MB so the log cannot fill the disk
    if ((Test-Path -LiteralPath $LogFile) -and (Get-Item -LiteralPath $LogFile).Length -gt 1MB) {
        Remove-Item -LiteralPath $LogFile
    }
    Add-Content -LiteralPath $LogFile "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Message" -Encoding UTF8
}

function Test-Between($Value, $Min, $Max) {
    ($Value -match '^[0-9]{1,4}$') -and ([int]$Value -ge $Min) -and ([int]$Value -le $Max)
}

function Import-Config {
    if (-not (Test-Path -LiteralPath $ConfigFile)) { return }

    foreach ($line in Get-Content -LiteralPath $ConfigFile) {
        $line = ($line -replace '#.*$', '') -replace '\s', ''
        if (-not $line) { continue }
        $key, $value = $line -split '=', 2

        if ($key -ceq 'THRESHOLD' -and (Test-Between $value 1 100)) {
            $Settings.THRESHOLD = [int]$value
        }
        elseif ($key -ceq 'REPEAT_SECONDS' -and (Test-Between $value 5 3600)) {
            $Settings.REPEAT_SECONDS = [int]$value
        }
        elseif ($key -ceq 'SOUND' -and $value -cmatch '^(on|off)$') {
            $Settings.SOUND = $value
        }
        else {
            Write-AlertLog "Ignoring invalid setting: $line"
        }
    }
}

# Turns Windows' raw numbers into Capacity and Charging. Returns nothing if there is no battery.
function ConvertTo-Battery([int]$ChargeStatus, [single]$LifePercent) {
    # 8 = charging, 128 = no battery, 255 = unknown. An unknown percentage is reported as 2.55.
    if ($ChargeStatus -ge 128 -or $LifePercent -gt 1) { return }
    [pscustomobject]@{
        Capacity = [int][math]::Round($LifePercent * 100)
        Charging = ($ChargeStatus -band 8) -ne 0
    }
}

function Get-Battery {
    $power = [System.Windows.Forms.SystemInformation]::PowerStatus
    ConvertTo-Battery $power.BatteryChargeStatus $power.BatteryLifePercent
}

function Show-Alert($Capacity) {
    # [char]0x2014 is a long dash; PowerShell 5.1 misreads it if typed directly in this file
    $text = "Battery at $Capacity% $([char]0x2014) Unplug charger"

    # "reminder" keeps the notification on screen until it is dismissed
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml(@"
<toast scenario="reminder">
  <visual><binding template="ToastGeneric">
    <text>Enough juice!</text>
    <text>$text</text>
  </binding></visual>
  <actions><action activationType="system" arguments="dismiss" content=""/></actions>
  <audio silent="true"/>
</toast>
"@)
    $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
    $toast.Tag = $Tag      # same tag and group: each alert replaces the last one
    $toast.Group = $Tag
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppId).Show($toast)

    if ($Settings.SOUND -eq 'on' -and (Test-Path $SoundFile)) {
        (New-Object System.Media.SoundPlayer $SoundFile).PlaySync()
    }
}

function Clear-Alert {
    [Windows.UI.Notifications.ToastNotificationManager]::History.Remove($Tag, $Tag, $AppId)
}

# Checks the battery once, alerts if needed and returns the seconds until the next check
function Invoke-Check {
    $battery = Get-Battery

    if (-not $battery) {
        if (-not $State.BatteryMissing) { Write-AlertLog 'No battery found, waiting for one' }
        $State.BatteryMissing = $true
        $State.Alerting = $false
        return $PollSeconds
    }
    $State.BatteryMissing = $false

    if ($battery.Charging -and ($State.Alerting -or $battery.Capacity -ge $Settings.THRESHOLD)) {
        if (-not $State.Alerting) { Write-AlertLog "Alerting, battery at $($battery.Capacity)%" }
        $State.Alerting = $true
        Show-Alert $battery.Capacity
        return $Settings.REPEAT_SECONDS
    }

    if ($State.Alerting) {
        $State.Alerting = $false
        Write-AlertLog "No longer charging, battery at $($battery.Capacity)%"
        Clear-Alert
    }
    return $PollSeconds
}

# Like Invoke-Check, but an error is logged (once, if it keeps happening) instead of stopping the program
function Invoke-SafeCheck {
    try {
        $delay = Invoke-Check
        $State.LastError = ''
        return $delay
    }
    catch {
        if ("$_" -ne $State.LastError) {
            $State.LastError = "$_"
            try { Write-AlertLog "Error: $_" } catch { $null = $_ }    # for example, the disk is full
        }
        return $PollSeconds
    }
}

# Stop here when dot-sourced, so the tests can load the functions
if ($MyInvocation.InvocationName -eq '.') { return }

if ($Version) { $AppVersion; exit }

Import-Config

if ($Test) {
    $battery = Get-Battery
    Show-Alert $(if ($battery) { $battery.Capacity } else { 0 })
    exit
}

Write-AlertLog "Overjuice $AppVersion started, threshold $($Settings.THRESHOLD)%"
while ($true) {
    Start-Sleep -Seconds (Invoke-SafeCheck)
}

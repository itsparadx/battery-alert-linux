#Requires -PSEdition Desktop
# Windows version of battery_alert.sh. Needs only Windows PowerShell 5.1, which ships with Windows.

param(
    [ValidateRange(1, 100)]
    [int]$Threshold = 80,

    # Show one alert now and exit, to check that notifications and sound work
    [switch]$Test
)

$ErrorActionPreference = 'Stop'

$Sound   = "$env:WINDIR\Media\Alarm01.wav"
$LogFile = Join-Path $PSScriptRoot 'battery_alert.log'

# Windows only shows notifications from a registered app, so use PowerShell's own ID
$AppId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
$Tag   = 'battery-alert'

Add-Type -AssemblyName System.Windows.Forms
$null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
$null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]

function Write-Log($Message) {
    if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) { Remove-Item $LogFile }
    Add-Content $LogFile "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Message" -Encoding UTF8
}

function Get-Battery {
    $power = [System.Windows.Forms.SystemInformation]::PowerStatus
    $state = [int]$power.BatteryChargeStatus
    [pscustomobject]@{
        Capacity = [int][math]::Round($power.BatteryLifePercent * 100)
        # 8 = charging, 128 = no battery, 255 = unknown (which also has the charging bit set)
        Charging = ($state -lt 128) -and (($state -band 8) -ne 0)
    }
}

function Show-Alert($Capacity) {
    # [char]0x2014 is a long dash; PowerShell 5.1 misreads it if typed directly in this file
    $text = "Battery at $Capacity% $([char]0x2014) Unplug charger"

    # "reminder" keeps the notification on screen until it is dismissed
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml(@"
<toast scenario="reminder">
  <visual><binding template="ToastGeneric">
    <text>Battery Alert</text>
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

    if (Test-Path $Sound) {
        (New-Object System.Media.SoundPlayer $Sound).PlaySync()
    }
}

function Clear-Alert {
    [Windows.UI.Notifications.ToastNotificationManager]::History.Remove($Tag, $Tag, $AppId)
}

if ($Test) {
    Show-Alert (Get-Battery).Capacity
    exit
}

Write-Log "Started, threshold $Threshold%"

while ($true) {
    try {
        $battery = Get-Battery

        if ($battery.Capacity -ge $Threshold -and $battery.Charging) {
            Write-Log "Alerting, battery at $($battery.Capacity)%"

            while ($battery.Charging) {
                Show-Alert $battery.Capacity
                Start-Sleep -Seconds 20
                $battery = Get-Battery
            }

            Clear-Alert
            Write-Log "No longer charging, battery at $($battery.Capacity)%"
        }
    }
    catch {
        # Keep running after an error, like Restart=always in the systemd service
        Write-Log "Error: $_"
    }

    Start-Sleep -Seconds 10
}

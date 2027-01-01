#Requires -PSEdition Desktop
# Tests for the Windows scripts, using a fake battery and temporary folders.
# Run with: powershell -ExecutionPolicy Bypass -File tests\test_windows.ps1

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$tmp  = Join-Path ([IO.Path]::GetTempPath()) "overjuice-test-$PID"
$null = New-Item -ItemType Directory $tmp
$failed = $false

function Assert-Equal($Name, $Expected, $Actual) {
    if ("$Expected" -ceq "$Actual") { Write-Output "ok    $Name" }
    else {
        Write-Output "FAIL  $Name", "      expected: $Expected", "      actual:   $Actual"
        $script:failed = $true
    }
}

try {
    . (Join-Path $repo 'windows\overjuice.ps1')
    $LogFile    = Join-Path $tmp 'test.log'
    $ConfigFile = Join-Path $tmp 'config.txt'

    # --- Reading the battery
    function Get-Reading($Status, $Percent) {
        $b = ConvertTo-Battery $Status $Percent
        if ($b) { "$($b.Capacity) $($b.Charging)" } else { 'none' }
    }
    Assert-Equal 'charging' '80 True' (Get-Reading 8 0.8)
    Assert-Equal 'high and charging' '91 True' (Get-Reading 9 0.91)
    Assert-Equal 'high, not charging' '100 False' (Get-Reading 1 1.0)
    Assert-Equal 'no battery' 'none' (Get-Reading 128 2.55)
    Assert-Equal 'unknown status' 'none' (Get-Reading 255 0.9)
    Assert-Equal 'unknown percentage' 'none' (Get-Reading 8 2.55)

    # --- Settings
    function Get-Setting($Text) {
        $Settings.THRESHOLD = 80; $Settings.REPEAT_SECONDS = 20; $Settings.SOUND = 'on'
        [IO.File]::WriteAllText($ConfigFile, $Text)
        Import-Config
        "$($Settings.THRESHOLD) $($Settings.REPEAT_SECONDS) $($Settings.SOUND)"
    }
    Assert-Equal 'config.example matches the defaults' '80 20 on' (Get-Setting ([IO.File]::ReadAllText("$repo\config.example")))
    Assert-Equal 'all settings are read' '85 60 off' (Get-Setting "THRESHOLD=85`nREPEAT_SECONDS=60`nSOUND=off")
    Assert-Equal 'spaces and comments' '70 20 on' (Get-Setting "# hi`r`n THRESHOLD = 70 # note`r`n")
    Assert-Equal 'invalid values keep the defaults' '80 20 on' (Get-Setting "THRESHOLD=0`nTHRESHOLD=abc`nREPEAT_SECONDS=1`nSOUND=loud`nJUNK")
    Assert-Equal 'empty file' '80 20 on' (Get-Setting '')

    # --- Alerting
    $script:alerts = 0; $script:clears = 0; $script:fake = $null
    function Get-Battery { if ($script:fake -eq 'error') { throw 'read failed' }; $script:fake }
    function Show-Alert { $script:alerts++ }
    function Clear-Alert { $script:clears++ }
    function Step($Capacity, $Charging) {
        $script:fake = [pscustomobject]@{ Capacity = $Capacity; Charging = $Charging }
        $script:alerts = 0; $script:clears = 0
        $delay = Invoke-SafeCheck
        "$script:alerts $script:clears $delay"
    }
    # Results are: new alerts, alerts cleared, seconds until the next check
    Assert-Equal 'no alert below the threshold' '0 0 10' (Step 79 $true)
    Assert-Equal 'no alert when unplugged' '0 0 10' (Step 90 $false)
    Assert-Equal 'alert at the threshold' '1 0 20' (Step 80 $true)
    Assert-Equal 'alert repeats' '1 0 20' (Step 81 $true)
    Assert-Equal 'alert is cleared when unplugged' '0 1 10' (Step 81 $false)
    Assert-Equal 'alert is cleared only once' '0 0 10' (Step 81 $false)

    Remove-Item $LogFile
    $script:fake = $null; $null = Invoke-SafeCheck; $null = Invoke-SafeCheck
    Assert-Equal 'a missing battery is logged only once' 1 @(Get-Content $LogFile).Count
    Remove-Item $LogFile
    $script:fake = 'error'; $null = Invoke-SafeCheck
    Assert-Equal 'an error does not stop the program' 10 (Invoke-SafeCheck)
    Assert-Equal 'a repeated error is logged only once' 1 @(Get-Content $LogFile).Count
    [IO.File]::WriteAllText($LogFile, 'x' * 1100000)
    Write-AlertLog 'new'
    Assert-Equal 'a large log is started over' $true ((Get-Item $LogFile).Length -lt 100)

    # --- Installer, in temporary folders
    $inst = Join-Path $tmp 'installed here'
    $startup = Join-Path $tmp 'startup'
    $null = New-Item -ItemType Directory $startup
    $appId = "Overjuice.Test.$PID"
    $appKey = "HKCU:\Software\Classes\AppUserModelId\$appId"
    function Install([string[]]$Options) {
        $null = powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$repo\windows\install.ps1" -InstallDir $inst -StartupDir $startup -AppId $appId @Options
        $LASTEXITCODE
    }
    function Get-Running {
        @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
            Where-Object { "$($_.CommandLine)".Contains("$inst\overjuice.ps1") }).Count
    }
    function Wait-Log($Count) {
        foreach ($i in 1..60) {
            $lines = @(Get-Content "$inst\overjuice.log" -ErrorAction SilentlyContinue | Where-Object { $_ -match 'started' })
            if ($lines.Count -ge $Count) { break }
            Start-Sleep -Milliseconds 500
        }
        $lines[-1] -replace '^.*started, ', ''
    }
    function Get-SavedThreshold { (Get-Content "$inst\config.txt") -match '^THRESHOLD' }

    Assert-Equal 'install succeeds' 0 (Install)
    Assert-Equal 'it starts' 'threshold 80%' (Wait-Log 1)
    Assert-Equal 'a login shortcut is created' $true (Test-Path "$startup\Overjuice.lnk")
    Assert-Equal 'notifications use its name' 'Overjuice' (Get-ItemProperty $appKey).DisplayName
    Assert-Equal 'notifications use its icon' $true (Test-Path (Get-ItemProperty $appKey).IconUri)
    Assert-Equal 'threshold option succeeds' 0 (Install '-Threshold', '85')
    Assert-Equal 'it restarts with the new threshold' 'threshold 85%' (Wait-Log 2)
    Assert-Equal 'updating succeeds' 0 (Install)
    Assert-Equal 'updating keeps the settings' 'THRESHOLD=85' (Get-SavedThreshold)
    $null = Wait-Log 3
    Assert-Equal 'only one copy is running' 1 (Get-Running)
    [IO.File]::WriteAllText("$inst\config.txt", 'SOUND=off')
    $null = Install '-Threshold', '60'
    Assert-Equal 'threshold is added if missing' 'SOUND=off THRESHOLD=60' (Get-Content "$inst\config.txt")
    $null = Wait-Log 4
    Assert-Equal 'uninstall succeeds' 0 (Install '-Uninstall')
    Assert-Equal 'nothing is running' 0 (Get-Running)
    Assert-Equal 'every file is removed' '' (Get-ChildItem $startup, $inst -ErrorAction SilentlyContinue)
    Assert-Equal 'the install folder is removed' $false (Test-Path $inst)
    Assert-Equal 'the notification name is removed' $false (Test-Path $appKey)

    # Windows drops the quotes around a path without spaces when it starts the program
    $inst = Join-Path $tmp 'installed'
    $null = Install; $null = Wait-Log 1
    $null = Install; $null = Wait-Log 2
    Assert-Equal 'path without spaces: only one copy is running' 1 (Get-Running)
    $null = Install '-Uninstall'
    Assert-Equal 'path without spaces: uninstall stops it' 0 (Get-Running)

    # --- Moving over from Battery Alert, the name before 1.1.0
    $old = Join-Path $tmp 'BatteryAlert'
    function Add-OldInstall {
        $null = New-Item -ItemType Directory $old
        [IO.File]::WriteAllText("$old\battery_alert.ps1", 'Start-Sleep 120')
        [IO.File]::WriteAllText("$old\config.txt", 'THRESHOLD=70')
        [IO.File]::WriteAllText("$old\battery_alert.log", 'old')
        [IO.File]::WriteAllText("$startup\Battery Alert.lnk", 'old')
        Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File $old\battery_alert.ps1"
    }
    $oldCopy = Add-OldInstall
    $null = Install
    Assert-Equal 'the old settings are kept' 'threshold 70%' (Wait-Log 1)
    Assert-Equal 'the old copy is stopped' $true $oldCopy.HasExited
    Assert-Equal 'the old files are removed' 'Overjuice.lnk' (Get-ChildItem $startup, $old -ErrorAction SilentlyContinue).Name
    $null = Install '-Uninstall'
    $oldCopy = Add-OldInstall
    $null = Install '-Uninstall'
    Assert-Equal 'uninstall also removes the old install' 'True ' "$($oldCopy.HasExited) $(Get-ChildItem $startup, $old -ErrorAction SilentlyContinue)"
}
finally {
    # Also stops the installed copy if a test failed halfway
    if (Test-Path Function:\Install) { $null = Install '-Uninstall' }
    Remove-Item -LiteralPath $tmp -Recurse -Force
}

exit [int]$failed

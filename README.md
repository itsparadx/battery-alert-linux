# Battery Alert for Linux and Windows

[![CI](https://github.com/itsparadx/battery-alert-linux/actions/workflows/ci.yml/badge.svg)](https://github.com/itsparadx/battery-alert-linux/actions/workflows/ci.yml)

A lightweight battery monitor that tells you to unplug the charger when the battery reaches a set level (80% by default).

- Repeats the notification, with an optional sound, until charging stops
- Starts on login and runs in the background
- Keeps running after errors
- Needs no administrator rights to run
- Uses only Bash and systemd on Linux, and only PowerShell on Windows

**Go to:** [Linux](#linux) · [Windows](#windows) · [Settings](#settings) · [Development](#development)

---

## Linux

Requires systemd and `notify-send`. `paplay` is optional, for sound. On Ubuntu or Debian:

```bash
sudo apt install libnotify-bin pulseaudio-utils
```

### Install or update

```bash
git clone https://github.com/itsparadx/battery-alert-linux.git
cd battery-alert-linux
./install.sh
```

To update later, run `git pull` and then `./install.sh` again. Your settings are kept.

### Test the notification

Shows one alert right away, even if the battery is not charging:

```bash
./battery_alert.sh --test
```

### Status, logs and restart

```bash
systemctl --user status battery-alert.service
journalctl --user -u battery-alert.service -f
systemctl --user restart battery-alert.service
```

### Uninstall

Also removes your settings:

```bash
./install.sh --uninstall
```

---

## Windows

Requires Windows 10 or 11. Everything it needs is already included.

### Install or update

In PowerShell:

```powershell
git clone https://github.com/itsparadx/battery-alert-linux.git
cd battery-alert-linux
powershell -ExecutionPolicy Bypass -File windows\install.ps1
```

If you don't have Git, use **Code > Download ZIP** on GitHub, extract it, and run the last command in the extracted folder.

To update later, get the new version and run the last command again. Your settings are kept.

### Test the notification

Shows one alert right away, even if the battery is not charging:

```powershell
powershell -ExecutionPolicy Bypass -File windows\battery_alert.ps1 -Test
```

If you hear the sound but see nothing, check that Do Not Disturb is off and that notifications are allowed for Windows PowerShell in **Settings > System > Notifications**.

### Logs

```powershell
Get-Content "$env:LOCALAPPDATA\BatteryAlert\battery_alert.log" -Tail 20
```

### Uninstall

Also removes your settings:

```powershell
powershell -ExecutionPolicy Bypass -File windows\install.ps1 -Uninstall
```

---

## Settings

The quickest way to change the battery level is to run the installer again:

```bash
./install.sh --threshold 85
```

```powershell
powershell -ExecutionPolicy Bypass -File windows\install.ps1 -Threshold 85
```

For the other settings, edit the config file:

- Linux: `~/.config/battery-alert/config`
- Windows: `%LOCALAPPDATA%\BatteryAlert\config.txt`

| Setting | Default | Meaning |
| --- | --- | --- |
| `THRESHOLD` | `80` | Alert at this battery percentage while charging (1-100) |
| `REPEAT_SECONDS` | `20` | Seconds between repeated alerts (5-3600) |
| `SOUND` | `on` | Play a sound with each alert (`on` or `off`) |

Then run the installer again to restart Battery Alert with the new settings. Invalid settings are ignored and noted in the log.

---

## How It Works

Every 10 seconds it checks the battery percentage and whether the battery is charging. When it is charging at or above the threshold, it alerts and repeats until charging stops, either because the charger was unplugged or because the battery is full.

If the laptop has two batteries, it uses their combined level. Wireless mice, headsets and other devices are ignored.

This project does **not** stop the battery from charging. It only notifies you. Actual charge limiting depends on laptop firmware / BIOS support.

---

## Development

Run the tests. They use a fake battery and temporary folders, so they don't touch an installed copy:

```bash
bash tests/test_linux.sh
```

```powershell
powershell -ExecutionPolicy Bypass -File tests\test_windows.ps1
```

GitHub runs them on every pull request, together with ShellCheck, PSScriptAnalyzer and a real systemd install.

To release a new version:

1. Change the version in both `battery_alert.sh` (`VERSION`) and `windows/battery_alert.ps1` (`$AppVersion`), and merge to `main`.
2. Tag it and push the tag: `git tag v1.0.0`, then `git push origin v1.0.0`.

GitHub then runs the tests and publishes the release.

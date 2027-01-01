<img src="assets/overjuice.svg" alt="" width="96">

# Overjuice

[![CI](https://github.com/itsparadx/overjuice/actions/workflows/ci.yml/badge.svg)](https://github.com/itsparadx/overjuice/actions/workflows/ci.yml)

Your laptop has had enough juice. Overjuice is a lightweight battery monitor for Linux and Windows that tells you to unplug the charger when the battery reaches a set level (80% by default).

- Repeats the notification, with an optional sound, until charging stops
- Starts on login and runs in the background
- Keeps running after errors
- Needs no administrator rights to run
- Uses only Bash and systemd on Linux, and only PowerShell on Windows

Used Battery Alert before? That was the old name. Get the new version and run the installer: it moves your settings over and removes the old copy.

**Go to:** [Linux](#linux) · [Windows](#windows) · [Settings](#settings) · [Development](#development)

---

## Linux

Requires systemd and `notify-send`. `paplay` is optional, for sound. On Ubuntu or Debian:

```bash
sudo apt install libnotify-bin pulseaudio-utils
```

### Install or update

```bash
git clone https://github.com/itsparadx/overjuice.git
cd overjuice
./install.sh
```

To update later, run `git pull` and then `./install.sh` again. Your settings are kept.

### Test the notification

Shows one alert right away, even if the battery is not charging:

```bash
./overjuice.sh --test
```

### Status, logs and restart

```bash
systemctl --user status overjuice.service
journalctl --user -u overjuice.service -f
systemctl --user restart overjuice.service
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
git clone https://github.com/itsparadx/overjuice.git
cd overjuice
powershell -ExecutionPolicy Bypass -File windows\install.ps1
```

If you don't have Git, use **Code > Download ZIP** on GitHub, extract it, and run the last command in the extracted folder.

To update later, get the new version and run the last command again. Your settings are kept.

### Test the notification

Shows one alert right away, even if the battery is not charging. Before you install, it appears under the name Windows PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File windows\overjuice.ps1 -Test
```

If you hear the sound but see nothing, check that Do Not Disturb is off and that notifications are allowed for Overjuice in **Settings > System > Notifications**.

### Logs

```powershell
Get-Content "$env:LOCALAPPDATA\Overjuice\overjuice.log" -Tail 20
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

- Linux: `~/.config/overjuice/config`
- Windows: `%LOCALAPPDATA%\Overjuice\config.txt`

| Setting | Default | Meaning |
| --- | --- | --- |
| `THRESHOLD` | `80` | Alert at this battery percentage while charging (1-100) |
| `REPEAT_SECONDS` | `20` | Seconds between repeated alerts (5-3600) |
| `SOUND` | `on` | Play a sound with each alert (`on` or `off`) |

Then run the installer again to restart Overjuice with the new settings. Invalid settings are ignored and noted in the log.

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

1. Change the version in both `overjuice.sh` (`VERSION`) and `windows/overjuice.ps1` (`$AppVersion`), and merge to `main`.
2. Tag it and push the tag: `git tag v1.0.0`, then `git push origin v1.0.0`.

GitHub then runs the tests and publishes the release.

#!/usr/bin/env bash
# Installs Battery Alert for the current user. Do not run it with sudo.
#   ./install.sh                  install, or update an existing install
#   ./install.sh --threshold 85   alert at 85% (saved in the config file)
#   ./install.sh --uninstall      stop it and remove everything

set -euo pipefail

source_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
script=$HOME/.local/bin/battery_alert.sh    # the systemd service expects it here
service=$config_home/systemd/user/battery-alert.service
config=$config_home/battery-alert/config

fail() {
    echo "Error: $*" >&2
    exit 1
}

threshold=
uninstall=no
while (( $# > 0 )); do
    case "$1" in
        --threshold)
            threshold=${2:-}
            if ! [[ "$threshold" =~ ^[1-9][0-9]?$|^100$ ]]; then
                fail "--threshold needs a number from 1 to 100"
            fi
            shift 2 ;;
        --uninstall) uninstall=yes; shift ;;
        *) fail "unknown option: $1" ;;
    esac
done

(( EUID != 0 )) || fail "run this as your normal user, not with sudo"
command -v systemctl >/dev/null || fail "systemd is required"

if [[ "$uninstall" == yes ]]; then
    systemctl --user disable --now battery-alert.service 2>/dev/null || true
    rm -f "$script" "$service" "$config"
    rmdir "$(dirname "$config")" 2>/dev/null || true
    systemctl --user daemon-reload
    echo "Battery Alert was removed."
    exit
fi

command -v notify-send >/dev/null ||
    fail "notify-send is missing. On Ubuntu or Debian: sudo apt install libnotify-bin"
command -v paplay >/dev/null ||
    echo "Note: paplay is missing, so alerts will be silent. On Ubuntu or Debian: sudo apt install pulseaudio-utils"

install -D -m 755 "$source_dir/battery_alert.sh" "$script"
install -D -m 644 "$source_dir/systemd/battery-alert.service" "$service"
[[ -e "$config" ]] || install -D -m 644 "$source_dir/config.example" "$config"
if [[ -n "$threshold" ]]; then
    sed -i "s/^[[:space:]]*THRESHOLD[[:space:]]*=.*/THRESHOLD=$threshold/" "$config"
    grep -q '^THRESHOLD=' "$config" || printf '\nTHRESHOLD=%s\n' "$threshold" >> "$config"
fi

systemctl --user daemon-reload
systemctl --user enable battery-alert.service
systemctl --user restart battery-alert.service

echo "Battery Alert is running and will start at every login."
echo "Settings: $config"

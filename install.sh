#!/usr/bin/env bash
# Installs Overjuice for the current user. Do not run it with sudo.
#   ./install.sh                  install, or update an existing install
#   ./install.sh --threshold 85   alert at 85% (saved in the config file)
#   ./install.sh --uninstall      stop it and remove everything

set -euo pipefail

source_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
script=$HOME/.local/bin/overjuice    # the systemd service expects it here
service=$config_home/systemd/user/overjuice.service
config=$config_home/overjuice/config
icon=${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps/overjuice.svg

# Before version 1.1.0, Overjuice was called Battery Alert
old_script=$HOME/.local/bin/battery_alert.sh
old_service=$config_home/systemd/user/battery-alert.service
old_config=$config_home/battery-alert/config

fail() {
    echo "Error: $*" >&2
    exit 1
}

# remove SERVICE_FILE SCRIPT CONFIG [OTHER_FILE...]
remove() {
    systemctl --user disable --now "$(basename "$1")" 2>/dev/null || true
    rm -f "$@"
    rmdir "$(dirname "$3")" 2>/dev/null || true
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
    remove "$service" "$script" "$config" "$icon"
    remove "$old_service" "$old_script" "$old_config"
    systemctl --user daemon-reload
    echo "Overjuice was removed."
    exit
fi

command -v notify-send >/dev/null ||
    fail "notify-send is missing. On Ubuntu or Debian: sudo apt install libnotify-bin"
command -v paplay >/dev/null ||
    echo "Note: paplay is missing, so alerts will be silent. On Ubuntu or Debian: sudo apt install pulseaudio-utils"

if [[ -e "$old_service" || -e "$old_script" ]]; then
    if [[ -e "$old_config" && ! -e "$config" ]]; then
        install -D -m 644 "$old_config" "$config"
    fi
    remove "$old_service" "$old_script" "$old_config"
    echo "Moved your Battery Alert install to Overjuice."
fi

install -D -m 755 "$source_dir/overjuice.sh" "$script"
install -D -m 644 "$source_dir/systemd/overjuice.service" "$service"
install -D -m 644 "$source_dir/assets/overjuice.svg" "$icon"
[[ -e "$config" ]] || install -D -m 644 "$source_dir/config.example" "$config"
if [[ -n "$threshold" ]]; then
    sed -i "s/^[[:space:]]*THRESHOLD[[:space:]]*=.*/THRESHOLD=$threshold/" "$config"
    grep -q '^THRESHOLD=' "$config" || printf '\nTHRESHOLD=%s\n' "$threshold" >> "$config"
fi

systemctl --user daemon-reload
systemctl --user enable overjuice.service
systemctl --user restart overjuice.service

echo "Overjuice is running and will start at every login."
echo "Settings: $config"

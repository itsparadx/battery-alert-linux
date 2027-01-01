#!/usr/bin/env bash
# Tests for overjuice.sh and install.sh, using a fake battery and fake system commands.
# Run with: bash tests/test_linux.sh
# shellcheck disable=SC2034,SC2154,SC2329  # variables and functions shared with overjuice.sh

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0

equal() { # equal NAME EXPECTED ACTUAL
    if [[ "$2" == "$3" ]]; then
        echo "ok    $1"
    else
        printf 'FAIL  %s\n      expected: %s\n      actual:   %s\n' "$1" "$2" "$3"
        failed=1
    fi
}

# shellcheck source=../overjuice.sh
source "$repo/overjuice.sh"

battery() { # battery NAME CAPACITY STATUS [SCOPE]
    mkdir -p "$POWER_DIR/$1"
    echo Battery > "$POWER_DIR/$1/type"
    echo "$2" > "$POWER_DIR/$1/capacity"
    echo "$3" > "$POWER_DIR/$1/status"
    [[ -z "${4:-}" ]] || echo "$4" > "$POWER_DIR/$1/scope"
}

reading() { if read_battery; then echo "$capacity $charging"; else echo none; fi; }

# --- Reading the battery
POWER_DIR=$tmp/power1
mkdir -p "$POWER_DIR/AC"
echo Mains > "$POWER_DIR/AC/type"
equal "charger only means no battery" "none" "$(reading)"
battery hid-mouse 90 Charging Device
equal "a wireless mouse is not the laptop battery" "none" "$(reading)"
battery BAT1 79 Charging
equal "finds a battery that is not called BAT0" "79 yes" "$(reading)"
battery BAT1 100 Full
equal "a full battery is not charging" "100 no" "$(reading)"
battery BAT0 40 Charging
equal "two batteries are averaged" "70 yes" "$(reading)"
echo "" > "$POWER_DIR/BAT0/capacity"
equal "an unreadable battery is skipped" "100 no" "$(reading)"

# --- Settings
settings() { # settings FILE_CONTENTS
    printf '%b' "$1" > "$tmp/config"
    (CONFIG_FILE=$tmp/config; load_config >/dev/null; echo "$THRESHOLD $REPEAT_SECONDS $SOUND")
}
equal "defaults" "80 20 on" "$(settings '')"
equal "config.example matches the defaults" "80 20 on" "$(settings "$(cat "$repo/config.example")")"
equal "all settings are read" "85 60 off" "$(settings 'THRESHOLD=85\nREPEAT_SECONDS=60\nSOUND=off')"
equal "spaces, comments and Windows line endings" "70 20 on" "$(settings '# hi\r\n THRESHOLD = 70 # note\r\n')"
equal "invalid values keep the defaults" "80 20 on" "$(settings 'THRESHOLD=0\nTHRESHOLD=abc\nREPEAT_SECONDS=1\nSOUND=loud\nJUNK\n')"
equal "settings are never run as code" "80 20 on" "$(settings 'THRESHOLD=a[$(touch '"$tmp"'/hacked)]\n')"
equal "no code was run" "no" "$([[ -e "$tmp/hacked" ]] && echo yes || echo no)"

# --- Alerting
POWER_DIR=$tmp/power2
SOUND=on
can_replace=yes
ICON_FILE=$tmp/none.svg
notify-send() {
    if [[ "$1" == --help ]]; then
        [[ "$can_replace" == no ]] || echo "  -r, --replace-id=REPLACE_ID"
        return
    fi
    echo "$*" >> "$tmp/alerts"
    echo 7
}
paplay() { echo sound >> "$tmp/sounds"; return 1; }
step() { # step CAPACITY STATUS -> "number of new alerts, delay"
    battery BAT0 "$1" "$2"
    : > "$tmp/alerts"
    check >> "$tmp/log"
    result="$(wc -l < "$tmp/alerts" | tr -d ' ') $delay"
}
step 79 Charging;    equal "no alert below the threshold" "0 10" "$result"
step 90 Discharging; equal "no alert when unplugged" "0 10" "$result"
step 80 Charging;    equal "alert at the threshold" "1 20" "$result"
equal "alert text" "-u critical -a Overjuice --print-id Enough juice! Battery at 80% — Unplug charger" "$(cat "$tmp/alerts")"
step 81 Charging;    equal "alert repeats" "1 20" "$result"
equal "a repeat replaces the last alert" "-u critical -a Overjuice --print-id --replace-id 7 Enough juice! Battery at 81% — Unplug charger" "$(cat "$tmp/alerts")"
equal "a sound plays with each alert" "2" "$(wc -l < "$tmp/sounds" | tr -d ' ')"
step 81 Discharging; equal "alert stops when unplugged" "0 10" "$result"
SOUND=off; can_replace=no; ICON_FILE=$repo/assets/overjuice.svg
step 95 Charging;    equal "alert starts again when plugged back in" "1 20" "$result"
equal "older notify-send gets the icon but no replace options" "-u critical -a Overjuice -i $ICON_FILE Enough juice! Battery at 95% — Unplug charger" "$(cat "$tmp/alerts")"
equal "no sound when turned off" "2" "$(wc -l < "$tmp/sounds" | tr -d ' ')"
rm -r "$POWER_DIR/BAT0"
check >> "$tmp/log"; check >> "$tmp/log"
equal "a missing battery is logged only once" "1" "$(grep -c 'No battery' "$tmp/log")"

# --- Command line and versions
equal "--version" "$VERSION" "$(bash "$repo/overjuice.sh" --version)"
equal "Windows and Linux versions match" "$VERSION" \
    "$(sed -n "s/^\$AppVersion *= '\(.*\)'.*/\1/p" "$repo/windows/overjuice.ps1" | tr -d '\r')"
bash "$repo/overjuice.sh" --nonsense >/dev/null 2>&1
equal "an unknown option is an error" "2" "$?"

# --- Installer, in a temporary home folder with a fake systemctl
mkdir -p "$tmp/bin"
# shellcheck disable=SC2016  # written to a file, not expanded here
printf '#!/bin/bash\necho "$*" >> "%s/systemctl"\n' "$tmp" > "$tmp/bin/systemctl"
printf '#!/bin/bash\n' | tee "$tmp/bin/notify-send" > "$tmp/bin/paplay"
chmod +x "$tmp/bin/"*
home="$tmp/my home"
mkdir "$home"
run_install() { env -u XDG_CONFIG_HOME -u XDG_DATA_HOME HOME="$home" PATH="$tmp/bin:$PATH" bash "$repo/install.sh" "$@" >/dev/null 2>&1; }
config=$home/.config/overjuice/config
installed() { (cd "$home" && find . -type f | sort | tr '\n' ' '); }
threshold() { grep '^THRESHOLD' "$config"; }

files="./.config/overjuice/config ./.config/systemd/user/overjuice.service ./.local/bin/overjuice ./.local/share/icons/hicolor/scalable/apps/overjuice.svg "

run_install; equal "install succeeds" "0" "$?"
equal "installed files" "$files" "$(installed)"
equal "service is enabled and restarted" "--user daemon-reload|--user enable overjuice.service|--user restart overjuice.service|" "$(tr '\n' '|' < "$tmp/systemctl")"
run_install --threshold 85; equal "threshold is saved" "THRESHOLD=85" "$(threshold)"
run_install;                equal "updating keeps the settings" "THRESHOLD=85" "$(threshold)"
printf 'SOUND=off' > "$config"
run_install --threshold 60; equal "threshold is added if missing" "SOUND=off|THRESHOLD=60|" "$(grep . "$config" | tr '\n' '|')"
run_install --threshold 101; equal "a bad threshold is refused" "1" "$?"
run_install --uninstall;    equal "uninstall removes every file" "" "$(installed)"

# --- Moving over from Battery Alert, the name before 1.1.0
old_install() {
    mkdir -p "$home/.config/battery-alert" "$home/.config/systemd/user" "$home/.local/bin"
    echo THRESHOLD=70 > "$home/.config/battery-alert/config"
    touch "$home/.config/systemd/user/battery-alert.service" "$home/.local/bin/battery_alert.sh"
    : > "$tmp/systemctl"
}
old_install; run_install
equal "the old install is replaced" "$files" "$(installed)"
equal "the old settings are kept" "THRESHOLD=70" "$(threshold)"
equal "the old service is stopped first" "--user disable --now battery-alert.service" "$(head -1 "$tmp/systemctl")"
old_install; run_install --uninstall
equal "uninstall also removes the old install" "" "$(installed)"

exit "$failed"

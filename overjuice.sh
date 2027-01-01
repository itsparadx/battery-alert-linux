#!/usr/bin/env bash
# Overjuice for Linux: notifies you to unplug the charger at a set battery level.

VERSION=1.1.0

POWER_DIR=/sys/class/power_supply
CONFIG_FILE=${XDG_CONFIG_HOME:-$HOME/.config}/overjuice/config
ICON_FILE=${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps/overjuice.svg
SOUND_FILE=/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga
POLL_SECONDS=10

# Defaults, overridden by the config file
THRESHOLD=80
REPEAT_SECONDS=20
SOUND=on

alerting=no
battery_missing=no
notification_id=

log() {
    printf '%s\n' "$*"    # the systemd service sends this to the journal
}

# is_between VALUE MIN MAX
is_between() {
    [[ "$1" =~ ^[0-9]{1,4}$ ]] && (( 10#$1 >= $2 && 10#$1 <= $3 ))
}

load_config() {
    [[ -r "$CONFIG_FILE" ]] || return 0

    local line key value
    while IFS= read -r line || [[ -n "$line" ]]; do
        line=${line%%#*}
        line=${line//[[:space:]]/}
        [[ -n "$line" ]] || continue
        key=${line%%=*}
        value=${line#*=}

        if [[ "$key" == THRESHOLD ]] && is_between "$value" 1 100; then
            THRESHOLD=$((10#$value))
        elif [[ "$key" == REPEAT_SECONDS ]] && is_between "$value" 5 3600; then
            REPEAT_SECONDS=$((10#$value))
        elif [[ "$key" == SOUND && "$value" =~ ^(on|off)$ ]]; then
            SOUND=$value
        else
            log "Ignoring invalid setting: $line"
        fi
    done < "$CONFIG_FILE"
}

# Prints the first line of a file, or nothing if it cannot be read
read_file() {
    local value=
    { IFS= read -r value < "$1"; } 2>/dev/null
    printf '%s' "$value"
}

# Sets capacity (average of all batteries) and charging. Fails if there is no battery.
read_battery() {
    local dir value total=0 count=0
    capacity=0
    charging=no

    for dir in "$POWER_DIR"/*/; do
        [[ "$(read_file "$dir/type")" == Battery ]] || continue
        # Wireless mice, headsets and so on also show up here, with scope "Device"
        [[ "$(read_file "$dir/scope")" != Device ]] || continue
        value=$(read_file "$dir/capacity")
        is_between "$value" 0 100 || continue

        total=$((total + value))
        count=$((count + 1))
        if [[ "$(read_file "$dir/status")" == Charging ]]; then
            charging=yes
        fi
    done

    (( count > 0 )) || return 1
    capacity=$((total / count))
}

# Fails if the notification could not be shown
send_alert() {
    local args=(-u critical -a Overjuice) new_id result=0
    [[ ! -r "$ICON_FILE" ]] || args+=(-i "$ICON_FILE")

    # Newer versions of notify-send can replace the last alert instead of piling them up
    if notify-send --help 2>/dev/null | grep -q -- --replace-id; then
        args+=(--print-id)
        [[ -z "$notification_id" ]] || args+=(--replace-id "$notification_id")
    fi

    if new_id=$(notify-send "${args[@]}" "Enough juice!" "Battery at ${capacity}% — Unplug charger"); then
        notification_id=$new_id
    else
        log "Could not show the notification"
        result=1
    fi

    if [[ "$SOUND" == on ]] && command -v paplay >/dev/null 2>&1; then
        paplay "$SOUND_FILE" 2>/dev/null
    fi

    return "$result"
}

# Checks the battery once, alerts if needed and sets delay to the seconds until the next check
check() {
    delay=$POLL_SECONDS

    if ! read_battery; then
        [[ "$battery_missing" == yes ]] || log "No battery found in $POWER_DIR, waiting for one"
        battery_missing=yes
        alerting=no
        return
    fi
    battery_missing=no

    if [[ "$charging" == yes ]] && { [[ "$alerting" == yes ]] || (( capacity >= THRESHOLD )); }; then
        [[ "$alerting" == yes ]] || log "Alerting, battery at ${capacity}%"
        alerting=yes
        send_alert
        delay=$REPEAT_SECONDS
    elif [[ "$alerting" == yes ]]; then
        log "No longer charging, battery at ${capacity}%"
        alerting=no
        notification_id=
    fi
}

usage() {
    cat <<USAGE
Usage: overjuice [--test | --version | --help]

Without options, watches the battery until stopped.
  --test     show one alert now and exit
  --version  print the version and exit

Settings: $CONFIG_FILE
USAGE
}

main() {
    case "${1:-}" in
        '') ;;
        --test) load_config; read_battery; send_alert; exit ;;
        --version) echo "$VERSION"; exit ;;
        --help|-h) usage; exit ;;
        *) usage >&2; exit 2 ;;
    esac

    load_config
    log "Overjuice $VERSION started, threshold ${THRESHOLD}%"
    while true; do
        check
        sleep "$delay"
    done
}

# Run only when executed, so the tests can load the functions
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi

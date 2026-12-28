# shellcheck shell=sh
# Compute wall-clock events in the local timezone. Store the LAST attempt, not
# the next calendar date, so a restart, missed job or timezone change is safe.
read_plan() {
    local key v
    while IFS='=' read -r key v; do
        case "$key" in
            mode) MODE=$v ;; hour) HOUR=$v ;; minute) MINUTE=$v ;;
            interval) HOURS=$v ;; weekday) DAY=$v ;; wifi) WIFI=$v ;;
        esac
    done <"$CFG/settings.conf"
}
schedule_next() {
    local base delay n target offset today noon calendar slot
    read_plan
    if [ "$MODE" = off ]; then
        echo 0
        return
    fi
    n=$(now)
    if [ ! -s "$STATE/plan" ]; then
        echo "$n"
        return
    fi
    read -r base delay <"$STATE/plan" || return 1
    case "$base:$delay" in *[!0-9:]*) return 1 ;; esac
    if [ "$base" -gt "$n" ]; then
        echo "$n"
        return
    fi
    if [ "$delay" -gt 0 ]; then
        echo $((base + delay))
        return
    fi
    if [ "$MODE" = interval ]; then
        echo $((base + 3600 * HOURS))
        return
    fi
    today=$(date -d "@$base" +%F) || return 1
    offset=0
    if [ "$MODE" = weekly ]; then offset=$(((DAY + 7 - $(date -d "@$base" +%w)) % 7)); fi
    noon=$(date -d "$today 12:00:00" +%s) || return 1
    slot=$(printf '%02d:%02d:00' "$HOUR" "$MINUTE")
    while [ "$offset" -le 8 ]; do
        calendar=$(date -d "@$((noon + offset * 86400))" +%F) || return 1
        target=$(date -d "$calendar $slot" +%s 2>/dev/null) || target=$(($(date -d "$calendar 00:00:00" +%s) + HOUR * 3600 + MINUTE * 60))
        if [ "$target" -gt "$base" ]; then
            echo "$target"
            return
        fi
        if [ "$MODE" = weekly ]; then offset=$((offset + 7)); else offset=$((offset + 1)); fi
    done
    return 1
}
schedule_due() {
    local t
    t=$(schedule_next) || return 1
    [ "$t" -gt 0 ] && [ "$(now)" -ge "$t" ]
}
schedule_record() {
    local last delay=0
    if [ "$1" != ok ]; then
        if [ -s "$STATE/plan" ]; then read -r last delay <"$STATE/plan"; fi
        case "$delay" in 900) delay=1800 ;; 1800) delay=3600 ;; 3600 | 7200) delay=7200 ;; *) delay=900 ;; esac
    fi
    write_value "$STATE/plan" "$(now) $delay"
}
schedule_reset() { schedule_record ok; }
wifi_allowed() {
    read_plan
    [ "$WIFI" = 1 ] || return 0
    [ -x /system/bin/dumpsys ] || return 1
    # Fail closed if the default network cannot be identified. A VPN alone
    # isn't proof of Wi-Fi and an associated, non-default WLAN is insufficient.
    /system/bin/dumpsys -t 5 connectivity 2>/dev/null | default_is_wifi
}
default_is_wifi() {
    # NOT_VPN is a capability of regular Wi-Fi. Check the transport field
    # itself, not an arbitrary occurrence of WIFI or VPN in the whole line.
    awk '
        /^[[:space:]]*Active default network:/ { id=$NF }
        /^[[:space:]]*NetworkAgentInfo/ && /Transports:/ {
            split($0, fields, "Transports:[[:space:]]*")
            if (fields[2] !~ /^WIFI[[:space:]]+Capabilities:/) next
            if (match(fields[1], /network\{[0-9]+\}|- [0-9]+\]/)) {
                key=substr(fields[1],RSTART,RLENGTH); gsub(/[^0-9]/,"",key); wifi[key]=1
            }
        }
        END { exit !(id ~ /^[0-9]+$/ && (id in wifi)) }'
}
stop_cron() {
    local pid
    [ -s "$STATE/cron.pid" ] || return 0
    pid=$(cat "$STATE/cron.pid")
    case "$pid" in '' | *[!0-9]* | 0 | 1) return 1 ;; esac
    [ -r "/proc/$pid/cmdline" ] || return 0
    if tr '\000' '\n' <"/proc/$pid/cmdline" | grep -Fxq "$DATA/cron" && tr '\000' '\n' <"/proc/$pid/cmdline" | grep -Fxq crond; then kill "$pid" 2>/dev/null; fi
}

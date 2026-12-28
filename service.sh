#!/system/bin/sh
MODDIR=$(cd "$(dirname "$0")" && pwd) || exit 1
. "$MODDIR/scripts/common.sh"
. "$S/scheduler.sh"
prepare || exit 1
# service.sh runs asynchronously in late_start. Keep a single process guard,
# and never leak the scheduler or updater lock into cron jobs.
exec 8>"$STATE/service.lock"
flock -n 8 || exit 0
active() { [ -e "$S/api.sh" ] && [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] && [ ! -f "$DATA/stop" ]; }
i=0
while active && [ "$(/system/bin/getprop sys.boot_completed)" != 1 ] && [ "$i" -lt 36 ]; do
    sleep 5
    i=$((i + 1))
done
active || exit 0
"$BB" sh "$S/api.sh" tick 8>&- >/dev/null 2>&1
active || exit 0
mkdir -p "$DATA/cron" || exit 1
if "$BB" --list | grep -qx crond; then
    # Fixed paths only. The heartbeat also repairs missed calendar events.
    printf 'SHELL=/system/bin/sh\n*/5 * * * * %s sh %s tick >/dev/null 2>&1\n' "$BB" "$S/api.sh" >"$DATA/cron/root" || exit 1
    chmod 600 "$DATA/cron/root"
    : >"$STATE/cron.probe"
    "$BB" crond -f -c "$DATA/cron" -L /dev/null 8>&- &
    cron=$!
    write_value "$STATE/cron.pid" "$cron"
    trap 'stop_cron; exit 0' TERM INT
    # Some builds ship crond but cannot launch its shell on Android. Check
    # a real callback, not just --list. Never run two schedulers together.
    sleep 2 8>&-
    if kill -0 "$cron" 2>/dev/null; then
        sleep 370 8>&-
        if [ -f "$STATE/cron.probe" ] || ! active; then stop_cron; fi
    fi
    wait "$cron" 2>/dev/null
    rm -f "$STATE/cron.pid" "$STATE/cron.probe"
fi
if active; then log_msg 'crond 不可用，切换五分钟休眠调度'; fi
while active; do
    sleep 300 8>&-
    active && "$BB" sh "$S/api.sh" tick 8>&- >/dev/null 2>&1
done

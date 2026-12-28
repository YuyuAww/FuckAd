#!/system/bin/sh
MODDIR=$(cd "$(dirname "$0")" && pwd) || exit 1
. "$MODDIR/scripts/common.sh"
. "$S/scheduler.sh"
[ "$DATA" = /data/adb/fuckad ] && [ -d "$STATE" ] && [ ! -L "$DATA" ] || exit 0
: >"$DATA/stop"
stop_cron
exec 9>"$STATE/update.lock"
# Don't wipe files under a running transaction. Never remove paths supplied by config.
flock -n 9 || {
    echo '同步尚未结束，已停用调度，保留数据目录'
    exit 1
}
rm -rf /data/adb/fuckad

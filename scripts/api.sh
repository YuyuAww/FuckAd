#!/system/bin/sh
# The only entry point shared by manager actions, WebUI and the scheduler.
MODDIR=$(cd "$(dirname "$0")/.." && pwd) || exit 1
. "$MODDIR/scripts/common.sh"
case "$(readlink /proc/$$/exe)" in */busybox | */busybox64) ;; *) exec "$BB" sh "$S/api.sh" "$@" ;; esac
. "$S/config.sh"
. "$S/download.sh"
. "$S/update.sh"
. "$S/status.sh"
. "$S/scheduler.sh"
op=${1:-status}
if [ "$op" != install ] && { [ -e "$MODDIR/remove" ] || [ -e "$MODDIR/disable" ] || [ -f "$DATA/stop" ]; }; then
    [ "$op" != tick ] || stop_cron
    echo '模块已停用或待卸载'
    exit 1
fi
prepare || exit 1
# Readers need not wait for a network request. All published files are snapshots.
if [ -f "$CFG/settings.conf" ]; then
    case "$op" in
        status)
            validate settings "$CFG/settings.conf" >/dev/null || exit 2
            status
            exit $?
            ;;
        get)
            if [ "$2" = log ]; then
                [ ! -f "$DATA/logs/update.log" ] || tail -n 100 "$DATA/logs/update.log"
                exit 0
            fi
            field=$(config_name "$2") || exit 2
            cat "$CFG/$field"
            exit $?
            ;;
    esac
fi
exec 9>"$STATE/update.lock"
flock -n 9 || {
    echo '另一个任务正在运行，稍后再试'
    exit 75
}
if [ "$op" = tick ] && [ -s "$CFG/settings.conf" ]; then
    # Acknowledge the first real cron callback only once per service start.
    if [ -f "$STATE/cron.probe" ]; then rm -f "$STATE/cron.probe"; fi
    validate settings "$CFG/settings.conf" >/dev/null || exit 2
    schedule_due || exit 0
fi
# Only sweep private scratch space while holding the kernel lock.
for old in "$DATA/tmp"/run.*; do [ ! -d "$old" ] || rm -rf "$old"; done
TX=$(mktemp -d "$DATA/tmp/run.XXXXXXXX") || exit 1
STAGE=$MODDIR/.fuckad-hosts.new
trap 'rm -f "$STAGE"; rm -rf "$TX"' EXIT
trap 'exit 130' INT TERM HUP
init_config || {
    echo '初始化失败，原始文件未覆盖'
    exit 1
}
case "$op" in
    init) exit 0 ;;
    install)
        rm -f "$DATA/stop"
        install_hosts
        exit $?
        ;;
    status)
        status
        exit $?
        ;;
    get)
        field=$(config_name "$2") || exit 2
        cat "$CFG/$field"
        exit $?
        ;;
    put)
        put_config "$2" "$3"
        exit $?
        ;;
    lookup)
        lookup "$2"
        exit $?
        ;;
    tick)
        schedule_due || exit 0
        op=update
        ;;
    update) case "$2" in '' | [1-9] | 1[0-9] | 2[0-4]) ;; *) exit 2 ;; esac ;;
    apply | rollback) [ -z "$2" ] || exit 2 ;;
    *)
        echo '支持 status / get / put / update / apply / rollback / lookup'
        exit 2
        ;;
esac
validate settings "$CFG/settings.conf" >/dev/null || {
    echo '定时配置不合法'
    exit 2
}
run_update "$op" "$2"
rc=$?
if [ "$rc" != 0 ]; then
    kind=failed
    [ "$rc" != 3 ] || kind=deferred
    if [ "$op" = update ] && [ -z "$2" ]; then schedule_record fail; fi
    report "$kind" "$REASON；未替换现有规则"
fi
exit "$rc"

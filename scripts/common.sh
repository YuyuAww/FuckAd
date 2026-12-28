# shellcheck shell=sh
# Called from a manager's BusyBox or a plain Android sh from WebUI.
export LC_ALL=C
umask 077
DATA=/data/adb/fuckad
LIVE=/data/adb/modules/FuckAd
VISIBLE=/system/etc/hosts
SYSTEM_CURL=/system/bin/curl
CFG=$DATA/config
STATE=$DATA/state
CACHE=$DATA/cache
BACK=$DATA/backup
S=$MODDIR/scripts
OUT=$MODDIR/system/etc/hosts
BB=$(readlink /proc/$$/exe 2>/dev/null)
case "$BB" in
    */busybox | */busybox64) ;;
    *)
        BB=''
        for path in /data/adb/ap/bin/busybox /data/adb/ksu/bin/busybox /data/adb/magisk/busybox; do
            if [ -x "$path" ]; then
                BB=$path
                break
            fi
        done
        ;;
esac
[ -n "$BB" ] || {
    echo '需要框架提供的 BusyBox' >&2
    exit 69
}
case "$BB" in
    */ap/*) FRAMEWORK=APatch ;; */ksu/*) FRAMEWORK=KernelSU ;; */magisk/*) FRAMEWORK=Magisk ;; *) FRAMEWORK=unknown ;;
esac
export ASH_STANDALONE=1
now() { date +%s; }
hash() {
    local sum
    sum=$(sha256sum "$1") || return 1
    printf '%s\n' "${sum%% *}"
}
bytes() { stat -c %s "$1"; }
lines() { awk 'END{print NR+0}' "$1"; }
write_value() {
    printf '%s\n' "$2" >"$1.new.$$" && mv -f "$1.new.$$" "$1"
}
value() { if [ -s "$1" ]; then head -n 1 "$1"; else printf '%s\n' "$2"; fi; }
log_msg() {
    local f="$DATA/logs/update.log"
    if [ -f "$f" ] && [ "$(bytes "$f")" -gt 131072 ]; then mv -f "$f" "$f.1"; fi
    printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$f"
}
prepare() {
    [ ! -L "$DATA" ] || return 1
    mkdir -p "$STATE" "$CACHE" "$BACK" "$DATA/logs" "$DATA/tmp" && chmod 700 "$DATA"
}

# shellcheck shell=sh
mount_state() {
    local id bound p
    if [ ! -r "$VISIBLE" ]; then
        echo unknown
        return
    fi
    if cmp -s "$VISIBLE" "$OUT"; then
        echo active
        return
    fi
    if [ -s "$STATE/bound" ]; then
        read -r id bound <"$STATE/bound"
        if [ "$id" = "$(boot_id)" ] && [ "$bound" = "$(hash "$VISIBLE")" ]; then
            echo pending
            return
        fi
    fi
    if [ "$MODDIR" = "$LIVE" ]; then
        for p in /data/adb/modules/*; do
            [ "$p" != "$LIVE" ] && [ -f "$p/system/etc/hosts" ] && [ ! -f "$p/disable" ] && [ ! -f "$p/remove" ] && [ ! -f "$p/skip_mount" ] || continue
            echo conflict
            return
        done
    fi
    echo missing
}
report() {
    write_value "$STATE/result" "$1"
    write_value "$STATE/message" "$2"
    log_msg "[$1] $2"
    echo "$2"
}
status() {
    local v c d k w b=0 i=0 on name url id n t rest state
    v=$(sed -n 's/^version=//p' "$MODDIR/module.prop")
    if [ -s "$STATE/counts" ]; then read -r c d k w <"$STATE/counts"; else
        c=$(awk '$1=="0.0.0.0" {n++} END {print n+0}' "$OUT")
        d=0
        k=0
        w=0
    fi
    [ ! -s "$BACK/hosts" ] || b=1
    printf 'version=%s\nframework=%s\nmount=%s\nresult=%s\nmessage=%s\n' "$v" "$FRAMEWORK" "$(mount_state)" "$(value "$STATE/result" never)" "$(value "$STATE/message" '尚未执行更新')"
    printf 'count=%s\nduplicates=%s\nskipped=%s\nallowed=%s\nbackup=%s\n' "$c" "$d" "$k" "$w" "$b"
    printf 'last_attempt=%s\nlast_success=%s\nnext=%s\n' "$(value "$STATE/attempt" 0)" "$(value "$STATE/success" 0)" "$(schedule_next)"
    while IFS='|' read -r on name url; do
        i=$((i + 1))
        n=0
        t=0
        id=$(feed_id "$url")
        state=$(value "$STATE/$id.status" none)
        if [ -s "$CACHE/$id.meta" ]; then read -r n t rest <"$CACHE/$id.meta"; fi
        [ "$on" = 1 ] || state=off
        printf 'src%d=%s,%d,%d\n' "$i" "$state" "$n" "$t"
    done <"$CFG/sources.list"
}
lookup() {
    local domain
    decode "$1" "$TX/key" && validate white "$TX/key" >"$TX/domain" && [ "$(lines "$TX/domain")" = 1 ] || {
        echo '请提供单个有效域名'
        return 2
    }
    domain=$(cat "$TX/domain")
    if grep -Fxq "0.0.0.0 $domain" "$OUT"; then echo '当前生成的规则：已拦截'; else echo '当前生成的规则：未拦截'; fi
}

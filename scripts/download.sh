# shellcheck shell=sh
# Each feed is independently cached by its exact URL. No remote text is sourced.
select_curl() {
    local c
    for c in "$SYSTEM_CURL" "$MODDIR/bin/curl"; do
        [ -x "$c" ] || continue
        if [ "$c" = "$MODDIR/bin/curl" ]; then
            [ "$(hash "$c")" = 2b3619bf811b33e2d434b8fc9af4828d7d3f18a81ffc1374d6f3666d90169388 ] || continue
        fi
        if "$c" -q --version 2>/dev/null | grep -i '^Protocols:.*https' >/dev/null; then
            CURL=$c
            return 0
        fi
    done
    return 1
}
feed_id() {
    local id
    id=$(printf %s "$1" | sha256sum) || return 1
    echo "${id%% *}"
}
fetch_feed() {
    local url="$1" id="$2" code rc n prev mapped bad digest
    ERR='下载失败'
    code=$("$CURL" -q -fsSL --globoff --proto '=https' --proto-redir '=https' --max-redirs 4 \
        --connect-timeout 10 --max-time 60 --max-filesize 12582912 -o "$TX/body" -w '%{http_code}' -- "$url" 2>/dev/null)
    rc=$?
    if [ "$rc" != 0 ] || [ "$code" != 200 ]; then
        ERR="下载失败 curl=$rc HTTP=${code:-000}"
        return 1
    fi
    ERR='空文件或内容超过 12 MiB'
    [ -s "$TX/body" ] && [ "$(bytes "$TX/body")" -le 12582912 ] || return 1
    ERR='不是有效的拦截源或只包含地址映射'
    awk -v mode=feed -v stats="$TX/numbers" -f "$S/parse.awk" "$TX/body" >"$TX/parsed" || return 1
    read -r n mapped bad <"$TX/numbers" || return 1
    [ "$n" -gt 0 ] && [ "$n" -le 500000 ] && [ "$n" -eq "$(lines "$TX/parsed")" ] || return 1
    if [ -f "$CACHE/$id.meta" ]; then
        read -r prev rest <"$CACHE/$id.meta" || return 1
        if [ "$prev" -ge 100 ] && [ $((n * 2)) -lt "$prev" ]; then
            ERR='规则条数骤减超过一半'
            return 1
        fi
    fi
    ERR='保存缓存失败'
    digest=$(hash "$TX/parsed") || return 1
    # A mismatch after interruption invalidates only this feed, never the live hosts.
    printf '%s %s %s %s %s\n' "$n" "$(now)" "$mapped" "$bad" "$digest" >"$TX/meta" &&
        mv -f "$TX/parsed" "$CACHE/$id.list" && mv -f "$TX/meta" "$CACHE/$id.meta"
}
read_cache() {
    [ -s "$CACHE/$1.list" ] && [ -s "$CACHE/$1.meta" ] || return 1
    read -r N STAMP MAP BAD DIGEST <"$CACHE/$1.meta" || return 1
    [ "$(hash "$CACHE/$1.list")" = "$DIGEST" ]
}
collect() {
    local action="$1" only="$2" i=0 on name url id wanted fresh=0 missing=0 enabled=0 total=0 sum=0 status
    CACHED=0
    SKIP=0
    REASON='无法准备工作目录'
    : >"$TX/all" || return 1
    if [ "$action" = update ]; then
        select_curl || {
            REASON='没有可运行且支持 HTTPS 的 curl'
            return 1
        }
    fi
    while IFS='|' read -r on name url; do
        i=$((i + 1))
        [ "$on" = 1 ] || continue
        enabled=$((enabled + 1))
        id=$(feed_id "$url") || return 1
        wanted=0
        status=cached
        if [ "$action" = update ] && { [ -z "$only" ] || [ "$i" = "$only" ]; }; then
            wanted=1
            if fetch_feed "$url" "$id" </dev/null; then
                fresh=$((fresh + 1))
                status=ok
            else
                log_msg "源 $i：$ERR"
                status=failed
            fi
        fi
        if ! read_cache "$id"; then
            missing=$((missing + 1))
            write_value "$STATE/$id.status" failed
            continue
        fi
        if [ "$wanted" = 1 ] && [ "$status" != ok ]; then
            CACHED=$((CACHED + 1))
            status=cached
        fi
        [ "$wanted" = 0 ] || write_value "$STATE/$id.status" "$status"
        total=$((total + N))
        sum=$((sum + $(bytes "$CACHE/$id.list")))
        SKIP=$((SKIP + MAP + BAD))
        if [ "$total" -gt 700000 ] || [ "$sum" -gt 25165824 ]; then
            REASON='合并前超过 70 万行或 24 MiB，请减少订阅'
            return 1
        fi
        cat "$CACHE/$id.list" >>"$TX/all" || return 1
    done <"$TX/sources"
    if [ "$action" = update ] && [ "$fresh" = 0 ]; then
        if [ "$enabled" = 0 ]; then REASON='未启用任何源；仅应用本地名单请使用离线应用'; else REASON='没有成功更新的源，请检查日志'; fi
        return 1
    fi
    if [ "$missing" != 0 ]; then
        REASON="$missing 个启用的源无可用缓存，需完整同步"
        return 1
    fi
    [ "$(lines "$TX/all")" -eq "$total" ] || return 1
}

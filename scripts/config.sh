# shellcheck shell=sh
config_name() {
    case "$1" in
        settings) echo settings.conf ;; sources) echo sources.list ;; white) echo whitelist.txt ;; black) echo blacklist.txt ;; *) return 2 ;;
    esac
}
validate() {
    [ -f "$2" ] && [ "$(bytes "$2")" -le 49152 ] || return 2
    case "$1" in
        settings | sources) awk -v mode="$1" -f "$S/config.awk" "$2" ;;
        white | black) awk -v mode=list -f "$S/parse.awk" "$2" ;;
        *) return 2 ;;
    esac
}
init_config() {
    local new="$TX/config" pair from to
    [ ! -d "$CFG" ] || return 0
    mkdir "$new" && cp "$MODDIR"/defaults/* "$new/" || return 1
    for pair in source.ini:sources.list whitehosts.ini:whitelist.txt blackhosts.ini:blacklist.txt; do
        from=${pair%:*}
        to=${pair#*:}
        [ -f "$LIVE/$from" ] || continue
        [ -r "$LIVE/$from" ] && cp "$LIVE/$from" "$BACK/$from.v1" || return 1
        case "$from" in
            source.ini) awk -v mode=legacy -f "$S/config.awk" "$BACK/$from.v1" >"$new/$to" || return 1 ;;
            *) awk -v mode=import -f "$S/parse.awk" "$BACK/$from.v1" >"$new/$to" || return 1 ;;
        esac
        [ "$(bytes "$new/$to")" -le 49152 ] || return 1
        log_msg "已导入 $from，原始文件保存在 backup 中；仅支持 HTTPS 与拦截规则"
    done
    if [ -f "$BACK/source.ini.v1" ]; then
        awk 'FILENAME==ARGV[1]{a[$0]=1;next} $0 in a' "$new/whitelist.txt" "$new/blacklist.txt" >"$BACK/conflicts.txt" || return 1
        log_msg "迁移名单冲突 $(lines "$BACK/conflicts.txt") 条，白名单优先；已停用已知纯 IP 映射源"
    fi
    chmod 600 "$new"/* && mv "$new" "$CFG"
}
decode() {
    case "$1" in
        -)
            : >"$2"
            return
            ;;
        '' | *[!A-Za-z0-9+/=]*) return 2 ;;
    esac
    [ "${#1}" -le 65536 ] || return 2
    printf %s "$1" | base64 -d >"$2" 2>/dev/null || return 2
    [ "$(base64 <"$2" | tr -d '\n')" = "$1" ] || return 2
    tr -d '\000' <"$2" >"$2.check" && cmp -s "$2" "$2.check"
}
put_config() {
    local name
    name=$(config_name "$1") || return 2
    decode "$2" "$TX/input" && validate "$1" "$TX/input" >"$TX/valid" || {
        echo '内容不合法或超出 48 KiB，未修改'
        return 2
    }
    mv -f "$TX/valid" "$CFG/$name" || return 1
    if [ "$1" = settings ]; then schedule_reset || return 1; fi
    if [ "$1" = sources ]; then
        # Only prune orphaned cache entries after a successful source-list commit.
        local file id url on title
        : >"$TX/keep" || return 1
        while IFS='|' read -r on title url; do
            feed_id "$url" >>"$TX/keep" || return 1
        done <"$CFG/$name"
        for file in "$CACHE"/*.meta; do
            [ -f "$file" ] || continue
            id=${file##*/}
            id=${id%.meta}
            case "$id" in '' | *[!a-f0-9]*) continue ;; esac
            if [ "${#id}" = 64 ] && ! grep -Fxq "$id" "$TX/keep"; then
                rm -f "$file" "$CACHE/$id.list" "$STATE/$id.status"
            fi
        done
    fi
    log_msg "已保存 $name"
    echo '配置已保存'
}

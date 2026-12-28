# shellcheck shell=sh
# Keep all writes in the module or its private state. Never edit /system.
check_hosts() {
    [ -s "$1" ] && awk '
        NR==1 { if($0!="127.0.0.1 localhost") exit 2; next }
        NR==2 { if($0!="::1 localhost") exit 2; next }
        NF!=2 || $2 !~ /^[a-z0-9.-]+$/ {exit 2}
        NR%2 { if($1!="0.0.0.0") exit 2; domain=$2; next }
        $1!="::" || $2!=domain {exit 2}
        END { if (NR<2 || NR%2) exit 2 }
    ' "$1"
}
merge_lists() {
    local expected
    REASON='自定义名单不合法'
    validate white "$CFG/whitelist.txt" >"$TX/white" && validate black "$CFG/blacklist.txt" >"$TX/black" || return 1
    REASON='合并或校验失败，请检查剩余空间'
    cat "$TX/black" >>"$TX/all" && sort "$TX/all" >"$TX/sorted" &&
        cmp_size "$TX/all" "$TX/sorted" || return 1
    awk -v allow="$TX/white" -v stats="$TX/stats" -f "$S/merge.awk" "$TX/sorted" >"$TX/candidate" || return 1
    read -r COUNT DUP ALLOW <"$TX/stats" || return 1
    expected=$((COUNT + DUP + ALLOW))
    [ "$expected" -eq "$(lines "$TX/sorted")" ] && [ "$((2 + COUNT * 2))" -eq "$(lines "$TX/candidate")" ] && check_hosts "$TX/candidate"
}
cmp_size() { [ "$(bytes "$1")" = "$(bytes "$2")" ]; }
boot_id() { cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo unknown; }
copy_checked() { cp -f "$1" "$2" && cmp -s "$1" "$2"; }
stage_hosts() {
    [ ! -L "$OUT" ] && [ -f "$OUT" ] && [ ! -L "$STAGE" ] || return 1
    [ "$(stat -c %d "$MODDIR")" = "$(stat -c %d "$OUT")" ] || return 1
    copy_checked "$1" "$STAGE" && chmod 0644 "$STAGE" || return 1
    # A renamed file keeps its old label. Don't silently install a root-only context.
    if [ "$MODDIR" = "$LIVE" ] && [ -e /sys/fs/selinux/enforce ]; then
        chcon u:object_r:system_file:s0 "$STAGE" || return 1
    fi
}
commit_hosts() {
    local before next
    REASON='候选文件无效或无法安全保存，检查权限与可用空间'
    check_hosts "$TX/candidate" || return 1
    next=$(hash "$TX/candidate") || return 1
    before=$(hash "$OUT") || return 1
    if [ "$next" != "$before" ]; then
        stage_hosts "$TX/candidate" || return 1
        if check_hosts "$OUT"; then
            copy_checked "$OUT" "$TX/prev" && mv -f "$TX/prev" "$BACK/hosts" || return 1
        fi
        if cmp -s "$OUT" "$VISIBLE"; then
            write_value "$STATE/bound" "$(boot_id) $before" || return 1
        fi
        # A complete replacement on the same filesystem is the commit point.
        # Persist a mirror for a subsequent module upgrade, but only after commit.
        mv -f "$STAGE" "$OUT" || return 1
    fi
    if ! copy_checked "$OUT" "$TX/saved" || ! mv -f "$TX/saved" "$STATE/current.hosts"; then
        log_msg '新文件已提交，但升级镜像备份失败'
    fi
    write_value "$STATE/counts" "$COUNT $DUP $SKIP $ALLOW" || log_msg '写入统计失败'
    return 0
}
install_hosts() {
    if [ -f "$LIVE/system/etc/hosts" ] && check_hosts "$LIVE/system/etc/hosts"; then
        copy_checked "$LIVE/system/etc/hosts" "$TX/install" || return 1
    elif check_hosts "$STATE/current.hosts"; then
        copy_checked "$STATE/current.hosts" "$TX/install" || return 1
    elif [ -f "$LIVE/source.ini" ] && [ -s "$LIVE/system/etc/hosts" ]; then
        # Never carry arbitrary IP mappings across an upgrade.
        if awk -v mode=feed -f "$S/parse.awk" "$LIVE/system/etc/hosts" >"$TX/all"; then
            merge_lists && mv "$TX/candidate" "$TX/install" || return 1
        else
            log_msg '旧 hosts 不是可用的拦截文件，保留包内基础规则'
            return 0
        fi
    else return 0; fi
    check_hosts "$TX/install" && stage_hosts "$TX/install" && mv -f "$STAGE" "$OUT"
}
run_update() {
    local op="$1" index="$2" kind=ok msg outcome=ok
    REASON='配置读取失败'
    CACHED=0
    SKIP=0
    if [ "$op" = rollback ]; then
        REASON='没有完整的上一版备份'
        check_hosts "$BACK/hosts" && copy_checked "$BACK/hosts" "$TX/candidate" || return 1
        COUNT=$((($(lines "$TX/candidate") - 2) / 2))
        DUP=0
        ALLOW=0
        kind=rollback
    else
        validate sources "$CFG/sources.list" >"$TX/sources" || return 1
        if [ "$op" = update ]; then
            write_value "$STATE/attempt" "$(now)" || return 1
            if ! wifi_allowed; then
                REASON='仅 Wi-Fi：无法确认默认网络为 Wi-Fi，已延后'
                return 3
            fi
        else kind=local; fi
        collect "$op" "$index" && merge_lists || return 1
        if [ "$CACHED" -gt 0 ]; then
            kind=partial
            outcome=fail
        fi
    fi
    commit_hosts || return 1
    if [ "$op" = update ] && [ -z "$index" ]; then
        schedule_record "$outcome"
        [ "$kind" != ok ] || write_value "$STATE/success" "$(now)"
    fi
    case "$(mount_state)" in
        active) msg='系统视图已匹配' ;; pending) msg='已生成，待重启复核' ;;
        conflict) msg='检测到其他 hosts 模块，请检查冲突' ;; *) msg='未确认挂载，请检查框架及元模块' ;;
    esac
    [ "$CACHED" -eq 0 ] || msg="$CACHED 个源使用缓存；$msg"
    report "$kind" "$COUNT 个域名；$msg"
    return 0
}

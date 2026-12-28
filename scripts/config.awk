# Strict, non-executable configuration. Output canonical text, never shell fragments.
function validurl(s,    host) {
    if (length(s)>2048 || s !~ /^https:\/\/[A-Za-z0-9.-]+(:[0-9]+)?(\/[^[:space:]]*)?$/ || s ~ /[[:cntrl:]|\\]/) return 0
    host=substr(s,9); sub(/[:\/].*$/, "", host)
    return host ~ /[.]/ && host !~ /[.][.]|^[.]|[.]$/
}
function source(on,name,url) {
    if (!validurl(url) || on !~ /^[01]$/ || !length(name) || length(name)>120 || name ~ /[[:cntrl:]|]/ || seen[url]++ || n>=24) {bad++; return}
    n++; print on "|" name "|" url
}
BEGIN { FS="[|]" }
{
    sub(/\r$/, ""); sub(/^[ \t]+/, ""); sub(/[ \t]+$/, "")
    if ($0=="" || $0 ~ /^#/) next
    if (mode=="legacy") {
        off=($0 ~ /^https:\/\/raw[.]githubusercontent[.]com\/maxiaof\/github-hosts\//)
        source(off?0:1,off?"GitHub IP 映射（已停用）":"迁移源 " (n+1),$0); next
    }
    if (mode=="sources") {
        if (NF!=3) bad++; else source($1,$2,$3)
        next
    }
    if (split($0,p,"=")!=2 || p[1] !~ /^(mode|hour|minute|interval|weekday|wifi)$/ || p[1] in cfg) {bad++;next}
    cfg[p[1]]=p[2]
}
END {
    if (mode=="settings") {
        if (cfg["mode"] !~ /^(off|weekly|daily|interval)$/ || cfg["hour"] !~ /^([0-9]|1[0-9]|2[0-3])$/ || cfg["minute"] !~ /^([0-9]|[1-5][0-9])$/ || cfg["interval"] !~ /^(6|12|24)$/ || cfg["weekday"] !~ /^[0-6]$/ || cfg["wifi"] !~ /^[01]$/) exit 2
        print "mode=" cfg["mode"]; print "hour=" cfg["hour"]; print "minute=" cfg["minute"]
        print "weekday=" cfg["weekday"]; print "interval=" cfg["interval"]; print "wifi=" cfg["wifi"]
    }
    if (bad && mode!="legacy") exit 2
    if (mode=="legacy" && bad) print "迁移时跳过 " bad " 条无效、重复或超限的旧订阅；原文件已备份" > "/dev/stderr"
}

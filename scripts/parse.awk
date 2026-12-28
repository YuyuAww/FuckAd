# mode=feed accepts blocking Hosts records and bare domains only.
# mode=list is strict; import is deliberately tolerant of obsolete 1.x lines.
function valid(x,    labels,n,i) {
    if (length(x)>253 || x !~ /^[a-z0-9.-]+$/ || x ~ /^[0-9.]+$/ || x ~ /(^|\.)localhost$/) return 0
    n=split(x,labels,"[.]")
    if (n<2 || labels[n] ~ /^[0-9]+$/) return 0
    for (i=1;i<=n;i++) if (!length(labels[i]) || length(labels[i])>63 || labels[i] ~ /^-|-$/) return 0
    return 1
}
function emit(x) {
    x=tolower(x); sub(/[.]$/,"",x)
    if (!valid(x)) { invalid++; return }
    print x; good++
}
NR==1 { sub(/^\357\273\277/, "") }
{
    sub(/\r$/, ""); sub(/[ \t]*#.*/, ""); sub(/^[ \t]+/, ""); sub(/[ \t]+$/, "")
    if (!$0 || $0 ~ /^!/) next
    if (length($0)>4096 || tolower($0) ~ /^<(html|head|body|!doctype|script)/) { fatal=1; exit 2 }
    if (NF==1) { emit($1); next }
    if (mode!="feed") { invalid++; next }
    if ($1=="0.0.0.0" || $1=="127.0.0.1" || $1=="::" || $1=="::1") {
        for(i=2;i<=NF;i++) emit($i)
    } else if ($1 ~ /^[0-9.]+$/ || index($1,":")) mapped++
    else invalid++
}
END {
    if (stats!="") { print good+0, mapped+0, invalid+0 > stats; close(stats) }
    if (fatal || (mode=="list" && invalid) || (mode=="feed" && (!good || invalid>good*3+20))) exit 2
}

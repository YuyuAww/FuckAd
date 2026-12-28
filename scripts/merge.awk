# Input must be sorted, including the local blocklist. Only the allowlist stays in memory.
BEGIN {
    while ((r=(getline entry < allow))>0) white[entry]=1
    close(allow); if (r<0) exit 2
    print "127.0.0.1 localhost"; print "::1 localhost"
}
$0==last { duplicates++; next }
{
    last=$0
    if ($0 in white) { allowed++; next }
    print "0.0.0.0 " $0; print ":: " $0; count++
}
END { print count+0, duplicates+0, allowed+0 > stats; close(stats) }

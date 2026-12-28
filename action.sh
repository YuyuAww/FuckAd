#!/system/bin/sh
MODDIR=$(cd "$(dirname "$0")" && pwd) || exit 1
exec sh "$MODDIR/scripts/api.sh" update

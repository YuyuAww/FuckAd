#!/bin/sh
# Run from any checkout (including an unpacked source archive). No device access.
set -eu
cd "$(dirname "$0")/.."
for f in ./*.sh scripts/*.sh tools/*.sh; do busybox ash -n "$f"; done
for f in webroot/*.js; do node --check "$f"; done
node tests/bridge.js
python3 tests/run.py
python3 tools/build.py
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
version=$(sed -n 's/^version=//p' module.prop)
name=FuckAd-$version.zip
(cd dist && sha256sum -c "$name.sha256")
cp "dist/$name" "$stage/first.zip"
python3 tools/build.py --tag "v$version"
cmp "$stage/first.zip" "dist/$name"
unzip -q "dist/$name" -d "$stage/pkg"
(cd "$stage/pkg" && sha256sum -c "$OLDPWD/dist/MANIFEST.sha256" >/dev/null && test -x bin/curl && test -x action.sh)
echo "REPRODUCE_OK $(wc -l <dist/MANIFEST.sha256) files matched"

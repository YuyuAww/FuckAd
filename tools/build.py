#!/usr/bin/env python3
"""Build only the audited runtime files, without mutating OTA metadata on main."""

import argparse
import hashlib
import json
import os
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
REPO = "YuyuAww/FuckAd"
FILES = """module.prop customize.sh action.sh service.sh uninstall.sh system/etc/hosts
bin/curl bin/NOTICE.txt LICENSE README.md scripts/api.sh scripts/common.sh scripts/config.sh
scripts/config.awk scripts/parse.awk scripts/merge.awk scripts/download.sh scripts/update.sh
scripts/status.sh scripts/scheduler.sh defaults/settings.conf defaults/sources.list
defaults/whitelist.txt defaults/blacklist.txt webroot/index.html webroot/bridge.js
webroot/app.js webroot/style.css""".split()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def require(ok, msg):
    if not ok:
        raise SystemExit(msg)


def build(tag):
    props = dict(
        line.split("=", 1)
        for line in (ROOT / "module.prop").read_text().splitlines()
        if "=" in line
    )
    ver = props["version"]
    require(
        props["id"] == "FuckAd" and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", ver),
        "bad module identity/version",
    )
    require(tag is None or tag == "v" + ver, "tag and module.prop disagree")
    major, minor, patch = map(int, ver.split("."))
    code = major * 1000000 + minor * 1000 + patch
    require(
        minor < 1000 and patch < 1000 and code == int(props["versionCode"]),
        "invalid versionCode",
    )
    require(f"## v{ver}\n" in (ROOT / "CHANGELOG.md").read_text(), "missing changelog")
    require(not DIST.is_symlink(), "dist cannot be a symlink")
    DIST.mkdir(exist_ok=True)
    name = f"FuckAd-{ver}.zip"
    entries = {}
    for rel in sorted(FILES):
        p = ROOT / rel
        require(
            p.resolve() == p and p.is_file() and p.stat().st_size,
            f"missing or unsafe input: {rel}",
        )
        content = p.read_bytes()
        if rel == "bin/curl":
            require(
                sha(content)
                == "2b3619bf811b33e2d434b8fc9af4828d7d3f18a81ffc1374d6f3666d90169388",
                "unexpected bundled curl",
            )
        elif b"\r" in content:
            raise SystemExit(f"not LF: {rel}")
        entries[rel] = content
    tmp = DIST / (name + ".partial")
    require(not tmp.is_symlink(), "bad temporary path")
    with zipfile.ZipFile(tmp, "w") as z:
        for rel, data in entries.items():
            info = zipfile.ZipInfo(rel, date_time=(2020, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = (
                0o100755 if rel.endswith(".sh") or rel == "bin/curl" else 0o100644
            ) << 16
            z.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(tmp) as z:
        require(
            z.namelist() == sorted(FILES) and z.testzip() is None,
            "zip validation failed",
        )
        for k, v in entries.items():
            require(z.read(k) == v, "mismatch: " + k)
    os.replace(tmp, DIST / name)
    digest = sha((DIST / name).read_bytes())
    ota = dict(
        version=ver,
        versionCode=code,
        zipUrl=f"https://github.com/{REPO}/releases/download/v{ver}/{name}",
        changelog=f"https://raw.githubusercontent.com/{REPO}/v{ver}/CHANGELOG.md",
    )
    outputs = {
        name + ".sha256": f"{digest}  {name}\n",
        "update.json": json.dumps(ota, indent=2) + "\n",
        "MANIFEST.sha256": "".join(f"{sha(v)}  {k}\n" for k, v in entries.items()),
    }
    for k, text in outputs.items():
        require(not (DIST / k).is_symlink(), "unsafe output")
        (DIST / k).write_text(text, encoding="utf8")
    print(f"{name} · {len(entries)} files · {digest}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag")
    build(parser.parse_args().tag)

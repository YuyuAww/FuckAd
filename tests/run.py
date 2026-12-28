"""Offline regression suite. All writable paths live in a private temporary copy."""

import base64
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BB = shutil.which("busybox")
assert BB, "install busybox first"
A = "1|A|https://feed.example/a"
B = "1|B|https://feed.example/b"


def enc(s):
    return base64.b64encode(s.encode()).decode() or "-"


def fields(s):
    return dict(x.split("=", 1) for x in s.splitlines() if "=" in x)


class Module(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.m = self.root / "module"
        self.data = self.root / "data"
        self.sys = self.root / "visible"
        self.old = self.root / "old"
        self.old.mkdir()
        self.out = self.m / "system/etc/hosts"
        self.data.mkdir()
        for d in ("scripts", "defaults", "system"):
            shutil.copytree(ROOT / d, self.m / d)
        shutil.copy(ROOT / "module.prop", self.m)
        self.cli = self.m / "scripts/api.sh"
        self.env = dict(os.environ, TZ="UTC")
        self.bin = self.root / "tools"
        self.bin.mkdir()
        for a in subprocess.check_output([BB, "--list"], text=True).split():
            if "/" not in a and a not in ("curl", "chcon", "busybox"):
                (self.bin / a).symlink_to(BB)
        (self.bin / "busybox").symlink_to(BB)
        self.env.update(PATH=str(self.bin) + ":/usr/bin:/bin", FIX=str(self.root))
        self.curl = self.bin / "curl"
        self.curl.write_text("""#!/bin/sh
case " $* " in *' --version '*) echo 'Protocols: https'; exit;; esac
while [ "$#" -gt 0 ]; do case "$1" in -o|--output) shift; dst=$1;; https://*) src=${1##*/};; esac; shift; done
[ -n "$dst" ] && [ -n "$src" ] || exit 2
[ ! -f "$FIX/slow" ] || sleep 2
[ -f "$FIX/$src" ] || exit 28
cat "$FIX/$src" > "$dst" || exit 23
[ ! -f "$FIX/$src.broken" ] || exit 18
printf 200
""")
        self.curl.chmod(0o755)
        # Patch a copy, never ship test overrides or accept paths from WebUI.
        common = self.m / "scripts/common.sh"
        body = common.read_text()
        for key, val in dict(
            DATA=self.data, VISIBLE=self.sys, LIVE=self.old, SYSTEM_CURL=self.curl
        ).items():
            import re

            body, n = re.subn(
                "^" + key + "=.*$", key + "=" + str(val), body, flags=re.M
            )
            self.assertEqual(n, 1, key)
        common.write_text(body)
        self.sample("a", "one.example\ntwo.example\n")
        self.sample("b", "more.example\n")

    def sample(self, key, text):
        (self.root / key).write_text(text)

    def cmd(self, *args, fail=False):
        p = subprocess.run(
            [BB, "sh", str(self.cli), *args],
            env=self.env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=18,
        )
        self.assertEqual(p.returncode != 0, fail, (args[:2], p.stdout, p.stderr))
        return p.stdout

    def put(self, k, s, fail=False):
        return self.cmd("put", k, enc(s), fail=fail)

    def stat(self):
        return fields(self.cmd("status"))

    def setup_rules(self, s=A):
        self.cmd("init")
        self.put("sources", s)
        self.put("white", "")
        self.put("black", "")

    def test_all_failed_keeps_previous(self):
        self.setup_rules()
        self.cmd("update")
        before = self.out.read_bytes()
        (self.root / "a").unlink()
        self.cmd("update", fail=True)
        self.assertEqual(self.out.read_bytes(), before)
        self.assertEqual(self.stat()["result"], "failed")
        self.assertNotIn("feed.example", self.cmd("get", "log"))

    def test_lists_and_parser(self):
        self.setup_rules()
        self.sample(
            "a",
            "\ufeff0.0.0.0 Foo.example. z.example # x\r\n:: Foo.EXAMPLE\n::1 ipv6.example\n127.0.0.1 accounts.google.com\n0.0.0.0 dl.google.com.example\n192.0.2.1 map.example\n::1 localhost\n1.2.3.4\nplain.example",
        )
        self.put("white", "dl.google.com\r\naccounts.google.com")
        self.put("black", "foo.example\naccounts.google.com\nadx.coolapk.com")
        self.cmd("update")
        rows = self.out.read_text().splitlines()
        self.assertEqual(rows[:2], ["127.0.0.1 localhost", "::1 localhost"])
        expected = {
            "foo.example",
            "z.example",
            "ipv6.example",
            "dl.google.com.example",
            "plain.example",
            "adx.coolapk.com",
        }
        self.assertEqual(
            sorted(rows[2:]),
            sorted(ip + " " + x for ip in ["0.0.0.0", "::"] for x in expected),
        )
        self.assertEqual(int(self.stat()["count"]), len(expected))
        self.assertGreaterEqual(int(self.stat()["duplicates"]), 2)

    def test_invalid_and_interrupted(self):
        self.setup_rules()
        self.cmd("update")
        old = self.out.read_bytes()
        for s in (
            "",
            "<html>\nabc.example\n</html>",
            "192.0.2.1 abc.example",
            "! bad",
            "0.0.0.0 1.2.3.4",
        ):
            self.sample("a", s)
            self.cmd("update", fail=True)
            self.assertEqual(old, self.out.read_bytes())
        self.sample("a", "other.example\n")
        self.sample("a.broken", "")
        self.cmd("update", fail=True)
        self.assertEqual(old, self.out.read_bytes())

    def test_cache(self):
        self.setup_rules(A + "\n" + B)
        self.cmd("update")
        (self.root / "b").unlink()
        self.sample("a", "new.example\n")
        self.cmd("update")
        self.assertEqual(self.stat()["result"], "partial")
        self.assertIn("more.example", self.out.read_text())
        self.put("sources", A + "\n1|missing|https://feed.example/missing")
        old = self.out.read_bytes()
        self.cmd("update", fail=True)
        self.assertEqual(old, self.out.read_bytes())
        self.put("sources", A)
        self.cmd("apply")
        self.assertNotIn("more.example", self.out.read_text())

    def test_rollback_bind_and_nochange(self):
        self.setup_rules()
        self.cmd("update")
        initial = self.out.read_bytes()
        os.link(self.out, self.sys)
        self.assertEqual(self.stat()["mount"], "active")
        ino = self.out.stat().st_ino
        self.cmd("update")
        self.assertEqual(self.out.stat().st_ino, ino)
        self.sample("a", "changed.example")
        self.cmd("update")
        self.assertEqual(self.sys.read_bytes(), initial)
        self.assertEqual(self.stat()["mount"], "pending")
        self.cmd("rollback")
        self.assertEqual(self.out.read_bytes(), initial)

    def test_config(self):
        self.cmd("init")
        self.assertEqual(
            sum(x.startswith("1|") for x in self.cmd("get", "sources").splitlines()), 1
        )
        for k, v in [
            ("sources", "1|x|http://a.test/path"),
            ("sources", A + "\n" + A),
            ("settings", "mode=$(whoami)"),
            ("white", "invalid name"),
            ("black", "1.2.3.4"),
        ]:
            before = self.cmd("get", k)
            self.put(k, v, True)
            self.assertEqual(before, self.cmd("get", k))
        self.cmd("get", "../module.prop", fail=True)
        self.cmd("put", "white", "!!bad!!", fail=True)
        self.put("sources", "")
        self.put("black", "offline.example")
        self.cmd("update", fail=True)
        self.cmd("apply")
        self.assertIn("offline.example", self.out.read_text())

    def test_migration(self):
        (self.old / "source.ini").write_text(
            "https://feed.example/a\nhttps://raw.githubusercontent.com/maxiaof/github-hosts/master/hosts"
        )
        (self.old / "whitehosts.ini").write_text("login.example")
        (self.old / "blackhosts.ini").write_text("ad.example")
        self.cmd("install")
        self.assertTrue(self.cmd("get", "sources").splitlines()[1].startswith("0|"))
        self.assertEqual(self.cmd("get", "white").strip(), "login.example")
        self.put("black", "local.example")
        self.cmd("install")
        self.assertEqual(self.cmd("get", "black").strip(), "local.example")

    def test_shrink(self):
        self.setup_rules()
        self.sample("a", "".join("ad%d.example\n" % i for i in range(1400)))
        self.cmd("update")
        before = self.out.read_bytes()
        self.sample("a", "short.example\n")
        self.cmd("update", fail=True)
        self.assertEqual(self.out.read_bytes(), before)

    def test_concurrent(self):
        self.setup_rules()
        self.sample("slow", "")
        p = subprocess.Popen(
            [BB, "sh", str(self.cli), "update"],
            env=self.env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        try:
            time.sleep(0.4)
            self.cmd("update", fail=True)
        finally:
            out, err = p.communicate(timeout=16)
        self.assertEqual(p.returncode, 0, (out, err))

    def test_tick(self):
        self.setup_rules()
        self.cmd("tick")
        s = self.stat()
        self.assertEqual(s["result"], "ok")
        self.assertGreater(int(s["next"]), int(time.time()))
        self.sample("a", "unexpected.example")
        self.cmd("tick")
        self.assertNotIn("unexpected.example", self.out.read_text())
        self.put(
            "settings", self.cmd("get", "settings").replace("mode=weekly", "mode=off")
        )
        self.assertEqual(self.stat()["next"], "0")
        self.put("settings", self.cmd("get", "settings").replace("wifi=0", "wifi=1"))
        self.cmd("update", fail=True)
        self.assertEqual(self.stat()["result"], "deferred")

    def test_schedule_boundaries(self):
        import datetime

        self.setup_rules()
        settings = self.cmd("get", "settings")

        def epoch(s):
            return int(datetime.datetime.fromisoformat(s + "+00:00").timestamp())

        def at(now, *commands):
            code = (
                'MODDIR=$1; . "$MODDIR/scripts/common.sh"; . "$S/scheduler.sh"; now() { echo '
                + str(epoch(now))
                + "; }; "
                + "; ".join(commands)
            )
            return subprocess.check_output(
                [BB, "sh", "-c", code, "qa", str(self.m)], env=self.env, text=True
            ).strip()

        self.assertEqual(
            int(at("2026-03-22T12:29", "schedule_record ok", "schedule_next")),
            epoch("2026-03-22T12:30"),
        )
        self.assertEqual(
            int(at("2026-03-22T12:30", "schedule_record ok", "schedule_next")),
            epoch("2026-03-29T12:30"),
        )
        self.assertEqual(at("2026-04-10T18:01", "schedule_due && echo due"), "due")
        self.put("settings", settings.replace("weekly", "daily"))
        self.assertEqual(
            int(at("2026-03-22T13:00", "schedule_record ok", "schedule_next")),
            epoch("2026-03-23T12:30"),
        )
        self.put(
            "settings",
            settings.replace("weekly", "interval").replace("interval=24", "interval=6"),
        )
        self.assertEqual(
            int(at("2026-03-22T13:00", "schedule_record ok", "schedule_next")),
            epoch("2026-03-22T19:00"),
        )
        for minutes in (15, 30, 60, 120, 120):
            self.assertEqual(
                int(at("2026-03-22T13:00", "schedule_record fail", "schedule_next")),
                epoch("2026-03-22T13:00") + 60 * minutes,
            )

    def test_single_source_and_integrity(self):
        self.setup_rules(A + "\n" + B)
        self.cmd("update")
        self.sample("a", "changed.example")
        self.sample("b", "other.example")
        self.cmd("update", "1")
        rules = self.out.read_text()
        self.assertIn("changed.example", rules)
        self.assertIn("more.example", rules)
        f = next((self.data / "cache").glob("*.list"))
        f.write_text("damaged.example\n")
        self.cmd("apply", fail=True)
        self.assertEqual(self.out.read_text(), rules)

    def test_preserve_if_commit_fails(self):
        self.setup_rules()
        self.cmd("update")
        before = self.out.read_bytes()
        self.sample("a", "changed.example")
        source = self.m / "scripts/update.sh"
        text = source.read_text()
        self.assertIn("stage_hosts() {", text)
        source.write_text(
            text.replace("stage_hosts() {", "stage_hosts() {\n    return 1")
        )
        self.cmd("update", fail=True)
        self.assertEqual(before, self.out.read_bytes())
        self.assertEqual(self.stat()["result"], "failed")

    def test_blocked_and_upgrade(self):
        self.setup_rules()
        self.cmd("update")
        before = self.out.read_bytes()
        self.out.write_bytes((ROOT / "system/etc/hosts").read_bytes())
        self.cmd("install")
        self.assertEqual(before, self.out.read_bytes())
        (self.m / "disable").touch()
        self.cmd("tick", fail=True)
        self.assertEqual(before, self.out.read_bytes())

    def test_migrate_old_hosts(self):
        (self.old / "source.ini").write_text("https://feed.example/a")
        (self.old / "system/etc").mkdir(parents=True)
        (self.old / "system/etc/hosts").write_text(
            "192.0.2.10 public.example\n127.0.0.1 old.example\n"
        )
        self.cmd("install")
        text = self.out.read_text()
        self.assertIn("old.example", text)
        self.assertNotIn("public.example", text)

    def test_default_transport(self):
        wifi = "  NetworkAgentInfo{network{121} nc{[ Transports: WIFI Capabilities: INTERNET&NOT_VPN ]}}\n"
        for network, rows, accepted in [
            ("121", wifi, True),
            ("12", wifi, False),
            ("none", wifi, False),
            ("121", wifi.replace("WIFI", "WIFI|VPN"), False),
            (
                "121",
                wifi.replace("WIFI", "CELLULAR")
                + "  NetworkAgentInfo{network{122} Transports: WIFI Capabilities: INTERNET}\n",
                False,
            ),
            ("121", wifi.replace("network{121}", "[WIFI - 121]"), True),
            ("121", "unknown format\n", False),
        ]:
            with self.subTest(network=network, rows=rows):
                p = subprocess.run(
                    [
                        BB,
                        "sh",
                        "-c",
                        '. "$1/scripts/scheduler.sh"; default_is_wifi',
                        "qa",
                        str(self.m),
                    ],
                    env=self.env,
                    text=True,
                    input=f"Active default network: {network}\n" + rows,
                )
                self.assertEqual(p.returncode, 0 if accepted else 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)

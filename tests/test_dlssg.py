#!/usr/bin/env python3
"""Lightweight tests for dlssg and dlssg-manage."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import tempfile
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DLSSG_BIN = os.path.join(REPO_ROOT, "dlssg")
MANAGE_BIN = os.path.join(REPO_ROOT, "dlssg-manage")


def load_manage_module():
    loader = importlib.machinery.SourceFileLoader("dlssg_manage", MANAGE_BIN)
    spec = importlib.util.spec_from_loader(loader.name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class TestDlssgManage(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.data_home = os.path.join(self.tmp.name, "xdg_data")
        self.data_dir = os.path.join(self.data_home, "dlssg-sm86-proton")
        os.makedirs(os.path.join(self.data_dir, "dlssg_sm86"))
        for fname in ("nvcuda.dll", "nvapi64.dll", "dbghelp.dll", "dlssg_sm86.ini"):
            with open(os.path.join(self.data_dir, fname), "w") as f:
                f.write(f"mock-{fname}")
        self.game_dir = os.path.join(self.tmp.name, "MyGame")
        os.makedirs(self.game_dir)
        self.env = os.environ.copy()
        self.env["XDG_DATA_HOME"] = self.data_home
        self.env["NO_COLOR"] = "1"

    def tearDown(self):
        self.tmp.cleanup()

    def run_manage(self, *args):
        return subprocess.run(
            ["python3", MANAGE_BIN, *args],
            env=self.env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )

    def test_link_status_unlink_yes(self):
        res = self.run_manage("link", "--yes", self.game_dir)
        self.assertEqual(res.returncode, 0, res.stderr)
        for item in ("dbghelp.dll", "dlssg_sm86.ini", "dlssg_sm86"):
            self.assertTrue(os.path.islink(os.path.join(self.game_dir, item)))

        status = self.run_manage("status")
        self.assertEqual(status.returncode, 0, status.stderr)
        self.assertIn("ok", status.stdout)

        unlink = self.run_manage("unlink", "--yes", self.game_dir)
        self.assertEqual(unlink.returncode, 0, unlink.stderr)
        for item in ("dbghelp.dll", "dlssg_sm86.ini", "dlssg_sm86"):
            self.assertFalse(os.path.exists(os.path.join(self.game_dir, item)))

    def test_link_copy_ini_and_status(self):
        res = self.run_manage("link", "--copy-ini", "--yes", self.game_dir)
        self.assertEqual(res.returncode, 0, res.stderr)
        ini_path = os.path.join(self.game_dir, "dlssg_sm86.ini")
        self.assertTrue(os.path.isfile(ini_path))
        self.assertFalse(os.path.islink(ini_path))

        status = self.run_manage("status")
        self.assertIn("copied ini", status.stdout)

    def test_prune_removes_stale_entry(self):
        linked_json = os.path.join(self.data_dir, "linked.json")
        with open(linked_json, "w") as f:
            json.dump([{"name": "Gone", "dir": os.path.join(self.tmp.name, "missing")}], f)
        res = self.run_manage("prune")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("pruned 1 missing entry", res.stdout)
        with open(linked_json) as f:
            self.assertEqual(json.load(f), [])

    def test_find_exes_ranking_and_list_games(self):
        mod = load_manage_module()
        lib = os.path.join(self.tmp.name, "steamlib")
        game_a = os.path.join(lib, "steamapps/common/GameA")
        game_b = os.path.join(lib, "steamapps/common/GameB")
        win64 = os.path.join(game_a, "Binaries/Win64")
        os.makedirs(win64)
        os.makedirs(game_b)
        with open(os.path.join(win64, "nvngx_dlssg.dll"), "w") as f:
            f.write("dll")
        shipping = os.path.join(win64, "GameA-Win64-Shipping.exe")
        crash = os.path.join(win64, "CrashReportClient.exe")
        with open(shipping, "w") as f:
            f.write("x" * 1024)
        with open(crash, "w") as f:
            f.write("x" * 1024)
        for appid, name, inst in ((100, "GameA", "GameA"), (200, "GameB", "GameB")):
            with open(os.path.join(lib, f"steamapps/appmanifest_{appid}.acf"), "w") as f:
                f.write(f'"name" "{name}"\n"installdir" "{inst}"\n')

        ranked = mod.find_exes(game_a)
        self.assertEqual(ranked, [shipping])
        self.assertEqual(len(mod.list_games([lib], require_dlssg=True)), 1)
        self.assertEqual(len(mod.list_games([lib], require_dlssg=False)), 2)


class TestDlssgWrapper(unittest.TestCase):
    def test_restore_proton_and_prefix(self):
        with tempfile.TemporaryDirectory() as tmp:
            proton = os.path.join(tmp, "Proton")
            nvcuda_dir = os.path.join(proton, "files/lib/wine/x86_64-windows")
            nvapi_dir = os.path.join(proton, "files/lib/wine/nvapi/x86_64-windows")
            prefix = os.path.join(tmp, "prefix")
            sys32 = os.path.join(prefix, "pfx/drive_c/windows/system32")
            for d in (nvcuda_dir, nvapi_dir, sys32):
                os.makedirs(d)

            pairs = [
                (os.path.join(nvcuda_dir, "nvcuda.dll"), os.path.join(nvcuda_dir, "nvcuda.dll.proton-stub")),
                (os.path.join(nvapi_dir, "nvapi64.dll"), os.path.join(nvapi_dir, "nvapi64.dll.proton-orig")),
                (os.path.join(sys32, "nvapi64.dll"), os.path.join(sys32, "nvapi64.dll.proton-orig")),
            ]
            for dst, bak in pairs:
                with open(dst, "w") as f:
                    f.write("modded")
                with open(bak, "w") as f:
                    f.write("original")

            res = subprocess.run(
                [DLSSG_BIN, "--restore", proton, prefix],
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            for dst, bak in pairs:
                self.assertFalse(os.path.exists(bak))
                with open(dst) as f:
                    self.assertEqual(f.read(), "original")


if __name__ == "__main__":
    unittest.main()

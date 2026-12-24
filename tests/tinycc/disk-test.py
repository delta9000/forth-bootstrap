#!/usr/bin/env python3
"""Check the direct disk writer with the three archives in tinycc/SOURCES."""
import filecmp
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PREFIX = b"F" * (257 * 512)


class DirectDisk(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for name in ("tinycc", "cc", "forth"):
            (self.root / name).symlink_to(ROOT / name)
        (self.root / "prefix.bin").write_bytes(PREFIX)
        (self.root / "build-out/tinycc-inputs").mkdir(parents=True)
        self.archives = []
        for line in (ROOT / "tinycc/SOURCES").read_text().splitlines():
            path = line.split()[1]
            shutil.copyfile(ROOT / path, self.root / path)
            self.archives.append(Path(path))

    def write_disk(self, out, *flags):
        cmd = [sys.executable, "-I", "tinycc/one-boot-disk.py", out, "prefix.bin", *flags]
        return subprocess.run(cmd, cwd=self.root, text=True, capture_output=True)

    def test_default_inputs(self):
        # This checkout has just the three guest archives. It has neither
        # the Linux seed nor the comparison assembler under vendor/.
        for name in ("tools/fetch-archives.py", "tests/tinycc/one-boot-check.sh"):
            (self.root / name).parent.mkdir(parents=True)
            shutil.copyfile(ROOT / name, self.root / name)
        for name in ("stage0-posix/M2libc/bootstrappable.h",
                     "stage0-posix/mescc-tools-extra/untar.c",
                     "mescc-tools/M2libc/bootstrappable.h", "mescc-tools/Kaem/kaem.c"):
            path = self.root / "vendor" / name
            path.parent.mkdir(parents=True)
            path.touch()
        result = subprocess.run([sys.executable, "-I", "tools/fetch-archives.py"], cwd=self.root,
                                env={"PATH": ""}, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        checked = [line.split() for line in result.stdout.splitlines() if line.startswith("ok ")]
        self.assertEqual(checked, [["ok", str(path)] for path in self.archives])
        probe = ["bash", "tests/tinycc/one-boot-check.sh"]
        env = dict(os.environ, QEMU=sys.executable, QEMU_ACCEL="tcg")
        for flags in ([], ["--forth"]):
            result = subprocess.run([*probe, *flags, "--probe"], cwd=self.root, env=env,
                                    text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        result = subprocess.run([*probe, "--hex0", "--probe"], cwd=self.root, env=env,
                                text=True, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("hex0-seed", result.stdout)

    def test_direct_disk(self):
        for name in ("stage0-posix/M2libc", "stage0-posix/mescc-tools-extra",
                     "mescc-tools/M2libc", "mescc-tools/Kaem"):
            path = Path("vendor") / name
            shutil.copytree(ROOT / path, self.root / path, ignore=shutil.ignore_patterns(".git"))
        (self.root / "seed").mkdir()
        (self.root / "seed/000-seed.hex0").write_bytes(b"unused")
        result = self.write_disk("clean")
        self.assertEqual(result.returncode, 0, result.stderr)
        disk = self.root / "clean/disk.img"
        self.assertEqual(disk.stat().st_size, 64 << 20)
        with disk.open("rb") as stream:
            self.assertEqual(stream.read(len(PREFIX)), PREFIX)
            records = {}
            while (line := stream.readline()).startswith(b"src "):
                _, size, path = line.split()
                records[path] = stream.read(int(size))
            self.assertEqual(len(records), 107)
            self.assertEqual(sum(not data for data in records.values()), 34)
            self.assertNotIn(b"/seed", records)
            self.assertNotIn(b"/seed/000-seed.hex0", records)
            self.assertNotIn(b"/seed-forth", records)
            job = (ROOT / "tinycc/jobs/build-kaem.fth").read_bytes()
            self.assertEqual(records[b"/boot/start.fth"], job)
            self.assertEqual(line, b"/seed-forth /boot/start.fth\n")
            self.assertEqual(stream.readline(), b"/x86/bin/kaem --verbose\n")
            self.assertEqual(stream.read(1), b"\0")

        for name in ("stage0-posix/M2libc/extra.h", "mescc-tools/Kaem/extra.c"):
            (self.root / "vendor" / name).write_bytes(b"stray source")
        result = self.write_disk("dirty", "--forth")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(filecmp.cmp(disk, self.root / "dirty/disk.img", shallow=False),
                        "the explicit Forth route must produce the same disk despite stray sources")

    def test_check_before_unpacking(self):
        for archive in self.archives:
            with self.subTest(archive=archive.name):
                (self.root / archive).write_bytes(b"not an archive")
                result = self.write_disk("bad")
                shutil.copyfile(ROOT / archive, self.root / archive)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn(f"{archive.name}: archive digest differs", result.stderr)
                self.assertFalse((self.root / "bad").exists())


if __name__ == "__main__":
    unittest.main()

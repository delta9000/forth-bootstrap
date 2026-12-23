#!/usr/bin/env python3
"""Check the direct disk writer with the three archives in tinycc/SOURCES."""
import filecmp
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

    def write_disk(self, out):
        cmd = [sys.executable, "-I", "tinycc/one-boot-disk.py", out, "prefix.bin", "--forth"]
        return subprocess.run(cmd, cwd=self.root, text=True, capture_output=True)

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
            self.assertNotIn(b"/seed/000-seed.hex0", records)
            self.assertNotIn(b"/seed-forth", records)
            job = (ROOT / "tinycc/jobs/build-kaem.fth").read_bytes()
            self.assertEqual(records[b"/boot/start.fth"], job)
            self.assertEqual(line, b"/seed-forth /boot/start.fth\n")
            self.assertEqual(stream.readline(), b"/x86/bin/kaem --verbose\n")
            self.assertEqual(stream.read(1), b"\0")

        for name in ("stage0-posix/M2libc/extra.h", "mescc-tools/Kaem/extra.c"):
            (self.root / "vendor" / name).write_bytes(b"stray source")
        result = self.write_disk("dirty")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(filecmp.cmp(disk, self.root / "dirty/disk.img", shallow=False),
                        "stray vendor sources changed the disk")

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

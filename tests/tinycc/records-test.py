#!/usr/bin/env python3
"""Check the export reader on small disk images, starting at sector one."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

READER = Path(__file__).resolve().parents[2] / "tinycc/hex0-records.py"
PATHS = "/b\n/a\n"
B = b"src 2 /b\n\x00\n"
A = b"src 1 /a\nx"
END = b"end\n"


class Records(unittest.TestCase):
    def read(self, stream, paths=PATHS):
        with tempfile.TemporaryDirectory() as tmp:
            disk = Path(tmp) / "disk"
            disk.write_bytes(bytes(512) + stream)
            cmd = [sys.executable, "-I", READER, disk, "1"]
            if paths is not None:
                manifest = Path(tmp) / "export.list"
                manifest.write_text(paths, encoding="ascii")
                cmd.extend(["--strict", manifest])
            return subprocess.run(cmd, text=True, capture_output=True)

    def test_order_and_trailing_disk_bytes(self):
        result = self.read(B + A + END + B)
        self.assertEqual(result.returncode, 0, result.stderr)
        b = hashlib.sha256(b"\x00\n").hexdigest()
        a = hashlib.sha256(b"x").hexdigest()
        self.assertEqual(result.stdout, f"{b}  /b\n{a}  /a\n# end: end\n")

    def test_reject_without_partial_hashes(self):
        for stream, paths in [
            (A + B + END, PATHS),
            (B + B + END, PATHS),
            (B + B + END, "/b\n/b\n"),
            (B + END, PATHS),
            (B + A + b"src 1 /c\ny" + END, PATHS),
            (B + b"src 0 /a\n" + END, PATHS),
            (B + A[:-1], PATHS),
            (B + A + b"end", PATHS),
            (B + A + b"done\n", PATHS),
        ]:
            with self.subTest(stream=stream, paths=paths):
                result = self.read(stream, paths)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertEqual(result.stdout, "")
                self.assertNotIn("Traceback", result.stderr)

    def test_legacy_reader_skips_empty_records(self):
        result = self.read(b"src 0 /b\n" + A + b"done\n", paths=None)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, f"{hashlib.sha256(b'x').hexdigest()}  /a\n# end: done\n")


if __name__ == "__main__":
    unittest.main()

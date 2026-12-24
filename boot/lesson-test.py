"""Exercise the same command line a reader uses. Never execute a host ELF."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(*args, source=b"", out=b"", status=0, err=b""):
    result = subprocess.run([sys.executable, "boot/lesson.py", *args], input=source,
                            capture_output=True, timeout=180)
    observed = result.returncode, result.stdout, result.stderr
    if observed != (status, out, err):
        raise AssertionError(f"{args} gave {observed!r}")


def main(folder):
    check("sector", "-", source=b"7 : twice dup + ; 21 twice", out=b"stack 7 42\n")
    check("sector", "-", source=b": unfinished 21", status=2,
          err=b"lesson: sector reached end of input in compile mode\n")
    check("sector", "-", source=b"DUP", status=2,
          err=b"lesson: sector halted before end of input (unknown or oversized word)\n")
    check("sector", "-", source=b":", status=2,
          err=b"lesson: unexpected return stack at end of input\n")
    check("run", "-", "--include", folder / "seed-forth", status=2,
          err=b"lesson: duplicate or reserved file: /seed-forth\n")
    check("primitives", "-", source=b"token dup drop drop token + drop 1 + c@", out=b"stack 117\n")
    check("run", "boot/answer.fth", out=b"42\n")
    check("run", "-", source=b"DUP", status=2, out=b"DUP?\n")
    header = folder / "answer.h"
    header.write_bytes(b"#define VALUE 298\n")
    program = folder / "program"
    check("cc", "-", "--include", header, "-o", program, "--run",
          source=b'#include "answer.h"\nint main(void) { return VALUE; }\n', out=b"226\nexit 42\n")
    image = program.read_bytes()
    if len(image) != 226 or image[0xcc:0xd1] != bytes.fromhex("b8 2a 01 00 00"):
        raise AssertionError("expected the compiler to preserve all four bytes of 298")
    check("exec", program, out=b"exit 42\n")
    print("QEMU exercises passed from the sector stack through a compiled C function")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        main(Path(temp))

#!/usr/bin/env python3
"""Make a boot disk with one machine-code sector followed by Forth text."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
SOURCES = ("primitives", "reader", "../forth/010-lib", "resume",
           "assemble", "x86", "passes", "kernel", "handoff", "gate")
# Four BIOS reads of 64 sectors each follow the sector loaded at reset.
FIRST_RECORD = 257 * 512
DISK_SIZE = 64 << 20


def sector(out, assembler=None):
    """The BIOS loads this at physical address 7C00."""
    obj = out / "sector.o"
    if assembler is None:
        subprocess.run(["as", "--32", "--fatal-warnings", "-o", obj, HERE / "sector.s"],
                       check=True)
    else:
        subprocess.run(assembler + ["-o", obj], check=True)
    image = out / "sector.bin"
    subprocess.run(["ld", "-m", "elf_i386", "-Ttext", "0x7c00", "-e", "start",
                    "--oformat", "binary", "-o", image, obj], check=True)
    return image.read_bytes()


def pinned(name, data, *, quiet=False):
    pins = (HERE / "pins.sha256").read_text().splitlines()
    if f"{sha256(data).hexdigest()}  {name}" not in pins:
        raise ValueError(f"{name} differs from boot/pins.sha256")
    if not quiet:
        print(f"{name} matches its pin ({len(data)} bytes)")


def source():
    parts = []
    for name in SOURCES:
        data = (HERE / f"{name}.fth").read_bytes()
        if not data.endswith(b"\n"):
            raise ValueError(f"{name}.fth needs a final newline")
        parts.append(data)
    return b"".join(parts)


def prefix(first, text):
    if len(first) != 512 or first[510:] != b"\x55\xaa":
        raise ValueError("expected a 512-byte sector with the BIOS signature")
    if len(first) + len(text) >= FIRST_RECORD or b"\0" in text:
        raise ValueError("need uninterrupted Forth text and a gap before sector 257")
    return (first + text).ljust(FIRST_RECORD, b"\0")


def build(out, supplied=None):
    out.mkdir(exist_ok=True, parents=True)
    first = sector(out) if supplied is None else supplied.read_bytes()
    pinned("sector.bin", first)
    text = source()
    result = prefix(first, text)
    (out / "prefix.bin").write_bytes(result)
    return result


def demo(start):
    program = (HERE / "answer.fth").read_bytes()
    header = f"src {len(program)} /answer.fth\n".encode()
    command = b"/seed-forth /answer.fth\n"
    return (start + header + program + command * 2).ljust(DISK_SIZE, b"\0")


def console(folder, drive):
    p = subprocess.run([os.environ.get("QEMU", "qemu-system-x86_64"),
                        "-accel", "tcg", "-nic", "none", "-m", "4096M", "-smp", "1",
                        "-drive", drive, "-no-reboot", "-nographic"],
                       cwd=folder, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, timeout=120, check=True)
    return p.stdout.replace(b"\r", b"")


def run(image):
    with tempfile.TemporaryDirectory() as d:
        (Path(d) / "demo.img").write_bytes(image)
        output = console(d, "file=demo.img,format=raw")
    # The demo leaves the disk alone. The kernel reports this after finishing.
    call = b"/seed-forth\n/answer.fth\n"
    expected = call + b"42\n" + call + b"44\nBuild finished.\n"
    if expected not in output:
        raise SystemExit(f"unexpected console output: {output[-500:]!r}")
    print(expected.decode(), end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=Path("build-out/boot"))
    parser.add_argument("--sector", type=Path, help="use a pinned sector instead of as and ld")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--prefix-only", action="store_true", help="for the TinyCC disk writer")
    action.add_argument("--run", action="store_true", help="boot the demo with QEMU")
    args = parser.parse_args()
    start = build(args.out, args.sector)
    if not args.prefix_only:
        tiny = (HERE / "twice.fth").read_bytes()
        if len(tiny) > 512:
            raise ValueError("twice.fth exceeds one source sector")
        (args.out / "twice.img").write_bytes(prefix(start[:512], tiny))
        disk = demo(start)
        dest = args.out / "demo.img"
        dest.write_bytes(disk)
        print(f"Wrote {dest}")
        if args.run:
            run(disk)


if __name__ == "__main__":
    main()

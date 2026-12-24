#!/usr/bin/env python3
"""Boot a fresh QEMU disk for one trusted Forth or C exercise."""

import argparse
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile

import build
from debug import breakpoint_at, guest, packet, read, resume, stop_at
import model
from snapshot import number

ROOT = build.HERE.parent
SYS = 0x8059000


def bare(folder, first, text):
    # The sector saves ESI beneath token's return address. At the final
    # HLT, ESI itself points just beyond the zero that stopped the scan.
    if not text.endswith(b"\n"):
        text += b"\n"
    halt = 0x7C00 + first.index(b"\xf4\xbd")
    with guest(folder, build.prefix(first, text)) as qemu:
        stop_at(qemu, halt)
        regs = bytes.fromhex(packet(qemu, "g"))
        esi, esp = number(regs[32:36]), number(regs[56:60])
        if esi != 0x40000 + len(text) + 1:
            raise ValueError("sector halted before end of input (unknown or oversized word)")
        if number(read(qemu, SYS, 8)):
            raise ValueError("sector reached end of input in compile mode")
        if esp != 0x30000 - 8:
            raise ValueError("unexpected return stack at end of input")
        top = number(read(qemu, esp + 4, 4))
        end = SYS - 8  # omit the dummy cell below the empty stack
        if not end - 65536 <= top <= end or top % 8:
            raise ValueError("invalid stack pointer")
        data = read(qemu, top, end - top)
        print("stack", *(number(data[i-8:i]) for i in range(len(data), 0, -8)))


def record(name, data):
    return f"src {len(data)} {name}\n".encode() + data


def disk(first, files, commands):
    records = bytearray()
    directories = set()
    for name, data in files.items():
        for parent in reversed(Path(name).parents):
            if str(parent) != "/" and parent not in directories:
                records.extend(record(parent, b""))
                directories.add(parent)
        records.extend(record(name, data))
    image = build.prefix(first, build.source()) + records + commands
    if len(image) >= build.DISK_SIZE:
        raise ValueError("exercise disk too large")
    return image.ljust(build.DISK_SIZE, b"\0")


def labels(qemu):
    # Each Forth label is a cell holding a guest instruction/data address.
    stop_at(qemu, model.GATE)
    kernel = read(qemu, model.START, model.END - model.START)
    build.pinned("kernel.bin", kernel, quiet=True)
    slots = re.findall(r"^: (k-\S+) \$([0-9A-F]+) ;$", (build.HERE / "x86.fth").read_text(), re.M)
    wanted = {"k-handle-other-command", "k-handle-syscall-exit",
              "k-handle-syscall-write", "k-next-filenum"}
    addresses = {word: number(read(qemu, int(slot, 16), 4)) for word, slot in slots if word in wanted}
    if addresses.keys() != wanted or not all(model.START <= a < model.END for a in addresses.values()):
        raise ValueError("missing or invalid kernel labels")
    return addresses


def command(qemu, addresses):
    # Let the kernel finish loading the files before observing this job.
    stop_at(qemu, addresses["k-handle-other-command"])
    write = addresses["k-handle-syscall-write"]
    exit_ = addresses["k-handle-syscall-exit"]
    breakpoint_at(qemu, exit_, True)
    while True:
        breakpoint_at(qemu, write, True)
        ip, regs = resume(qemu)
        breakpoint_at(qemu, write, False)
        ebx, ecx, edx = (number(regs[i:i+4]) for i in (8, 16, 24))
        if ip == exit_:
            breakpoint_at(qemu, exit_, False)
            return ebx & 255
        if ip != write:
            raise RuntimeError(f"unexpected stop at {ip:#x}")
        if ebx in (1, 2):
            stream = sys.stdout if ebx == 1 else sys.stderr
            stream.buffer.write(read(qemu, ecx, edx))
        # Execute the first instruction before watching for the next write.
        if not packet(qemu, "s").startswith(("T05", "S05")):
            raise RuntimeError("could not step past write")


def output(qemu, addresses):
    # /out must be the last file created. See k-names and k-files in
    # x86.fth and the 16-byte descriptor filled by k-handle-syscall-open.
    index = number(read(qemu, addresses["k-next-filenum"], 4)) - 1
    if read(qemu, 0x200000 + 1024 * index, 5) != b"/out\0":
        raise ValueError("job did not create /out")
    desc = read(qemu, 0x1000000 + 16 * index, 12)
    start, size = number(desc[4:8]), number(desc[8:12])
    if not 0 < size <= 8 << 20:
        raise ValueError("invalid /out length")
    return read(qemu, start, size)


def executable(data):
    # Guard against accidentally passing text to the guest's simple loader.
    if len(data) < 84 or not data.startswith(b"\x7fELF\x01\x01") or data[16:20] != b"\x02\0\x03\0":
        raise ValueError("expected an i386 ELF executable")
    return data


def inputs(args, source):
    files = {}
    if args.mode == "exec":
        return {"/out": executable(source)}
    if args.mode == "cc":
        files["/src/input.c"] = source
        source = (build.HERE / "lesson.fth").read_bytes()
        files["/tinycc/tool-compile.fth"] = (ROOT / "tinycc/tool-compile.fth").read_bytes()
    elif args.mode == "build":
        files["/input"] = b"" if sys.stdin.isatty() else sys.stdin.buffer.read()
    for path in args.include:
        if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]{0,254}", path.name):
            raise ValueError(f"invalid include name: {path.name}")
        name = ("/src/" if args.mode == "cc" else "/") + path.name
        if name in files or name in ("/job.fth", "/out", "/seed-forth"):
            raise ValueError(f"duplicate or reserved file: {name}")
        files[name] = path.read_bytes()
    # Make only the published compiler layers available to Forth include.
    layers = (ROOT / "forth/layers.fth").read_bytes()
    # The path can also appear in a file the job includes. The guest
    # interprets the text and decides which files to open and in what order.
    references = b"\n".join([source, *files.values()])
    if b"forth/layers.fth" in references:
        files["/forth/layers.fth"] = layers
    for path in re.findall(rb"^include (\S+)$", layers, re.M):
        if path in references or "/forth/layers.fth" in files:
            files["/" + path.decode()] = (ROOT / path.decode()).read_bytes()
    files["/job.fth"] = source
    return files


def lesson(folder, args):
    first = build.sector(folder)
    build.pinned("sector.bin", first, quiet=True)
    source = sys.stdin.buffer.read() if str(args.source) == "-" else args.source.read_bytes()
    if args.mode in ("sector", "primitives"):
        if args.mode == "primitives":
            source = ((build.HERE / "primitives.fth").read_bytes() +
                      (build.HERE / "reader.fth").read_bytes() + source)
        return bare(folder, first, source)
    files = inputs(args, source)
    execute = args.mode in ("build", "exec") or (args.mode == "cc" and args.run)
    commands = b"" if args.mode == "exec" else b"/seed-forth /job.fth\n"
    if execute:
        # The built-in shell supplies one argument. main(void) ignores it.
        commands += b"/out x\n"
    with guest(folder, disk(first, files, commands)) as qemu:
        addresses = labels(qemu)
        if args.mode != "exec":
            status = command(qemu, addresses)
            if args.mode == "run" or status:
                return status
            image = executable(output(qemu, addresses))
            args.output.write_bytes(image)
            print(len(image), flush=True)
        if execute:
            print("exit", command(qemu, addresses))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    for name, help_text in [
        ("sector", "show the sector's stack after reading Forth"),
        ("primitives", "prepend primitives.fth and reader.fth"),
        ("run", "run a Forth job with the resident library"),
        ("build", "run a teaching job on stdin and execute its /out"),
        ("cc", "compile a C file with all compiler layers"),
        ("exec", "run an i386 ELF in a new guest"),
    ]:
        mode = modes.add_parser(name, help=help_text)
        mode.add_argument("source", type=Path)
        if name in ("run", "build", "cc"):
            mode.add_argument("--include", type=Path, action="append", default=[])
        if name in ("build", "cc"):
            mode.add_argument("-o", "--output", type=Path, required=True)
        if name == "cc":
            mode.add_argument("--run", action="store_true")
    args = parser.parse_args()
    if args.mode in ("build", "exec") and str(args.source) == "-":
        parser.error("this mode requires a file")

    if args.mode in ("build", "cc") and args.output.exists():
        sources = [args.source, *args.include]
        if any(str(p) != "-" and p.samefile(args.output) for p in sources):
            parser.error("the output must be separate from the source and included files")

    def timeout(signum, frame):
        raise TimeoutError("exercise timed out")

    signal.signal(signal.SIGALRM, timeout)
    signal.alarm(165)
    with tempfile.TemporaryDirectory() as folder:
        return lesson(Path(folder), args)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, EOFError, RuntimeError, ValueError, subprocess.CalledProcessError) as error:
        print(f"lesson: {error}", file=sys.stderr)
        sys.exit(2)

"""Watch the assembler and all 15 compiler jobs call one library word.

Run from the repository root with the sources for the --forth disk.
The trace stops at the first call in the TinyCC job. Use the one-boot
check to complete the build and compare the files it produces.
"""

from pathlib import Path
import subprocess
import sys
import tempfile

import build
import model
import snapshot
from test import guest, packet, read, stop_at


def pointer(qemu, address):
    return snapshot.number(read(qemu, address, 4))


def stack(qemu):
    registers = bytes.fromhex(packet(qemu, "g"))
    return snapshot.number(registers[56:64])  # RSP, the eighth register


def caller(qemu):
    # ESP points at the return address. Walk backwards from LATEST to
    # the enclosing definition. These callers all have full links.
    address = pointer(qemu, stack(qemu))
    head = pointer(qemu, 0x8059008)
    while head > address:
        previous = pointer(qemu, head - 4)
        if previous >= head:
            raise ValueError("invalid dictionary link")
        head = previous
    length = read(qemu, head + 1, 1)[0]
    return read(qemu, head + 2, length).decode("ascii")


def job_name(qemu):
    # At entry, ESP points at argc followed by the argument pointers.
    sp = stack(qemu)
    if pointer(qemu, sp) == 2:
        return "/x86/bin/kaem"
    output = pointer(qemu, sp + 16)  # argv[3]
    return read(qemu, output, 256).split(b"\0")[0].decode("ascii")


def resident(qemu):
    end = pointer(qemu, 0x9704)
    return read(qemu, snapshot.BASE, end - snapshot.BASE)


def trace(folder):
    prefix = build.build(folder)
    # Find the breakpoint by name in a short boot of this exact prefix.
    with guest(folder, build.demo(prefix)) as qemu:
        stop_at(qemu, model.GATE)
        names = snapshot.words(resident(qemu))
        target = names["cell[]"]
        body = read(qemu, target, 41)
    subprocess.run([sys.executable, "-I", "tinycc/one-boot-disk.py",
                    folder, folder / "prefix.bin", "--forth"], check=True)
    with guest(folder, (folder / "disk.img").read_bytes()) as qemu:
        for count in range(16):
            if count == 0:
                job, expected = "kernel", "modrm,"
            else:
                stop_at(qemu, names["enter"])
                job, expected = job_name(qemu), "cc-macro-hash-reset"
            stop_at(qemu, target)
            source = caller(qemu)
            data = resident(qemu)
            runs = snapshot.counter(data, names)
            print(f"{job:32} runs={runs:2}  {source} calls cell[] at {target:#x}", flush=True)
            if runs != count or source != expected or read(qemu, target, len(body)) != body:
                raise AssertionError("unexpected caller, run count or library bytes")
        if job != "/usr/bin/tcc-mes":
            raise AssertionError("the final Forth job must build the first TinyCC")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        trace(Path(tmp))

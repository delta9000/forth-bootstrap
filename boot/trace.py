"""Watch the assembler and all 15 compiler jobs call one library word.

Run from the repository root with the sources for the default disk.
The trace ends at the write of the first TinyCC. Use the one-boot
check to complete the build and compare the files it produces.
"""

from hashlib import sha256
from pathlib import Path
import subprocess
import sys
import tempfile

import build
import model
import snapshot
from debug import guest, packet, read, stop_at
from test import check_sector_add


def pointer(qemu, address):
    return snapshot.number(read(qemu, address, 4))


def registers(qemu):
    # QEMU reports eight-byte registers even in 32-bit mode. Forth keeps
    # the top cell in EDX:EAX, with the low 32 bits in EAX.
    data = bytes.fromhex(packet(qemu, "g"))
    eax = snapshot.number(data[0:4])
    edx = snapshot.number(data[24:28])
    esi = snapshot.number(data[32:36])
    esp = snapshot.number(data[56:60])
    return (edx << 32) | eax, esi, esp


def caller(qemu, address):
    # Walk backwards from LATEST to the definition containing the return
    # address. These callers all have full links.
    head = pointer(qemu, 0x8059008)
    while head > address:
        previous = pointer(qemu, head - 4)
        if previous >= head:
            raise ValueError("invalid dictionary link")
        head = previous
    length = read(qemu, head + 1, 1)[0]
    return read(qemu, head + 2, length).decode("ascii")


def job_name(qemu, command):
    # At entry, ESP points at argc followed by the argument pointers.
    _, _, sp = registers(qemu)
    if pointer(qemu, sp) != len(command):
        raise AssertionError(f"wrong argument count for {command}")
    for i, expected in enumerate(command):
        address = pointer(qemu, sp + 4 * (i + 1))
        if read(qemu, address, len(expected) + 1) != expected.encode("ascii") + b"\0":
            raise AssertionError(f"wrong argv[{i}], expected {expected}")
    return "/x86/bin/kaem" if len(command) == 2 else command[3]


def resident(qemu):
    end = pointer(qemu, 0x9704)
    return read(qemu, snapshot.BASE, end - snapshot.BASE)


def follow_call(qemu, target, body, sector, expected):
    # At entry the base is on top, and ESI points at the index below it.
    base, esi, esp = registers(qemu)
    index = snapshot.number(read(qemu, esi, 8))
    back = snapshot.number(read(qemu, esp, 8))
    if back >= 2**32:
        raise AssertionError("expected zero padding above the 32-bit return address")
    if caller(qemu, back) != expected or read(qemu, target, len(body)) != body:
        raise AssertionError("unexpected caller or cell[] bytes")

    # Follow the actual CALL. The sector's + jumps to drop, which jumps
    # to the shared RET 4. Compare the whole span, including both jumps.
    add = check_sector_add(qemu, target, body)
    start = sector.index(b"\x01+") + 2
    end = sector.index(b"\xc2\x04\x00", start) + 3
    if add != 0x7C00 + start or read(qemu, add, end - start) != sector[start:end]:
        raise AssertionError("live + differs from the pinned boot sector")
    offset, data_sp, return_sp = registers(qemu)
    if data_sp != esi or return_sp != esp - 8:
        raise AssertionError("unexpected stack pointers at +")
    if offset != (8 * index) % 2**64 or snapshot.number(read(qemu, esi, 8)) != base:
        raise AssertionError("expected base and 8 * index at +")

    stop_at(qemu, back)
    result, data_sp, return_sp = registers(qemu)
    if data_sp != esi + 8 or return_sp != esp + 8:
        raise AssertionError("cell[] must consume one data cell and one return address")
    if result != (base + 8 * index) % 2**64:
        raise AssertionError(f"cell[] returned {result:#x} for base {base:#x}, index {index}")
    return add, base, index, result


def check_tinycc(qemu, names):
    # tcc-write-output calls the library's write with ( fd address count ).
    # At its first call the buffer still contains the whole executable.
    stop_at(qemu, names["write"])
    size, esi, esp = registers(qemu)
    back = snapshot.number(read(qemu, esp, 8))
    if caller(qemu, back) != "tcc-write-output":
        raise AssertionError("expected the TinyCC driver's output call")
    address = snapshot.number(read(qemu, esi, 8))
    if not 0 < size <= 1048576:  # cc-out-cap in cc/030-cc-io.fth
        raise AssertionError(f"unexpected TinyCC size: {size}")
    digest = sha256(read(qemu, address, size)).hexdigest()
    pins = Path("tests/pins/tinycc.sha256").read_text().splitlines()
    if f"{digest}  tinycc/tcc-first" not in pins:
        raise AssertionError(f"unexpected TinyCC in guest RAM: {digest}")
    print(f"tcc-write-output calls write: {size} bytes in RAM match tinycc/tcc-first")
    print(f"    sha256 {digest}")


def trace(folder):
    prefix = build.build(folder)
    sector = prefix[:512]  # build.build checked this against pins.sha256.
    # Find the breakpoint by name in a short boot of this exact prefix.
    with guest(folder, build.demo(prefix)) as qemu:
        stop_at(qemu, model.GATE)
        names = snapshot.words(resident(qemu))
        target = names["cell[]"]
        body = read(qemu, target, 41)
    subprocess.run([sys.executable, "-I", "tinycc/one-boot-disk.py",
                    folder, folder / "prefix.bin"], check=True)
    # Check each actual argument vector, including the source and output
    # paths, in the order requested by the shell and then kaem.
    commands = [["/seed-forth", "/boot/start.fth"]]
    commands.extend(line.split() for line in (folder / "one-boot.kaem").read_text().splitlines()
                    if line.startswith("/seed-forth "))
    if len(commands) != 15:
        raise AssertionError("expected kaem and fourteen later jobs")
    print("The assembler packs a register number into a byte. The compiler locates a table bucket.")
    print("Each calculation shows base + 8 * index and the value returned to the caller.")
    with guest(folder, (folder / "disk.img").read_bytes()) as qemu:
        for count in range(16):
            if count == 0:
                job, expected = "kernel", "modrm,"
            else:
                stop_at(qemu, names["enter"])
                job, expected = job_name(qemu, commands[count - 1]), "cc-macro-hash-reset"
            stop_at(qemu, target)
            data = resident(qemu)
            runs = snapshot.counter(data, names)
            if runs != count:
                raise AssertionError(f"expected runs={count}, found {runs}")
            add, base, index, result = follow_call(qemu, target, body, sector, expected)
            print(f"{job:32} runs={runs:2}  {expected} calls cell[] at {target:#x}")
            print(f"    sector + at {add:#x}    {base:#x} + 8 * {index} = {result:#x}", flush=True)
            if count == 1:
                # Bucket zero returns the base unchanged. Watch the next one too.
                stop_at(qemu, target)
                _, table, bucket, address = follow_call(qemu, target, body, sector, expected)
                if index != 0 or bucket != 1 or table != base:
                    raise AssertionError("expected the first two buckets of one table")
                print(f"    next bucket         {table:#x} + 8 * {bucket} = {address:#x}", flush=True)
        if job != "/usr/bin/tcc-mes":
            raise AssertionError("the final Forth job must build the first TinyCC")
        check_tinycc(qemu, names)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        trace(Path(tmp))

"""Stop QEMU at the first kernel instruction. Compare RAM with the Forth model."""

import os
from pathlib import Path
import re
import select
import shutil
import subprocess
import tempfile

import build
import model


def packet(qemu, command):
    """Send one GDB remote command over QEMU's pipes. No debugger required."""
    data = command.encode()
    qemu.stdin.write(b"$%s#%02x" % (data, sum(data) & 255))
    if qemu.stdout.read(1) != b"+":
        raise RuntimeError(f"QEMU did not acknowledge {command}")
    if not select.select([qemu.stdout], [], [], 120)[0]:
        raise TimeoutError(f"QEMU timed out on {command}")
    if qemu.stdout.read(1) != b"$":
        raise RuntimeError("missing GDB reply")
    reply = bytearray()
    while (byte := qemu.stdout.read(1)) != b"#":
        if not byte:
            raise EOFError("short GDB reply")
        reply += byte
    if qemu.stdout.read(2) != b"%02x" % (sum(reply) & 255):
        raise RuntimeError("bad GDB checksum")
    qemu.stdin.write(b"+")
    return reply.decode()


def compare_memory(qemu, expected):
    # Keep each hex-encoded reply short enough for QEMU's packet buffer.
    for i in range(0, len(expected), 1024):
        chunk = expected[i:i + 1024]
        addr = model.START + i
        data = bytes.fromhex(packet(qemu, f"m{addr:x},{len(chunk):x}"))
        if len(data) != len(chunk):
            raise RuntimeError(f"short read at {addr:04X}")
        for j, (got, want) in enumerate(zip(data, chunk)):
            if got != want:
                raise AssertionError(f"{addr+j:04X}: guest {got:02X}, expected {want:02X}")


def check(folder, sector, source, expected):
    """Break at 7E00 or the sector's error halt, without changing any guest bytes."""
    disk = (sector + source).ljust(build.FIRST_RECORD, b"\0")
    (folder / "disk.img").write_bytes(disk)
    halt = 0x7C00 + sector.index(b"\xfa\xf4\xeb\xfd") + 1  # cli, hlt, jmp back
    command = [os.environ.get("QEMU", "qemu-system-x86_64"), "-accel", "tcg",
               "-nic", "none", "-display", "none", "-serial", "none", "-no-reboot",
               "-drive", "file=disk.img,format=raw", "-S", "-gdb", "stdio"]
    with subprocess.Popen(command, cwd=folder, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, bufsize=0) as qemu:
        try:
            for target in (model.START, halt):
                if packet(qemu, f"Z1,{target:x},1") != "OK":
                    raise RuntimeError("QEMU refused a breakpoint")
            if not packet(qemu, "c").startswith(("T05", "S05")):
                raise RuntimeError("expected a breakpoint")
            # In QEMU's x86_64 register packet, RIP follows the 16 general registers.
            registers = bytes.fromhex(packet(qemu, "g"))
            ip = int.from_bytes(registers[128:136], "little")
            want = halt if expected is None else model.START
            if ip != want:
                raise AssertionError(f"{source[:40]!r}: stopped at {ip:04X}, expected {want:04X}")
            if expected is not None:
                compare_memory(qemu, expected)
        finally:
            qemu.kill()


def check_llvm(folder, sector):
    if not shutil.which("llvm-mc"):
        print("skipping second assembler (llvm-mc unavailable)")
        return
    # LLVM defaults to 32-bit calls in Intel syntax even in .code16.
    # Spell the widths explicitly and use its AT&T syntax for far jumps.
    code = (build.HERE / "sector.s").read_text()
    code = re.sub(r"^    (pusha|popa)$", r"    \1w", code, flags=re.M)
    code = code.replace("ljmp 0, entry", ".att_syntax prefix\nljmp $0, $entry\n.intel_syntax noprefix")
    code = re.sub(r"^    (call (?!ax$)(\w+)|ret)$",
                  lambda m: ".att_syntax prefix\n" +
                  ("callw " + m[2] if m[2] else "retw") + "\n.intel_syntax noprefix",
                  code, flags=re.M)
    source = folder / "llvm.s"
    source.write_text(code)
    if build.sector(folder, ["llvm-mc", "-triple=i386-pc-none", "-filetype=obj", source]) != sector:
        raise AssertionError("LLVM and GNU assembled different sectors")
    print("GNU as and llvm-mc agree on all 512 bytes")


def check_retries(folder, prefix):
    # The kernel copies /dev/hda back to the disk at the end of the stream.
    # Force one failure in each direction. The retry must keep the same count.
    data = bytes(range(256)) * 2 + b"@" * 512
    records = b"src 0 /dev\nsrc 1024 /dev/hda\n" + data
    image = (prefix + records).ljust(build.DISK_SIZE, b"\0")
    disk = folder / "retry.img"
    disk.write_bytes(image)
    (folder / "errors.conf").write_text("".join(
        f'[inject-error]\nevent = "{event}_aio"\nsector = "{sector}"\n'
        'errno = "5"\nonce = "on"\nimmediately = "on"\n\n'
        for event, sector in [("read", 175), ("write", 1)]))
    log = build.console(folder, "file=blkdebug:errors.conf:retry.img,format=raw,werror=report")
    if log.count(b"R ") != 1 or log.count(b"W ") != 1 or b"Build finished." not in log:
        raise AssertionError(f"expected one read and one write retry: {log[-500:]!r}")
    if disk.read_bytes() != data + image[len(data):]:
        raise AssertionError("disk bytes after retry differ")
    print("read and write retries changed only the intended two sectors")


def main(folder):
    sector = build.sector(folder)
    build.pinned("sector.bin", sector)
    check_llvm(folder, sector)
    # The two-sector demo finishes by jumping to the sector's own halt loop.
    demo = (build.HERE / "twice.fth").read_bytes()
    if len(demo) > 512:
        raise AssertionError("twice.fth no longer fits in the second sector")
    for n in range(50):
        text = demo.replace(b"15 twice show", f"{n:X} twice show".encode())
        machine = model.Machine().run(text)
        if machine.output != f"{2 * n:02}\r\n ".encode() or machine.stack:
            raise AssertionError(f"twice.fth failed to print twice {n}")
        if machine.entry != 0x7C00 + sector.index(b"\xfa\xf4\xeb\xfd"):
            raise AssertionError("twice.fth must end at the CLI before the halt loop")
    print("two-sector demo model printed every even number from 00 to 98")

    # Split a comment and a maximum-length name across sector boundaries.
    name = b"z" * 63
    program = (b" " * 508 + b"\\ ignore this line\n").ljust(1010) + b": " + name + b" 42 ; "
    program += name + b""" 7E00 !
        : x 5678 ; : old x ; : x 1 ; x old + 7E02 !
        : r dup ?exit drop 8833 ; 0 r 7E04 ! 66 r 7E06 !
        : inc 1 + ; FFFF inc 7E08 ! 0FFFF 7E0A ! 7E00 go
    """
    expected = bytes.fromhex("4200 7956 3388 6600 0000 ffff")
    if model.Machine().run(program).read(model.START, len(expected)) != expected:
        raise AssertionError("wrong model result")
    check(folder, sector, program, expected)
    for bad in [b"0g", b"1:", b"10000", b";", b"\0", b": " + name + b"z ;",
                b": long " + b"0 " * 5000 + b";"]:
        source = bad + b" 7E00 go\n"
        try:
            model.Machine().run(source)
        except ValueError:
            pass
        else:
            raise AssertionError(f"model accepted {bad[:40]!r}")
        check(folder, sector, source, None)
    print("sector language and rejection checks passed")

    source = build.source()
    image = model.assemble(source)
    build.pinned("kernel.bin", image[:-854])
    build.pinned("seed-forth", image[-854:])
    check(folder, sector, source, image)
    print(f"guest RAM matches all {len(image)} bytes at handoff")
    check_retries(folder, build.prefix(sector, source))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        main(Path(tmp))

"""Follow the same compiled word from kernel assembly through two jobs."""

from contextlib import contextmanager
import os
from pathlib import Path
import select
import shutil
import subprocess
import tempfile

import asm_check
import build
import model
import snapshot


def packet(qemu, command):
    """Send one GDB remote command over QEMU's pipes. No debugger required."""
    data = command.encode()
    qemu.stdin.write(b"$%s#%02x" % (data, sum(data) & 255))
    if qemu.stdout.read(1) != b"+":
        raise RuntimeError(f"QEMU did not acknowledge {command}")
    if not select.select([qemu.stdout], [], [], 900)[0]:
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


@contextmanager
def guest(folder, image):
    (folder / "disk.img").write_bytes(image)
    command = [os.environ.get("QEMU", "qemu-system-x86_64"), "-accel", "tcg",
               "-m", "4096M", "-nic", "none", "-display", "none", "-serial", "none",
               "-no-reboot", "-drive", "file=disk.img,format=raw", "-S", "-gdb", "stdio"]
    with subprocess.Popen(command, cwd=folder, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, bufsize=0) as qemu:
        try:
            yield qemu
        finally:
            qemu.kill()


def stop_at(qemu, address):
    """Hardware breakpoints leave the guest instructions untouched."""
    if packet(qemu, f"Z1,{address:x},1") != "OK":
        raise RuntimeError("QEMU refused a breakpoint")
    if not packet(qemu, "c").startswith(("T05", "S05")):
        raise RuntimeError("expected a breakpoint")
    # RIP follows the sixteen general registers in QEMU's x86_64 packet.
    actual = snapshot.number(bytes.fromhex(packet(qemu, "g"))[128:136])
    if actual != address:
        raise AssertionError(f"stopped at {actual:#x}, expected {address:#x}")
    if packet(qemu, f"z1,{address:x},1") != "OK":
        raise RuntimeError("could not remove breakpoint")


def read(qemu, start, size):
    data = bytearray()
    for offset in range(0, size, 1024):
        length = min(size - offset, 1024)
        reply = packet(qemu, f"m{start+offset:x},{length:x}")
        data.extend(bytes.fromhex(reply))
    if len(data) != size:
        raise RuntimeError(f"short read at {start:#x}")
    return bytes(data)


def check_llvm(folder, sector):
    if not shutil.which("llvm-mc"):
        print("skipping second assembler (llvm-mc unavailable)")
        return
    code = (build.HERE / "sector.s").read_text()
    # LLVM spells the 16-bit far jump in AT&T syntax.
    code = code.replace("ljmp 8,boot32",
                        ".att_syntax prefix\nljmp $8, $boot32\n.intel_syntax noprefix")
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
        for event, sector in [("read", build.FIRST_RECORD // 512), ("write", 1)]))
    log = build.console(folder, "file=blkdebug:errors.conf:retry.img,format=raw,werror=report")
    if log.count(b"R ") != 1 or log.count(b"W ") != 1 or b"Build finished." not in log:
        raise AssertionError(f"expected one read and one write retry: {log[-500:]!r}")
    if disk.read_bytes() != data + image[len(data):]:
        raise AssertionError("disk bytes after retry differ")
    print("read and write retries changed only the intended two sectors")


def check_sector(folder, first):
    # The sector halts at the first zero in the padding.
    halt = 0x7C00 + first.index(b"\xf4\xbd")  # HLT immediately before MOV EBP,sys
    demo = (build.HERE / "twice.fth").read_bytes()
    if len(demo) > 512:
        raise AssertionError("the demo no longer fits in one source sector")
    with guest(folder, build.prefix(first, demo)) as qemu:
        stop_at(qemu, halt)
        if read(qemu, 0xB8F00, 4)[::2] != b"42":
            raise AssertionError("twice.fth did not write 42 to the VGA screen")
    # Cross a disk sector inside a comment, then inside a 255-byte name.
    # Check early binding, name lookup before numbers, carry and wraparound.
    name = b"z" * 255
    text = (b" " * 508 + b"\\ ignore this\n").ljust(1010) + b": " + name + b" 4294967295 ; "
    text += name + b""" 1 + 4096 !
        : x 18446744073709551615 ; : old x ; : x 1 ; x old + 4104 !
        : 42 9223372036854775808 ; 42 4112 !
        18446744073709551621 4120 !
    """
    with guest(folder, build.prefix(first, text)) as qemu:
        stop_at(qemu, halt)
        expected = (2**32, 0, 2**63, 5)
        if read(qemu, 4096, 32) != b"".join(n.to_bytes(8, "little") for n in expected):
            raise AssertionError("unexpected sector arithmetic or lookup")
    print("sector wrote 42 to VGA and passed the 64-bit cell and lookup checks")


def check_call(data, names, caller, callee):
    # PUSH 0 and CALL rel32 occupy seven bytes. The offset starts at byte 3.
    address = names[caller]
    start = address - snapshot.BASE
    for i in range(64):
        if data[start+i:start+i+3] == b"\x6a\x00\xe8":
            delta = int.from_bytes(data[start+i+3:start+i+7], "little", signed=True)
            if address + i + 7 + delta == names[callee]:
                return
    raise AssertionError(f"missing call from {caller} to {callee}")


def check_sector_add(qemu, target, body):
    # cell[] ends in a seven-byte call to + followed by RET 4.
    after = target + len(body) - 3
    if body[-10:-7] != b"\x6a\x00\xe8" or body[-3:] != b"\xc2\x04\x00":
        raise AssertionError("expected a call and return at the end of cell[]")
    add = after + int.from_bytes(body[-7:-3], "little", signed=True)
    if not 0x7C00 <= add < 0x7E00 or read(qemu, add - 2, 2) != b"\x01+":
        raise AssertionError("cell[] no longer calls + in the boot sector")
    stop_at(qemu, add)
    registers = bytes.fromhex(packet(qemu, "g"))
    sp = snapshot.number(registers[56:64])
    if snapshot.number(read(qemu, sp, 8)) != after:
        raise AssertionError("the return address in + does not point back into cell[]")
    return add


def check_dictionary(folder, demo):
    kernel, gate = model.images()
    build.pinned("kernel.bin", kernel)
    with guest(folder, demo) as qemu:
        # Stop before the gate loads the data selector. Loading it changes
        # the accessed bit in the kernel's descriptor table.
        stop_at(qemu, model.GATE)
        for address, expected in [(model.START, kernel), (model.GATE, gate)]:
            if read(qemu, address, len(expected)) != expected:
                raise AssertionError(f"guest differs from assembler model at {address:#x}")
        print(f"RAM matches the model's {len(kernel)} kernel and {len(gate)} gate bytes")
        base = snapshot.BASE
        size = snapshot.number(read(qemu, 0x9704, 4)) - base
        resident = read(qemu, base, size)
        words = snapshot.words(resident)
        if snapshot.counter(resident, words) != 0:
            raise AssertionError("runs must start at zero")
        check_call(resident, words, "token", "key")
        check_call(resident, words, "enter", "resume")
        # LATEST still includes the temporary assembler. Follow its links too.
        latest = read(qemu, 0x8059008, 8)
        here = snapshot.number(read(qemu, 0x8059010, 8))
        full = read(qemu, base, here - base) + latest
        assembler = snapshot.words(full)
        check_call(full, assembler, "modrm,", "cell[]")
        target = words["cell[]"]
        if assembler["cell[]"] != target:
            raise AssertionError("assembler shadowed the library definition")
        # swap, literal 8, *, +, RET 4
        body = read(qemu, target, 7 + 17 + 7 + 7 + 3)
        for job in (1, 2):
            stop_at(qemu, target)
            data = read(qemu, base, size)
            if snapshot.counter(data, words) != job or read(qemu, target, len(body)) != body:
                raise AssertionError(f"unexpected dictionary state in job {job}")
            add = check_sector_add(qemu, target, body)
        print(f"both jobs called cell[] at {target:#x} and + at {add:#x}, runs went 0 -> 1 -> 2")
    # Confirm a real call during kernel assembly on a fresh boot of the same disk.
    with guest(folder, demo) as qemu:
        stop_at(qemu, target)
        if read(qemu, target, len(body)) != body or read(qemu, model.START, 1) != kernel[:1]:
            raise AssertionError("unexpected cell[] during kernel assembly")
        check_sector_add(qemu, target, body)
        stop_at(qemu, model.GATE)
    print("observed the same cell[] and + before the kernel started")


def main(folder):
    first = build.sector(folder)
    build.pinned("sector.bin", first)
    check_llvm(folder, first)
    asm_check.check()
    check_sector(folder, first)
    prefix = build.prefix(first, build.source())
    demo = build.demo(prefix)
    check_dictionary(folder, demo)
    build.run(demo)
    check_retries(folder, prefix)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        main(Path(tmp))

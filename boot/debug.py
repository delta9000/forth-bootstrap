"""Observe a disposable QEMU guest over its private GDB pipe."""

from contextlib import contextmanager
import os
import select
import subprocess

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


def breakpoint_at(qemu, address, enable):
    """Hardware breakpoints leave the guest instructions untouched."""
    command = "Z1" if enable else "z1"
    if packet(qemu, f"{command},{address:x},1") != "OK":
        raise RuntimeError("QEMU refused a hardware breakpoint")


def resume(qemu):
    if not packet(qemu, "c").startswith(("T05", "S05")):
        raise RuntimeError("expected a breakpoint")
    # RIP follows the sixteen general registers in QEMU's x86_64 packet.
    regs = bytes.fromhex(packet(qemu, "g"))
    return snapshot.number(regs[128:136]), regs


def stop_at(qemu, address):
    breakpoint_at(qemu, address, True)
    actual, _ = resume(qemu)
    if actual != address:
        raise RuntimeError(f"stopped at {actual:#x}, expected {address:#x}")
    breakpoint_at(qemu, address, False)


def read(qemu, start, size):
    data = bytearray()
    for offset in range(0, size, 1024):
        length = min(size - offset, 1024)
        reply = packet(qemu, f"m{start+offset:x},{length:x}")
        data.extend(bytes.fromhex(reply))
    if len(data) != size:
        raise RuntimeError(f"short read at {start:#x}")
    return bytes(data)

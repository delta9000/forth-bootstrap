"""Follow the dictionary links exported by a live Forth boot."""

from pathlib import Path
import sys

BASE = 0x30000


def number(data):
    return int.from_bytes(data, "little")


def words(data):
    """Map names to executable addresses, newest definition first."""
    head = number(data[-8:])
    names = {}
    while head >= BASE:
        pos = head - BASE
        if not 4 <= pos < len(data) - 10 or data[pos] > 1:
            raise ValueError(f"invalid resident header at {head:#x}")
        start = pos + 2
        end = start + data[pos + 1]
        if not start < end < len(data) - 8:
            raise ValueError(f"invalid name at {head:#x}")
        names.setdefault(data[start:end].decode("ascii"), BASE + end)
        previous = number(data[pos - 4:pos])
        if previous >= head:
            raise ValueError("dictionary link must go backwards")
        head = previous
    if not 0x7C00 <= head < 0x7E00:
        raise ValueError("the oldest word must link back into the sector")
    return names


def counter(data, names):
    # variable builds a 21-byte body that pushes the address after RET 4.
    start = names["runs"] - BASE
    address = BASE + start + 21
    if number(data[start + 9:start + 13]) != address or data[start + 18:start + 21] != b"\xc2\x04\0":
        raise ValueError("runs is not a variable")
    return number(data[start + 21:start + 29])


def exported(out):
    with (out / "disk.img").open("rb") as disk:
        for path in (out / "export.list").read_text().splitlines():
            kind, length, actual = disk.readline(512).decode("ascii").split()
            if kind != "src" or path != actual or not length.isdecimal():
                raise ValueError(f"bad export record for {path}")
            if path == "/seed-forth":
                if not 8 <= int(length) <= 65536:
                    raise ValueError("invalid resident dictionary size")
                return disk.read(int(length))
            disk.seek(int(length), 1)
    raise ValueError("missing resident dictionary")


def verify(out):
    data = exported(out)
    names = words(data)
    count = counter(data, names)
    # The shell invokes Forth once for kaem. Each later call appears in its job.
    job = (out / "one-boot.kaem").read_text().splitlines()
    expected = 1 + sum(line.startswith("/seed-forth ") for line in job)
    if expected != 15 or count != expected:
        raise ValueError(f"resident runs = {count}, expected all 15 jobs")
    (out / "resident.bin").write_bytes(data)
    print(f"resident Forth: {count} jobs, cell[] at {names['cell[]']:#x}, "
          f"{len(data)} dictionary bytes")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))

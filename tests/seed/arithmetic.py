"""Check the eight bytes of interpreted and compiled results against Python.

    python3 -I tests/seed/arithmetic.py [qemu-i386] ./seed-forth
"""
import random
import subprocess
import sys
import tempfile
from pathlib import Path

MASK = (1 << 64) - 1
# Store and write the whole cell, so a faulty / cannot affect the display.
PRINT = ": .8 state 400 + ! 1 state 400 + 8 0 0 0 4 syscall6 drop ;\n"


def pairs():
    edges = [0, 1, 2, 3, MASK - 1, MASK]
    for bit in (31, 32, 63):
        edges.extend([(1 << bit) + d for d in (-1, 0, 1)])
    for a in edges:
        for b in edges:
            yield a, b

    # Uniform 64-bit pairs mostly give tiny quotients. Cover every divisor
    # width and both sides of an exact multiple as well.
    rng = random.Random(0)
    for width in range(1, 65):
        for _ in range(4):
            b = rng.randrange(1 << (width - 1), 1 << width)
            yield rng.getrandbits(64), b
            multiple = b * rng.randint(1, MASK // b)
            for d in (-1, 0, 1):
                yield (multiple + d) & MASK, b


def vectors():
    for n in (0, 1 << 32, 1 << 63, MASK, MASK + 1, MASK + 2, 10**255 - 1):
        yield str(n), n & MASK
    for a, b in pairs():
        yield f"{a} {b} *", (a * b) & MASK
        if b:
            yield f"{a} {b} /", a // b


def check(command):
    cases = list(vectors())
    body = "".join(f"{expr} .8\n" for expr, _ in cases)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "case.fth"
        for mode, code in [("interpreted", body), ("compiled", f": run\n{body}; run\n")]:
            path.write_text(PRINT + code, encoding="ascii")
            result = subprocess.run([*command, path], capture_output=True, timeout=60, check=True)
            if result.stderr:
                raise SystemExit(f"{mode} wrote to stderr: {result.stderr!r}")
            out = result.stdout
            for i, (expr, want) in enumerate(cases):
                got = out[8 * i : 8 * (i + 1)]
                if len(got) != 8:
                    raise SystemExit(f"{mode} {expr} returned only {len(got)} bytes")
                value = int.from_bytes(got, "little")
                if value != want:
                    raise SystemExit(f"{mode} {expr} expected {want:#018x}, got {value:#018x}")
            if len(out) != 8 * len(cases):
                raise SystemExit(f"{mode} produced extra output")
            print(f"{mode} passed {len(cases)} full-cell comparisons")


if __name__ == "__main__":
    check(sys.argv[1:] or ["./seed-forth"])

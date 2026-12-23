"""Check the boot assembler independently of the sector's native compiler.

Execute just the Forth subset used from assemble.fth through gate.fth.
Cells are unsigned 64-bit values. Keep the output separate from scratch
cells so that even a one-byte gap or overlap in either pass is an error.
"""

import operator
from pathlib import Path
import re


HERE = Path(__file__).resolve().parent
START, END, GATE = 0x7E00, 0x8C0D, 0xA100
INPUT, SOURCE_START, SECOND = 0x8059020, 0x9730, 0x9738
# Only two input positions matter to mark and resolve. Model them with
# symbolic offsets instead of the reader's pointers into the disk text.
KERNEL_TEXT, GATE_TEXT = 1, 2
CURSOR = 0x9820
OPERANDS = range(0x9800, CURSOR, 8)
LABELS = range(0x9A00, GATE, 8)
MASK = (1 << 64) - 1
BINARY = {"+": operator.add, "-": operator.sub, "*": operator.mul,
          "/": operator.floordiv, "and": operator.and_,
          "cell[]": lambda index, base: base + 8 * index}


class Assembler:
    def __init__(self):
        self.words = {}
        self.stack = []
        self.cells = {INPUT: KERNEL_TEXT}
        self.entry = None
        self.begin(START, first=True)

    def begin(self, origin, first=False):
        self.origin = origin
        self.first = first
        self.image = bytearray()
        self.labels = {}
        for address in OPERANDS:
            self.cells.pop(address, None)

    def fetch(self, address):
        if address in self.cells:
            return self.cells[address]
        # Only forward references in the discarded first image may use
        # a placeholder. Pass two must find an actual label definition.
        if self.first and address in LABELS:
            return 0
        raise ValueError(f"uninitialized cell at {address:X}")

    def store(self, address, value):
        if address in LABELS:
            if self.origin != START or value != self.fetch(CURSOR):
                raise ValueError(f"invalid label address {value:X}")
            if address in self.labels:
                raise ValueError(f"duplicate label slot {address:X}")
            self.labels[address] = value
        elif address not in OPERANDS and address not in (INPUT, SOURCE_START, SECOND, CURSOR):
            raise ValueError(f"unexpected cell store at {address:X}")
        self.cells[address] = value

    def execute(self, body):
        s = self.stack
        for word in body:
            if self.entry is not None:
                raise ValueError("unexpected word after gate execute")
            if word in self.words:
                # Inspect the full displacement before c, truncates it.
                if word == "rel8," and not self.first:
                    target = self.fetch(s[-1])
                    pc = self.fetch(CURSOR)
                    if not -128 <= target - (pc + 1) <= 127:
                        raise ValueError(f"short branch at {pc - 1:X} cannot reach {target:X}")
                self.execute(self.words[word])
            elif word in BINARY:
                b, a = s.pop(), s.pop()
                s.append(BINARY[word](a, b) & MASK)
            elif word == "dup":
                s.append(s[-1])
            elif word == "swap":
                s[-1], s[-2] = s[-2], s[-1]
            elif word == "1+":
                s[-1] = (s[-1] + 1) & MASK
            elif word == "1-":
                s[-1] = (s[-1] - 1) & MASK
            elif word == "0=":
                s[-1] = MASK if s[-1] == 0 else 0
            elif word == "?exit":
                if s.pop():
                    return
            elif word == "input":
                s.append(INPUT)
            elif word == "@":
                s.append(self.fetch(s.pop()))
            elif word == "!":
                self.store(s.pop(), s.pop())
            elif word == "c!":
                address = s.pop()
                if address != self.origin + len(self.image):
                    raise ValueError(f"nonsequential output at {address:X}")
                if self.origin == START and address >= END:
                    raise ValueError(f"kernel output exceeded {END - 1:X}")
                self.image.append(s.pop() & 255)
            elif word == "execute":
                self.entry = s.pop()
            elif re.fullmatch(r"\$[0-9a-fA-F]+", word):
                s.append(int(word[1:], 16) & MASK)
            elif re.fullmatch(r"-?[0-9]+", word):
                s.append(int(word) & MASK)
            else:
                raise ValueError(f"unknown word {word!r}")

    def run(self, name):
        path = HERE / f"{name}.fth"
        body = None
        for line, text in enumerate(path.read_text().splitlines(), 1):
            tokens = iter(text.split())
            for word in tokens:
                if word == "\\":
                    break
                try:
                    if word == ":":
                        key = next(tokens, None)
                        if body is not None or not key or key in self.words:
                            raise ValueError("invalid or repeated definition")
                        self.words[key] = body = []
                    elif word == ";":
                        if body is None:
                            raise ValueError("stray semicolon")
                        body = None
                    elif body is not None:
                        body.append(word)
                    else:
                        self.execute([word])
                except (IndexError, ValueError) as exc:
                    reason = "stack underflow" if isinstance(exc, IndexError) else str(exc)
                    raise ValueError(f"{path.name}:{line}: {word}: {reason}") from None
        if body is not None or self.stack:
            raise ValueError(f"{path.name}: unfinished definition or unbalanced stack")

    def kernel_pass(self):
        if self.fetch(SECOND) != (0 if self.first else 1) or self.fetch(CURSOR) != START:
            raise ValueError("unexpected pass flag or initial cursor")
        self.run("kernel")
        if self.fetch(CURSOR) != END or len(self.image) != END - START:
            raise ValueError(f"kernel did not cover {START:X}..{END - 1:X}")
        self.cells[INPUT] = GATE_TEXT
        self.run("handoff")
        expected = KERNEL_TEXT if self.first else GATE_TEXT
        if self.fetch(SECOND) != 1 or self.fetch(INPUT) != expected:
            raise ValueError("expected a single rewind to the kernel source")
        return self.labels


def images() -> tuple[bytes, bytes]:
    """Assemble the kernel twice, then the jump back to real mode."""
    m = Assembler()
    m.run("assemble")
    m.run("x86")
    m.run("passes")
    labels = m.kernel_pass()
    m.begin(START)
    if labels != m.kernel_pass():
        raise ValueError("label addresses changed between passes")
    kernel = bytes(m.image)
    m.begin(GATE)
    m.run("gate")
    if m.entry != GATE or not m.image or m.fetch(CURSOR) != GATE + len(m.image):
        raise ValueError("expected to execute the assembled gate")
    return kernel, bytes(m.image)


def assemble() -> bytes:
    """Return the kernel before the gate sets the GDT data segment's accessed bit."""
    return images()[0]

"""Model the Forth in sector.s. Source byte zero is the start of LBA 1."""
import operator
import re

START, END = 0x7E00, 0x8F46
SCRATCH, DICTIONARY = 0x9000, 0x9800
CURSOR, SECOND = 0x9600, 0x9602

BINARY = {"+": operator.add, "-": operator.sub, "*": operator.mul,
          "nand": lambda a, b: ~(a & b)}
PRIMITIVES = set(BINARY) | set("dup drop swap over @ ! c@ c! emit clear seek ?exit go".split())


class Machine:
    def __init__(self, verify=False):
        self.verify = verify
        self.seeks = 0
        self.words = {}
        self.here = self.high_water = DICTIONARY
        self.stack = []
        self.memory = bytearray(65536)
        self.written = bytearray(65536)
        # The initial REP STOSW makes forward references read as zero.
        self.store(SCRATCH, bytes(DICTIONARY - SCRATCH))
        self.output = bytearray()
        self.entry = None
        self.max_depth = 0
        self.steps = 0
        self.labels = [{}, {}]

    def store(self, address, data):
        end = address + len(data)
        if address < 0 or end > 65536:
            raise ValueError("store across segment boundary")
        if self.verify and not (START <= address and end <= END or
                                SCRATCH <= address and end <= DICTIONARY):
            raise ValueError(f"store outside image or scratch at {address:04X}")
        self.memory[address:end] = data
        self.written[address:end] = b"\1" * len(data)

    def read(self, address, size):
        end = address + size
        if address < 0 or size < 0 or end > 65536 or 0 in self.written[address:end]:
            raise ValueError(f"uninitialized read at {address:04X} ({size} bytes)")
        return self.memory[address:end]

    def check_call(self, word):
        # Look at each operand before the assembler can truncate it.
        if word is self.words.get("label"):
            slot = self.stack[-1]
            labels = self.labels[self.seeks]
            if slot in labels:
                raise ValueError(f"duplicate label slot {slot:04X}")
            labels[slot] = self.read(CURSOR, 2)
        elif self.seeks and word is self.words.get("rel8,"):
            target = int.from_bytes(self.read(self.stack[-1], 2), "little")
            pc = int.from_bytes(self.read(CURSOR, 2), "little")
            if not -128 <= target - (pc + 1) <= 127:
                raise ValueError(f"short branch at {pc - 1:04X} cannot reach {target:04X}")

    def check_pass(self):
        if self.seeks and self.labels[0] != self.labels[1]:
            raise ValueError("label addresses changed between passes")
        if self.stack or self.output:
            raise ValueError("expected an empty stack and no output")
        if int.from_bytes(self.read(CURSOR, 2), "little") != END:
            raise ValueError(f"cursor did not reach {END:04X}")
        if self.read(SECOND, 2) != b"\x01\x00":
            raise ValueError("second pass flag is not 1")
        return bytes(self.read(START, END - START))

    def reserve(self, count, temporary=False):
        # Count native code bytes even though Python executes word lists.
        end = self.here + count
        self.high_water = max(self.high_water, end)
        if end >= 65536:
            raise ValueError("dictionary or token wraps DI")
        if not temporary:
            self.here = end

    def tokens(self, sector):
        start = (sector - 1) * 512
        if start < 0 or start > len(self.source):
            raise ValueError(f"sector {sector} outside source")
        first = 1 + self.source.count(b"\n", 0, start)
        for line, text in enumerate(self.source[start:].split(b"\n"), first):
            for token in re.findall(rb"[^\x01-\x20]+", text):
                if b"\0" in token or len(token) > 63:
                    raise ValueError(f"line {line}: NUL or token longer than 63 bytes")
                if self.here >= 0xffc0:
                    raise ValueError(f"line {line}: insufficient token space")
                self.reserve(len(token) + 1, temporary=True)
                if token == b"\\":
                    if b"\0" in text:
                        raise ValueError(f"line {line}: NUL in comment")
                    break
                yield line, token.decode("latin1")

    def resolve(self, token):
        if token in self.words:
            return self.words[token]
        if token in PRIMITIVES:
            return token
        if not re.fullmatch("[0-9A-F]+", token):
            raise ValueError("unknown word")
        value = int(token, 16)
        if value > 0xffff:
            raise ValueError("number exceeds FFFF")
        return value

    def execute(self, word):
        s = self.stack
        frames = [iter([word])]
        while frames:
            self.steps += 1
            if self.steps > 5_000_000:
                raise ValueError("instruction limit exceeded")
            op = next(frames[-1], None)
            if op is None:
                frames.pop()
            elif isinstance(op, list):
                if self.verify:
                    self.check_call(op)
                frames.append(iter(op))
            elif isinstance(op, int):
                s.append(op)
            elif op in BINARY:
                b, a = s.pop(), s.pop()
                s.append(BINARY[op](a, b) & 0xffff)
            elif op == "dup":
                s.append(s[-1])
            elif op == "drop":
                s.pop()
            elif op == "swap":
                s[-1], s[-2] = s[-2], s[-1]
            elif op == "over":
                s.append(s[-2])
            elif op in ("@", "c@"):
                data = self.read(s.pop(), 2 if op == "@" else 1)
                s.append(int.from_bytes(data, "little"))
            elif op in ("!", "c!"):
                address, value = s.pop(), s.pop()
                data = value.to_bytes(2, "little")
                self.store(address, data if op == "!" else data[:1])
            elif op == "emit":
                self.output.append(s.pop() & 0xff)
            elif op == "clear":
                self.words.clear()
                self.here = DICTIONARY
            elif op == "seek":
                sector = s.pop()
                if self.verify:
                    if self.seeks or sector != 1:
                        raise ValueError("expected a single rewind to sector 1")
                    self.check_pass()
                    # Require pass two to rewrite every byte. Keep label slots.
                    self.written[START:END] = bytes(END - START)
                self.seeks += 1
                self.stream = self.tokens(sector)
            elif op == "?exit":
                if len(frames) == 1:
                    raise ValueError("?exit outside definition")
                if s.pop():
                    frames.pop()
            elif op == "go":
                self.entry = s.pop()
                return
            self.max_depth = max(self.max_depth, len(s))

    def run(self, source: bytes):
        self.source = source
        self.stream = self.tokens(1)
        body = None
        while self.entry is None:
            item = next(self.stream, None)
            if item is None:
                if body is not None:
                    raise ValueError(f"unfinished definition of {name!r}")
                break
            line, token = item
            try:
                if token == ":":
                    if body is not None:
                        raise ValueError("nested definition")
                    self.reserve(2)  # previous header
                    _, name = next(self.stream, (None, None))
                    if name in (None, ":", ";"):
                        raise ValueError("missing name")
                    self.reserve(len(name) + 1)
                    # Publish before compiling so a word can call itself.
                    self.words[name] = body = []
                elif token == ";":
                    if body is None:
                        raise ValueError("stray semicolon")
                    self.reserve(1)  # RET
                    body = None
                elif body is None:
                    self.execute(self.resolve(token))
                else:
                    word = self.resolve(token)
                    # CALL rel16, followed for a literal by MOV BX, imm16.
                    self.reserve(6 if isinstance(word, int) else 3)
                    body.append(word)
            except IndexError:
                raise ValueError(f"line {line}, {token!r}: stack underflow") from None
            except ValueError as error:
                raise ValueError(f"line {line}, {token!r}: {error}") from None
        return self


def assemble(source: bytes) -> bytes:
    """Check both passes of the boot assembler and return the handoff image."""
    if not source or not 1 <= source[-1] <= 32:
        raise ValueError("boot source needs a final token delimiter")
    m = Machine(verify=True).run(source)
    if m.seeks != 1 or m.entry != START or next(m.stream, None) is not None:
        raise ValueError("expected two passes ending with 7E00 go")
    return m.check_pass()

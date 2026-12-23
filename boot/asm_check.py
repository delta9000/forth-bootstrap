#!/usr/bin/env python3
"""Compare the hand-written i386 bytes in boot Forth with GNU as.

Assemble each code: word as a unit so local branches reach their labels.
Check the targets of ] name [ calls in source order. The Forth compiler
supplies the addresses, so use zero displacements to preserve call sizes.
"""

from pathlib import Path
import re
import struct
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
FILES = ("primitives.fth", "reader.fth", "resume.fth")
EXPECTED_CALLS = {"token": ["key", "too-long"], "enter": ["resume"]}
CALL = "push 0; call .+5"
CALL_BYTES = bytes.fromhex("6a 00 e8 00 00 00 00")


def words(path):
    """Read the contiguous byte lines after each code: header."""
    def finish_word():
        expected = EXPECTED_CALLS.get(name, [])
        if calls != expected:
            raise ValueError(f"{header}: {name} expected calls {expected}, got {calls}")
        return name, rows

    name = None
    for number, line in enumerate(path.read_text().splitlines(), 1):
        code, _, comment = line.partition("\\")
        tokens = code.split()
        if not tokens:
            continue
        where = f"{path.name}:{number}"
        if name and tokens[0] in ("code:", ":", "state", "'"):
            yield finish_word()
            name = None
        if tokens[0] == "code:":
            if len(tokens) != 2:
                raise ValueError(f"{where}: expected code: and a name")
            header, name = where, tokens[1]
            rows, calls = [], []
            continue
        if name is None:
            if tokens[0] == "]":
                raise ValueError(f"{where}: inline call outside a code: word")
            if "c{" in tokens or tokens[0].isdigit() and "c," in tokens:
                raise ValueError(f"{where}: bytes outside a code: word")
            continue
        if tokens[0] == "]":
            if len(tokens) != 3 or tokens[2] != "[":
                raise ValueError(f"{where}: expected ] name [ in {name}")
            calls.append(tokens[1])
            rows.append((where, CALL_BYTES, CALL))
            continue
        try:
            if tokens[0] == "c{" and tokens[-1] == "}" and len(tokens) > 2:
                data = bytes.fromhex(" ".join(tokens[1:-1]))
            elif re.fullmatch(r"(?:[0-9]+ c, )*[0-9]+ c,", " ".join(tokens)):
                data = bytes(int(value) for value in tokens[::2])
            else:
                raise ValueError(f"malformed byte line in {name}")
        except ValueError as exc:
            raise ValueError(f"{where}: {exc}") from exc
        instruction = comment.strip()
        if not re.fullmatch(r"(?:[0-9]+:\s*)?[a-zA-Z][^;#]*", instruction):
            raise ValueError(f"{where}: expected one instruction in the comment")
        rows.append((where, data, instruction))
    if name:
        yield finish_word()


def assemble(rows, folder):
    # Append an offset table to the code. This catches even a byte moved
    # onto a neighbouring line without changing the word's overall bytes.
    source = [".intel_syntax noprefix", ".code32"]
    for i, (_, _, instruction) in enumerate(rows):
        source.append(f".L{i}: {instruction}")
    count = len(rows) + 1
    source.append(f".L{len(rows)}:")
    source.extend(f".long .L{i}" for i in range(count))
    obj, image = folder / "word.o", folder / "word.bin"
    subprocess.run(["as", "--32", "--fatal-warnings", "-o", obj],
                   input="\n".join(source) + "\n", text=True, check=True)
    subprocess.run(["ld", "-m", "elf_i386", "-Ttext", "0", "-e", "0",
                    "--oformat", "binary", "-o", image, obj], check=True)
    data = image.read_bytes()
    offsets = struct.unpack_from(f"<{count}I", data, -4 * count)
    return data, offsets


def check():
    lines = size = 0
    seen = set()
    with tempfile.TemporaryDirectory() as tmp:
        for filename in FILES:
            groups = list(words(HERE / filename))
            if not groups:
                raise ValueError(f"{filename}: no code: words")
            for name, rows in groups:
                if name in EXPECTED_CALLS and name in seen:
                    raise ValueError(f"{filename}: duplicate code: {name}")
                seen.add(name)
                if not rows:
                    raise ValueError(f"{filename}: empty code: {name}")
                data, offsets = assemble(rows, Path(tmp))
                for (where, fixed, instruction), start, end in zip(rows, offsets, offsets[1:]):
                    got = data[start:end]
                    if fixed != got:
                        raise ValueError(f"{where}: {name}+{start:#x} {instruction}: "
                                         f"Forth has {fixed.hex(' ')}, GNU as gives {got.hex(' ')}")
                    if instruction != CALL:
                        lines += 1
                        size += len(fixed)
    for name in EXPECTED_CALLS:
        if name not in seen:
            raise ValueError(f"missing code: {name}")
    print(f"GNU as agrees with {lines} instructions ({size} explicit bytes) in boot Forth")


if __name__ == "__main__":
    check()

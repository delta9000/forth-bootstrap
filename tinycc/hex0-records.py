#!/usr/bin/env python3
"""Hash the files of a builder-hex0 record stream on a disk image.

    python3 -I tinycc/hex0-records.py DISK SECTOR [--strict EXPORT.LIST]

Reads "src SIZE PATH\\n" records (and the SIZE bytes after each) from
sector SECTOR of DISK until the first line that is not one, and prints
`sha256  PATH` for every record with SIZE > 0, then that line as
`# end: LINE`.  With --strict, require one nonempty file per listed
path, in order, then exactly "end\\n".  The rest of the disk can still
contain bytes from before the export.
"""
import argparse
import hashlib
import sys

parser = argparse.ArgumentParser()
parser.add_argument("disk")
parser.add_argument("sector", type=int)
parser.add_argument("--strict", metavar="EXPORT.LIST")
args = parser.parse_args()
if args.sector < 0:
    parser.error("sector must be nonnegative")
expected = None
if args.strict is not None:
    with open(args.strict, encoding="ascii") as f:
        expected = f.read().splitlines()
    if not expected or "" in expected:
        sys.exit(f"{args.strict}: missing export path")
    if len(set(expected)) != len(expected):
        sys.exit(f"{args.strict}: duplicate export path")

with open(args.disk, "rb") as f:
    img = f.read()
off = args.sector * 512
hashes = []
while True:
    nl = img.find(b"\n", off)
    if nl < 0:
        sys.exit(f"missing or incomplete record header at byte {off}")
    line = img[off:nl].decode("ascii", "replace")
    parts = line.split(" ", 2)
    record = len(parts) == 3 and parts[0] == "src" and parts[1].isdigit()
    if expected is not None:
        if len(hashes) == len(expected):
            if line != "end":
                sys.exit(f"expected end after {len(hashes)} exports, got {line[:80]!r}")
            break
        path = expected[len(hashes)]
        if not record or parts[2] != path or parts[1].startswith("0"):
            sys.exit(f"expected a nonempty export for {path}, got {line[:80]!r}")
    elif not record:
        break
    try:
        n = int(parts[1])
    except ValueError:
        sys.exit(f"invalid record size at byte {off}")
    off = nl + 1
    if n > len(img) - off:
        sys.exit(f"short read for {parts[2]}: expected {n} bytes, got {len(img) - off}")
    if n:
        hashes.append(f"{hashlib.sha256(img[off:off + n]).hexdigest()}  {parts[2]}")
    off += n
for entry in hashes:
    print(entry)
print(f"# end: {line[:80]}")

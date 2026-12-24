#!/usr/bin/env bash
# The BIOS sector, the shared library and the C compiler through TinyCC.
# No host Forth or 32-bit Linux support is needed for these checks.
set -euo pipefail
cd "$(dirname "$0")"

usage() { echo "usage: ./check-all.sh [--forth | --hex0]" >&2; exit 2; }
[ "$#" -le 1 ] || usage
case ${1:-} in
    ""|--forth) ;;
    --hex0) exec tests/builder-hex0/check-all.sh ;;
    *) usage ;;
esac

tests/tinycc/one-boot-check.sh --probe
python3 -I tests/tinycc/records-test.py
python3 -I tests/tinycc/disk-test.py
python3 -I tests/forth/asm-check.py
python3 -I tests/cc/asm-check.py
python3 boot/test.py
./test.sh
exec tests/tinycc/one-boot-check.sh

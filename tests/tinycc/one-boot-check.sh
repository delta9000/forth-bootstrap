#!/usr/bin/env bash
# Boot the 512-byte Forth sector, then compare all 32 exports with
# the published digests and local pins. --forth remains an alias.
#
#     tests/tinycc/one-boot-check.sh --probe
#     tests/tinycc/one-boot-check.sh
#     tests/tinycc/one-boot-check.sh --hex0    (appendix comparison)
#
# The kernel resumes the resident Forth with its library already loaded.
# The first job in /boot/start.fth compiles kaem. /kaem.run tells Forth
# to build the tools and first TinyCC, then TinyCC builds its successors.
# On this route /seed-forth exposes the resident dictionary at $30000.
# Its digest and saved state are checked against boot/pins.sha256 and
# the 15 expected calls.
#
# In the comparison boot the guest assembles a standalone /seed-forth,
# then reads the library and the first job together. Only the /seed-forth
# pin differs. See APPENDIX.md for prerequisites and the disk layout.
set -euo pipefail
cd "$(dirname "$0")/../.."

IN=build-out/tinycc-inputs
OUT=build-out/boot/tinycc
LB=live-bootstrap-a49273cbb5c381b851198bc1e53c294702f4f7c9
BH=builder-hex0-a2781242d19e6be891b453d8fa827137ab5db31a
HEX0=vendor/stage0-posix/bootstrap-seeds/POSIX/AMD64/hex0-seed
QEMU=${QEMU:-qemu-system-x86_64}

route=Forth
archives=(tcc-0.9.26.tar.gz mes-0.28.tar.gz "$LB.tar.gz")
case ${1:-} in
    --forth) shift ;;
    --hex0)
        shift
        route=builder-hex0
        OUT=build-out/tinycc/one-boot
        archives+=("$BH.tar.gz")
        ;;
esac
if [ "$#" -gt 1 ] || { [ "$#" = 1 ] && [ "$1" != --probe ]; }; then
    echo "usage: $0 [--forth | --hex0] [--probe]" >&2
    exit 2
fi
if [ "$route" = Forth ]; then
    QEMU_ACCEL=${QEMU_ACCEL:-tcg}
else
    QEMU_ACCEL=${QEMU_ACCEL:-kvm}
fi

probe() {
    for source in vendor/stage0-posix/{M2libc/bootstrappable.h,mescc-tools-extra/untar.c} \
                  vendor/mescc-tools/{M2libc/bootstrappable.h,Kaem/kaem.c}; do
        [ -f "$source" ] || { echo "missing submodule source: $source"; return 1; }
    done
    if [ "$route" = Forth ]; then
        for tool in as ld sha256sum; do
            command -v "$tool" >/dev/null || { echo "missing: $tool"; return 1; }
        done
    else
        [ -x "$HEX0" ] || { echo "missing: $HEX0 (the vendor/stage0-posix submodule)"; return 1; }
    fi
    command -v "$QEMU" > /dev/null || { echo "missing: $QEMU"; return 1; }
    command -v python3 > /dev/null || { echo "missing: python3"; return 1; }
    if [ "$route" != Forth ] && [ -n "${I386_RUNNER:-}" ]; then
        command -v "$I386_RUNNER" >/dev/null || { echo "missing: $I386_RUNNER"; return 1; }
    fi
    case $QEMU_ACCEL in
        kvm) [ -w /dev/kvm ] || { echo "no KVM (/dev/kvm), try QEMU_ACCEL=tcg"; return 1; } ;;
        tcg) ;;
        *) echo "QEMU_ACCEL must be kvm or tcg"; return 1 ;;
    esac
    for a in "${archives[@]}"; do
        [ -f "$IN/$a" ] || { echo "missing $IN/$a (python3 tools/fetch-archives.py $IN/$a)"; return 1; }
    done
}
if [ "${1:-}" = --probe ]; then
    probe
    exit
fi
why=$(probe) || { echo "one-boot-check: cannot run: $why" >&2; exit 1; }
fail() { echo "one-boot-check: FAIL: $*" >&2; exit 1; }
pin() { sed -n "s|^\([0-9a-f]\{64\}\)  $1\$|\1|p" tests/pins/tinycc.sha256; }

rm -rf "$OUT"
mkdir -p "$OUT"

# ---- on the host: prepare the disk, including the live-bootstrap job ----
if [ "$route" = Forth ]; then
    sha256sum -c tinycc/SOURCES
    python3 boot/build.py --out "$OUT" --prefix-only
    python3 -I tinycc/one-boot-disk.py "$OUT" "$OUT/prefix.bin"
    published="$OUT/published.sha256"
else
    tinycc/build-tools.sh | tail -1
    seed/build.sh > /dev/null
    sha256sum -c tests/pins/seed.sha256
    BIN=build-out/tinycc/bin
    runner=()
    if [ -n "${I386_RUNNER:-}" ]; then
        runner=("$(realpath -e "$(command -v "$I386_RUNNER")")")
    fi
    "${runner[@]}" "$BIN/sha256sum" --check tinycc/builder-hex0.SOURCES > /dev/null \
        || fail "$IN/$BH.tar.gz: sha256 differs from tinycc/builder-hex0.SOURCES"
    rm -rf "$IN/$BH"
    "${runner[@]}" "$BIN/ungz" --file "$IN/$BH.tar.gz" --output "$OUT/builder-hex0.tar" 2> /dev/null \
        || fail "ungz failed on $BH.tar.gz"
    (cd "$IN" && "${runner[@]}" ../tinycc/bin/untar --non-strict --file ../tinycc/one-boot/builder-hex0.tar \
        > /dev/null 2>&1) \
        || fail "untar failed on $BH.tar"
    "$HEX0" "$IN/$BH/builder-hex0-x86-stage1.hex0" "$OUT/stage1.bin"
    python3 -I tinycc/one-boot-disk.py "$OUT" "$OUT/stage1.bin" --hex0
    published="build-out/tinycc/lb/$LB/steps/tcc-0.9.26/tcc-0.9.26.x86.checksums"
fi

# ---- the boot ----
# A command that is not there stops the machine without ending QEMU, hence
# the timeout.
accel=(-enable-kvm -machine kernel-irqchip=split)
limit=600
if [ "$QEMU_ACCEL" = tcg ]; then
    accel=(-accel tcg -nic none)
    limit=3600
fi
rc=0
start=$(date +%s)
timeout "$limit" "$QEMU" "${accel[@]}" -m 4096M -smp 1 -drive file="$OUT/disk.img",format=raw \
    -no-reboot -nographic < /dev/null > "$OUT/boot.log" 2>&1 || rc=$?
echo "one-boot-check: the boot ($route) qemu exit $rc after $(($(date +%s) - start)) s"
[ "$rc" = 0 ] || { tail -20 "$OUT/boot.log" >&2; fail "the boot (log: $OUT/boot.log)"; }
tr -d '\r' < "$OUT/boot.log" > "$OUT/boot.txt"
# The shell prints each program and its argument on separate lines.
# Check the handoff before looking at the exported binaries. The kernel
# can print "Build finished." even after a failed command.
expected="/seed-forth
/boot/start.fth
/x86/bin/kaem
--verbose"
if [ "$route" = Forth ]; then
    if grep -axq hex0 "$OUT/boot.txt"; then fail "unexpected hex0 command"; fi
    handoff=$(sed -n '/^\/seed-forth$/,/^--verbose$/p' "$OUT/boot.txt")
else
    expected="hex0
/seed/000-seed.hex0 /seed-forth
$expected"
    handoff=$(sed -n '/^hex0$/,/^--verbose$/p' "$OUT/boot.txt")
fi
[ "$handoff" = "$expected" ] &&
    grep -aFq ' +> /seed-forth /boot/start.fth /tinycc/jobs/tool.fth ' "$OUT/boot.txt" \
    || fail "missing the first Forth job or a tool build under kaem (log: $OUT/boot.log)"
# The three archives in disk order, then live-bootstrap's second tcc check.
# The console wraps the long live-bootstrap file name just before "gz".
expected=$(awk '{print $2 ": OK"} NR == 1 {first=$2} END {print first ": OK"}' "$OUT/distfiles.SHA256SUM")
checks=$(sed -n '/^\/external\/distfiles\/live-bootstrap-.*\.tar\.$/{N;s/\n//;}; /: OK$/p' "$OUT/boot.txt")
[ "$checks" = "$expected" ] || fail "wrong archive checks in the boot (log: $OUT/boot.log)"
echo "one-boot-check: 4 archive checksums OK in the boot"
grep -aE '^(tcc version|Build finished)' "$OUT/boot.txt" || true

# ---- what the boot exported ----
python3 -I tinycc/hex0-records.py "$OUT/disk.img" 0 --strict "$OUT/export.list" > "$OUT/export.sha256" \
    || fail "invalid export stream (log: $OUT/boot.log)"
bad=0
checked=0
matched_upstream=0
check() {    # PATH WANT WORD NOTE: one line, WORD when PATH's sha256 is WANT
    local got
    got=$(awk -v path="$1" '$2 == path {print $1}' "$OUT/export.sha256")
    checked=$((checked + 1))
    if [ -n "$got" ] && [ "$got" = "$2" ]; then
        echo "  $3  $got  $1${4:+ ($4)}"
    else
        echo "  FAIL  ${got:-missing}  $1 (expected ${2:-nothing})"
        bad=$((bad + 1))
    fi
}
if [ "$route" = Forth ]; then
    echo "one-boot-check: the resident Forth dictionary at export time"
    resident=$(sed -n 's|^\([0-9a-f]\{64\}\)  resident\.bin$|\1|p' boot/pins.sha256)
    check /seed-forth "$resident" same "boot/pins.sha256 resident.bin"
else
    echo "one-boot-check: the Forth seed assembled in the boot"
    check /seed-forth "$(cut -d' ' -f1 tests/pins/seed.sha256)" same tests/pins/seed.sha256
fi
echo "one-boot-check: what Forth compiled in the boot, against tests/pins/tinycc.sha256"
check /x86/bin/kaem "$(pin tinycc/kaem)" "pin "
for t in ungz untar; do
    check /boot/$t "$(pin tinycc/bin-boot/$t)" "pin " "stage0-posix's source as published"
done
for t in $(sed -n 's|^/x86/bin/||p' "$OUT/export.list" | grep -vx kaem); do
    check /x86/bin/$t "$(pin tinycc/bin/$t)" "pin "
done
echo "one-boot-check: the boot's files against live-bootstrap's steps/tcc-0.9.26/tcc-0.9.26.x86.checksums"
# The first ten exports are the ten paths in the upstream manifest.
# A duplicated line must not displace the check for a different file.
diff -u <(head -n 10 "$OUT/export.list") <(awk '{print $2}' "$published") \
    || fail "the published checksums do not cover the first ten exports in order"
while read -r want path; do
    case $path in
        /usr/bin/tcc-mes)
            check $path "$(pin tinycc/tcc-first)" "pin " \
                "compiled by Forth; MesCC's is ${want:0:8}...; equals tests/pins/tinycc.sha256" ;;
        /usr/bin/tcc-boot0)
            check $path "$(pin tinycc/junction/usr/bin/tcc-boot0)" "pin " \
                "MesCC's is ${want:0:8}...; equals tests/pins/tinycc.sha256" ;;
        *) check "$path" "$want" same
           matched_upstream=$((matched_upstream + 1)) ;;
    esac
done < "$published"
echo "one-boot-check: what tcc-mes made in the boot, against tests/pins/tinycc.sha256"
for f in crt1.o crti.o crtn.o libc.a tcc/libtcc1.a libgetopt.a; do
    check /first/${f##*/} "$(pin tinycc/first/usr/lib/mes/$f)" "pin "
done
check /usr/bin/hex0-export "$(pin tinycc/first/usr/bin/hex0-export)" "pin "
[ "$checked" = 32 ] && [ "$matched_upstream" = 8 ] || fail "expected 32 checks including 8 published digests"
[ "$checked" = "$(wc -l < "$OUT/export.list")" ] || fail "$checked files compared, $(wc -l < "$OUT/export.list") exported"
[ "$bad" = 0 ] || fail "$bad file(s) differ (log: $OUT/boot.log)"
if [ "$route" = Forth ]; then
    python3 -I boot/snapshot.py "$OUT"
fi
echo "one-boot-check: 8 published digests, 23 local build pins, 1 route-specific Forth pin"
echo "one-boot-check: OK, $checked files; live-bootstrap's published tcc-0.9.26 reached on $route"
if [ "$route" = Forth ]; then
    echo "  in one boot from sources with only the 512-byte Forth sector preassembled"
else
    echo "  in one boot from sources with only stage 1 preassembled"
fi

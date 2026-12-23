#!/usr/bin/env bash
# tests/tinycc/one-boot-check.sh -- from Forth to live-bootstrap's
# tcc-0.9.26 in one QEMU boot.
#
#     tests/tinycc/one-boot-check.sh        (./check-all.sh step 15)
#     I386_RUNNER=qemu-i386 QEMU_ACCEL=tcg tests/tinycc/one-boot-check.sh
#     tests/tinycc/one-boot-check.sh --probe    exit 0 when this can run here
#
#     QEMU_ACCEL=tcg tests/tinycc/one-boot-check.sh --forth
#
# --forth replaces both hex0 stages and step 1 with boot/sector.s
# and Forth text. The kernel resumes the resident Forth with its library
# already loaded, so /boot/start.fth contains just the first job.
# This route needs no host seed or builder-hex0 archive.
#
# The default disk (tinycc/one-boot-disk.py) holds builder-hex0's two stages
# and then only sources. The kernel's shell accepts one argument per
# command. /boot/start.fth joins the library and the first job so that
# the shell can run the seed directly (forth/CONTRACT.md, section 7).
#   1. builder-hex0's built-in hex0 assembles /seed-forth.
#   2. /seed-forth /boot/start.fth compiles vendor/mescc-tools/Kaem
#      into /x86/bin/kaem. The shell runs that kaem on /kaem.run.
#   3. the seed compiles the eleven tools; they check and unpack the
#      archives and prepare the first tcc's sources; the seed compiles the
#      first tcc, /usr/bin/tcc-mes.  All of this before the first cd;
#   4. live-bootstrap's text: the mes-0.28 header install and
#      steps/tcc-0.9.26/pass1.kaem from "# Vars" to "# Checksums", less the
#      MesCC commands: tcc-mes makes mes libc and tcc-boot0, and tcc-boot0,
#      tcc-boot1 and tcc-boot2 follow;
#   5. tcc-mes builds tinycc/hex0-export.c, which writes the files compared
#      below to /dev/hda; builder-hex0 writes that file to the drive's
#      first sectors when its stream ends.
#
# This script compares what the boot exported:
#   - the ten files of live-bootstrap's tcc-0.9.26.x86.checksums (tcc-mes
#     and tcc-boot0 with this route's pins);
#   - with tests/pins/tinycc.sha256: what tcc-mes made before the later
#     stages overwrote it (kept under /first), hex0-export, kaem, the eleven
#     tools and the stock ungz and untar.  Those pins are what the seed
#     builds on the host (tinycc/build-tools.sh,
#     build-first-tcc.sh), so the seed on builder-hex0 and the seed on
#     Linux compile the same bytes;
#   - /seed-forth on the default route is the ELF seed. Check it and
#     the copy assembled on the host against tests/pins/seed.sha256.
#     With --forth, /seed-forth exposes the live dictionary at $30000.
#     Check its bytes against the resident.bin pin in boot/pins.sha256.
#
# On the default route the host cuts /kaem.run from the pinned kaem files
# (python3) of live-bootstrap's tree, which the seed-built tools of
# tinycc/build-tools.sh unpacked; checks and unpacks builder-hex0's archive
# with those tools; runs hex0-seed for stage 1 and for the reference seed;
# writes the disk; starts QEMU; reads the drive and compares hashes. Stage 1
# is its only assembled contribution to the disk.
set -euo pipefail
cd "$(dirname "$0")/../.."

IN=build-out/tinycc-inputs
OUT=build-out/tinycc/one-boot
LB=live-bootstrap-a49273cbb5c381b851198bc1e53c294702f4f7c9
BH=builder-hex0-a2781242d19e6be891b453d8fa827137ab5db31a
HEX0=vendor/stage0-posix/bootstrap-seeds/POSIX/AMD64/hex0-seed
QEMU=${QEMU:-qemu-system-x86_64}

route=builder-hex0
archives=(tcc-0.9.26.tar.gz mes-0.28.tar.gz "$LB.tar.gz")
if [ "${1:-}" = --forth ]; then
    shift
    route=Forth
    OUT=build-out/boot/tinycc
else
    archives+=("$BH.tar.gz")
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
    case ${QEMU_ACCEL:-kvm} in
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
[ "$#" = 0 ] || { echo "usage: $0 [--forth] [--probe]" >&2; exit 1; }
why=$(probe) || { echo "one-boot-check: cannot run: $why" >&2; exit 1; }
fail() { echo "one-boot-check: FAIL: $*" >&2; exit 1; }
pin() { sed -n "s|^\([0-9a-f]\{64\}\)  $1\$|\1|p" tests/pins/tinycc.sha256; }

rm -rf "$OUT"
mkdir -p "$OUT"

# ---- on the host: prepare the disk, including the live-bootstrap job ----
if [ "$route" = Forth ]; then
    sha256sum -c tinycc/SOURCES
    python3 boot/build.py --out "$OUT" --prefix-only
    python3 -I tinycc/one-boot-disk.py "$OUT" "$OUT/prefix.bin" --forth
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
    python3 -I tinycc/one-boot-disk.py "$OUT" "$OUT/stage1.bin"
    published="build-out/tinycc/lb/$LB/steps/tcc-0.9.26/tcc-0.9.26.x86.checksums"
fi

# ---- the boot ----
# A command that is not there stops the machine without ending QEMU, hence
# the timeout.
accel=(-enable-kvm -machine kernel-irqchip=split)
limit=600
if [ "${QEMU_ACCEL:-kvm}" = tcg ]; then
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
echo "one-boot-check: what the seed compiled in the boot, against tests/pins/tinycc.sha256"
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
                "compiled by the seed; MesCC's is ${want:0:8}...; equals tests/pins/tinycc.sha256" ;;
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

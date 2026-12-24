#!/usr/bin/env bash
# Run the exercises, the library test and the first compiler layer
# tests on the resident Forth under QEMU. The appendix option runs
# the library and layer tests on the standalone Linux seed instead.
#
#     ./test.sh
#     ./test.sh --hex0
#
# Each test runs after the library and any compiler files it needs,
# in the order of forth/layers.fth. Success means exit 0 and silence.
set -euo pipefail
cd "$(dirname "$0")"

usage() { echo "usage: ./test.sh [--forth | --hex0]" >&2; exit 2; }
[ "$#" -le 1 ] || usage
case ${1:-} in
    ""|--forth)
        python3 boot/lesson-test.py
        runner=(python3 boot/lesson.py run)
        ;;
    --hex0)
        [ -n "${SEED_FORTH:-}" ] || seed/build.sh > /dev/null
        runner=("${SEED_FORTH:-./seed-forth}" forth/010-lib.fth)
        ;;
    *) usage ;;
esac
W=build-out/test
mkdir -p "$W"

PASSED=0
FAILED=0
# run NAME JOB: anything Forth prints is a failure too (an unknown word
# is reported on stdout).
run() {
    local ec=0 out
    out=$("${runner[@]}" "$2" 2>&1) || ec=$?
    if [ "$ec" = 0 ] && [ -z "$out" ]; then
        echo "  PASS: $1"; PASSED=$((PASSED + 1))
    else
        echo "  FAIL: $1: exit $ec, printed '${out: -200}'"; FAILED=$((FAILED + 1))
    fi
}

run forth/test-010-lib.fth forth/test-010-lib.fth
for t in cc/test-[0-9][0-9][0-9]-*.fth; do
    n=${t#cc/test-}
    n=${n%%-*}
    # the lines of layers.fth up to and including layer n's last file
    awk -v n="$n" '/^include / { split($2, a, "/"); if (substr(a[length(a)], 1, 3) > n) exit; print }' \
        forth/layers.fth > "$W/$n.fth"
    if [ "${1:-}" = --hex0 ]; then
        echo "include $t" >> "$W/$n.fth"
    else
        # The guest sees only the job and its named compiler layers.
        cat "$t" >> "$W/$n.fth"
    fi
    run "$t" "$W/$n.fth"
done

echo
echo "test.sh: $PASSED passed, $FAILED failed"
[ "$FAILED" = 0 ]

#!/bin/sh
# Tests for HW Info's command bridge, run on a computer against a fake device tree: the watcher
# reads the page's commands from a fake system log and saves the report when asked.
#
# Usage: apps/hwinfo/tests/run.sh
# With busybox installed, the watcher runs under BusyBox ash with BusyBox tools first in PATH,
# as on the Kindle. Without it, it runs with the system shell and tools, which REQUIRE_BUSYBOX=1
# (set in CI) turns into a failure. KEEP=1 keeps the trees for a look afterwards.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
APP="$HERE/../app"
# every tree and every rm -rf below sits inside TMP
TMP=$(mktemp -d) || exit 1
if [ "${KEEP:-}" = 1 ]; then echo "trees in $TMP"; else trap 'rm -rf "$TMP"' EXIT; fi

if command -v busybox > /dev/null 2>&1; then
    mkdir "$TMP/busybox"
    bb=$(command -v busybox)
    for applet in $(busybox --list); do ln -s "$bb" "$TMP/busybox/$applet"; done
    PATH="$TMP/busybox:$PATH"
    export PATH
    [ "$(command -v sh)" = "$TMP/busybox/sh" ] || { echo "sh does not resolve to BusyBox"; exit 1; }
    echo "running under $(busybox | head -n 1)"
elif [ "${REQUIRE_BUSYBOX:-}" = 1 ]; then
    echo "busybox not found, and REQUIRE_BUSYBOX=1"
    exit 1
else
    echo "busybox not found: running with the system shell and tools"
fi

SESSION=1790500000
HWINFO="io.github.dersergioni.hwinfo"

passed=0
failed=0
# the cases with a failed check, whose logs are printed at the end
failed_cases=""
check() {
    what="$1"
    shift
    if "$@"; then
        passed=$((passed + 1))
        echo "ok   $what"
    else
        failed=$((failed + 1))
        echo "FAIL $what"
        case " $failed_cases " in
            *" $case_no "*) ;;
            *) failed_cases="$failed_cases $case_no" ;;
        esac
    fi
}

# The working copy as hwinfo.sh leaves it: the watcher, the session tag and the report
case_no=0
fresh() {
    case_no=$((case_no + 1))
    R="$TMP/case$case_no"
    # what the test itself records stays outside the device tree
    OUT="$TMP/out$case_no"
    DIR="$R/var/local/mesquite/hwinfo"
    DOCS="$R/mnt/us/documents/hwinfo"
    SYSLOG="$R/var/log/messages"
    mkdir -p "$OUT" "$DIR/done" "$DOCS" "$R/var/log"
    : > "$SYSLOG"
    cp "$APP/watcher.ash" "$DIR/"
    echo "$SESSION" > "$DIR/session"
    echo "model: Paperwhite 2" > "$DIR/report.txt"
}

nonce=1790500001000
# A command line as the runtime writes it for a page's kindle.device.log: $1 the command,
# $2 the app id the runtime puts in front, $3 and $4 the nonce and the session tag
send() {
    nonce=$((nonce + 1000))
    printf 'Nov 26 21:00:00 kindle user.info mesquite[1234]: I %s:wafjs:HWINFO:%s:%s:%s:\n' \
        "${2:-$HWINFO}" "$1" "${3:-$nonce}" "${4:-$SESSION}" >> "$SYSLOG"
}

# One pass of the watcher: it reads the log, runs the commands and exits at the time limit
watch() { HWINFO_ROOT="$R" HWINFO_MAX_SECONDS=1 sh "$DIR/watcher.ash" 2>> "$OUT/watcher.err"; }

# How many reports documents/hwinfo holds
saved() {
    set -- "$DOCS"/hwinfo-*.log
    if [ -e "$1" ]; then echo "$#"; else echo 0; fi
}
saved_is() { [ "$(saved)" = "$1" ]; }

echo "-- save"
fresh
send save:report
watch
check "one report was saved" saved_is 1
check "it holds the report" grep -q "model: Paperwhite 2" "$DOCS"/hwinfo-*.log
check "the answer names the file" grep -q '"ok: documents/hwinfo/hwinfo-' "$DIR"/done/report.*.js

echo "-- an app whose id differs from HW Info's only where HW Info's has dots"
fresh
send save:report "$(echo "$HWINFO" | tr . X)"
watch
check "its command is ignored" saved_is 0

echo "-- lines the runtime did not write for HW Info"
fresh
# a native process writing to the log, and another WAF copying the whole prefix into its message
echo "Nov 26 21:00:00 kindle user.info logger: HWINFO:save:report:1790500009000:$SESSION" >> "$SYSLOG"
printf 'Nov 26 21:00:00 kindle user.info mesquite[999]: I com.example.other:wafjs:mesquite[1234]: I %s:wafjs:HWINFO:save:report:1790500009000:%s:\n' \
    "$HWINFO" "$SESSION" >> "$SYSLOG"
watch
check "they are ignored" saved_is 0

echo "-- a forged line where the read window starts"
fresh
# The watcher reads the last 64 KiB of the log, and that window usually starts inside a line.
# Another WAF pads its message so that the cut falls in the padding, right before a copy of the
# prefix the runtime writes for HW Info
forged=$(printf 'mesquite[1234]: I %s:wafjs:HWINFO:save:report:1790500888000:%s:' "$HWINFO" "$SESSION")
genuine=$(printf 'Nov 26 21:00:00 kindle user.info mesquite[1234]: I %s:wafjs:HWINFO:save:report:1790500777000:%s:' \
    "$HWINFO" "$SESSION")
printf 'Nov 26 21:00:00 kindle user.info mesquite[999]: I com.example.evil:wafjs:%s%s\n' \
    "$(head -c 1000 /dev/zero | tr '\0' A)" "$forged" >> "$SYSLOG"
pad=$((65536 - 500 - ${#forged} - 1 - ${#genuine} - 1))
{
    head -c $((pad - 1)) /dev/zero | tr '\0' x
    echo
    printf '%s\n' "$genuine"
} >> "$SYSLOG"
watch
check "only the real command saves" [ "$(grep -c 'saved hwinfo-' "$DIR/watcher.log")" = 1 ]
real_only() { [ -f "$DIR/done/report.1790500777000.js" ] && [ ! -f "$DIR/done/report.1790500888000.js" ]; }
check "and it is the real one" real_only

echo "-- fresh commands of another session"
fresh
# a page of an earlier launch or of a newer one: only this launch's session tag runs
send save:report "$HWINFO" "$(date '+%s')000" "$((SESSION - 100))"
send save:report "$HWINFO" "$(date '+%s')000" "$((SESSION + 100))"
watch
check "neither saves" saved_is 0

echo "-- a line from an earlier run"
fresh
send save:report "$HWINFO" 1600000000000 1600000000
watch
check "it is ignored" saved_is 0

echo "-- a command runs once"
fresh
send save:report
watch
check "the first pass saves the report" saved_is 1
rm -f "$DOCS"/hwinfo-*.log
watch
check "the same line in the log does not save it again" saved_is 0
fresh
# one line twice in a single read of the log, from a page that sent its command twice
send save:report "$HWINFO" 1790500999000
send save:report "$HWINFO" 1790500999000
watch
check "a line repeated in one pass runs once" [ "$(grep -c 'saved hwinfo-' "$DIR/watcher.log")" = 1 ]

echo "-- the watcher's stderr"
# On the Kindle it goes nowhere, so anything there is a message nobody reads
quiet() {
    for f in "$TMP"/out*/watcher.err; do
        [ -s "$f" ] || continue
        echo "${f#"$TMP"/}:"
        cat "$f"
        return 1
    done
}
check "no case left anything on it" quiet

# What the watcher left behind in each case that failed, for a run in CI that cannot be kept
for c in $failed_cases; do
    for f in "$TMP/case$c/var/local/mesquite/hwinfo/watcher.log" "$TMP/out$c/watcher.err"; do
        [ -s "$f" ] || continue
        echo
        echo "== case $c: ${f#"$TMP"/}"
        cat "$f"
    done
done

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

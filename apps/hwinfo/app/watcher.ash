#!/bin/sh
# Runs the commands that the HW Info page writes to the system log through kindle.device.log.
# Format: HWINFO:<action>:<target>:<nonce>:<session>, for example HWINFO:save:report:1789714512345:1789714426
# The nonce makes a command single-use. The session tag drops lines from earlier runs,
# which stay behind because the log outlives them.
# The same bridge as Cleaner's, see docs/kindle-bridge.md, with two commands: ping and save.

# Every device path starts with HWINFO_ROOT, empty on the Kindle. tests/run.sh sets it to a
# folder that mirrors the device tree
DIR="${HWINFO_ROOT:-}/var/local/mesquite/hwinfo"
DOCS="${HWINFO_ROOT:-}/mnt/us/documents/hwinfo"
SYSLOG="${HWINFO_ROOT:-}/var/log/messages"
APP_ID="io.github.dersergioni.hwinfo"
PID_FILE="${HWINFO_ROOT:-}/var/local/hwinfo-watcher.pid"
LOG="$DIR/watcher.log"
CMDS="$DIR/cmds"
# the end of the log, read on each pass
WINDOW="$DIR/window"
TAIL_BYTES=65536
# the id for the log filter, its dots escaped
APP_RE=$(printf '%s' "$APP_ID" | sed 's/\./\\./g')
# Exit 15 minutes after the start at the latest. A test on a computer sets a shorter limit
MAX_SECONDS="${HWINFO_MAX_SECONDS:-900}"
# Exit after 3 minutes if the page never answered
GRACE_SECONDS=180
# Passes of the loop, not seconds: each pass is a sleep 2 plus the work, so this is 60 to 90 s.
# The page pings every 20 seconds, so that is three missed pings
IDLE_PASSES=30

mkdir -p "$DIR/done"
SESSION=$(cat "$DIR/session" 2>/dev/null)

# The log is written to the system partition: an open file on /mnt/us would get in the way of USB mode.
# The copy for reading over USB is refreshed after every command
say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$1" >> "$LOG"; }
publish_log() { cp "$LOG" "$DOCS/watcher.log" 2>/dev/null; }

# The file done/<key>.js is the answer to the page, which loads it as a script
answer() {
    # shellcheck disable=SC1003  # the pattern is a literal backslash, not an escape
    text=$(printf '%s' "$2" | tr -d '"\\\r' | tr '\n' ' ')
    printf 'HWINFO_DONE("%s", "%s");\n' "$1" "$text" > "$DIR/done/$1.js"
    [ -s "$DIR/done/$1.js" ] || say "answer $1 not written: no space?"
}

# A new file for every save: earlier reports stay for comparison
save_report() {
    name="hwinfo-$(date '+%Y%m%d-%H%M%S').log"
    if cp "$DIR/report.txt" "$DOCS/$name" 2>/dev/null && [ -s "$DOCS/$name" ]; then
        say "saved $name"
        answer "$1" "ok: documents/hwinfo/$name"
    else
        rm -f "$DOCS/$name"
        say "save failed: $name"
        answer "$1" "err: could not write documents/hwinfo/: the disk is full or in USB mode"
    fi
    publish_log
}

# One command: $1 to $4 are its action, target, nonce and session tag
run() {
    action="$1"
    target="$2"
    nonce="$3"
    session="$4"

    # Only a command of this launch runs: the log keeps the lines of earlier ones
    [ "$session" = "$SESSION" ] || return
    # a command with this nonce has already been handled
    [ -f "$DIR/done/$target.$nonce.js" ] && return

    case "$action" in
        # the page's sign of life, see "From JavaScript to the shell" in docs/kindle-bridge.md
        ping)
            seen="$DIR/done/_ping_$nonce"
            [ -f "$seen" ] && return
            : > "$seen"
            alive=1
            ;;
        save)
            alive=1
            save_report "$target.$nonce"
            ;;
        *)
            # without a mark the same line would be handled again on every log growth
            seen="$DIR/done/_bad_$(echo "$action:$target" | tr -cd 'A-Za-z0-9._-' | cut -c1-40)"
            [ -f "$seen" ] && return
            echo "unknown command" > "$seen"
            say "unknown command: $action:$target"
            publish_log
            ;;
    esac
}

echo $$ > "$PID_FILE"
say "watcher started, pid $$, session $SESSION"
publish_log

seen_app=0
idle=0
last_size=""
started=$(date '+%s')
elapsed=0

while [ "$elapsed" -lt "$MAX_SECONDS" ]; do
    # Read the tail of the log: it can be megabytes, and the Paperwhite 2 has one slow core.
    # Skip parsing when the size has not changed
    size=$(wc -c < "$SYSLOG" 2>/dev/null || echo 0)
    if [ "$size" != "$last_size" ]; then
        last_size="$size"
        alive=0
        # Only lines the runtime wrote for this app, in the log's order, see "Who can send a
        # command" in docs/kindle-bridge.md. A line read again on a later pass is skipped by its
        # mark in done/. The first line goes when the window starts inside it
        tail -c "$TAIL_BYTES" "$SYSLOG" > "$WINDOW" 2>/dev/null
        first=1
        [ "$(wc -c < "$WINDOW")" -lt "$TAIL_BYTES" ] || first=2
        tail -n +"$first" "$WINDOW" |
            grep -o "^[^]]*mesquite\[[0-9][0-9]*\]: I $APP_RE:wafjs:HWINFO:[a-z][a-z]*:[a-z][a-z]*:[0-9][0-9]*:[0-9][0-9]*" |
            sed 's/.*:HWINFO:/HWINFO:/' > "$CMDS"
        # read splits each line at the colons, without a process per field for every ping
        while IFS=: read -r _ action target nonce session; do
            run "$action" "$target" "$nonce" "$session"
        done < "$CMDS"
        # a ping or a command of this session: the page is open and working
        if [ "$alive" = "1" ]; then
            seen_app=1
            idle=0
        fi
    fi

    # The page has been silent longer than its ping interval: it was closed
    if [ "$seen_app" = "1" ]; then
        idle=$((idle + 1))
        if [ "$idle" -ge "$IDLE_PASSES" ]; then
            say "page went silent, exiting"
            break
        fi
    elif [ "$elapsed" -ge "$GRACE_SECONDS" ]; then
        say "app never responded"
        break
    fi

    sleep 2
    # count real time: a loop pass takes more than two seconds
    elapsed=$(($(date '+%s') - started))
done

rm -f "$CMDS" "$WINDOW"
# remove the pid file only if it is still ours: the next watcher may have overwritten it
[ "$(cat "$PID_FILE" 2>/dev/null)" = "$$" ] && rm -f "$PID_FILE"
say "watcher stopped"
publish_log

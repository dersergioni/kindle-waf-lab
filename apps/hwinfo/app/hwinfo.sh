#!/bin/sh
# Name: HW Info
# Author: dersergioni
# DontUseFBInk

# The HW Info launcher: installs the working copy, registers the app, collects the report,
# starts the watcher and opens the page. The steps it shares with the template are explained
# in examples/app-template/app/template.sh

SOURCE_DIR="/mnt/us/documents/hwinfo"
TARGET_DIR="/var/local/mesquite/hwinfo"
LOG="/mnt/us/documents/hwinfo/launcher.log"
# On the system partition: the user disk disappears in USB mode, and the pid must stay readable
PID_FILE="/var/local/hwinfo-watcher.pid"
DB="/var/local/appreg.db"
APP_ID="io.github.dersergioni.hwinfo"
# The session tag: commands from the page carry it, so the watcher can drop log lines of earlier runs
SESSION=$(date '+%s')

FBINK="/mnt/us/libkh/bin/fbink"
show() { [ -x "$FBINK" ] && "$FBINK" -q -y -2 "$1"; }

log() { echo "$1" >> "$LOG"; }
fail() { log "FAIL: $1"; show "HW Info FAIL: $1"; sleep 6; exit 1; }

# One transaction with retries, as in examples/app-template/app/template.sh
sql_write() {
    n=0
    while [ "$n" -lt 5 ]; do
        if sql_err=$(printf 'BEGIN;\n%s\nCOMMIT;\n' "$1" | sqlite3 -bail "$DB" 2>&1) && [ -z "$sql_err" ]; then
            return 0
        fi
        case "$sql_err" in
            *locked* | *busy*) n=$((n + 1)); sleep 1 ;;
            *) sql_err="${sql_err:-sqlite3 failed}"; return 1 ;;
        esac
    done
    return 1
}

# the log accumulates: after a new tap the previous run is still readable
echo "--- $(date '+%Y-%m-%d %H:%M:%S') session $SESSION" >> "$LOG"
log "start"

# 1. the WAF sources live in the same folder as the launcher
[ -f "$SOURCE_DIR/index.html" ] || fail "no documents/hwinfo/index.html"

# 2. unload the page of the previous launch before its files go
out=$(lipc-set-prop com.lab126.appmgrd stop app://$APP_ID 2>&1)
log "stop rc=$? $out"

# 3. stop the old watcher by its pid file, but only if /proc/<pid>/cmdline names this app's
#    watcher: the file outlives a reboot, and the number may now be Cleaner's or any process
if [ -f "$PID_FILE" ]; then
    oldpid=$(cat "$PID_FILE")
    if grep -q "$TARGET_DIR/watcher.ash" "/proc/$oldpid/cmdline" 2>/dev/null; then
        kill "$oldpid" 2>/dev/null
        n=0
        while [ -d "/proc/$oldpid" ] && [ "$n" -lt 5 ]; do sleep 1; n=$((n + 1)); done
        # before the hard signal make sure the number is still ours
        if grep -q "$TARGET_DIR/watcher.ash" "/proc/$oldpid/cmdline" 2>/dev/null; then kill -9 "$oldpid" 2>/dev/null; fi
        log "old watcher $oldpid stopped"
    fi
    rm -f "$PID_FILE"
fi

# 4. working copy for Mesquite (not from /mnt/us: USB mode takes it away).
#    Copy only the app files: logs and saved reports are not needed on the system partition.
#    The previous watcher log goes to the user disk first: the working copy is recreated below
cp "$TARGET_DIR/watcher.log" "$SOURCE_DIR/watcher-prev.log" 2>/dev/null
rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR/done" || fail "mkdir $TARGET_DIR"
for f in index.html app.js config.xml collect.ash watcher.ash; do
    cp "$SOURCE_DIR/$f" "$TARGET_DIR/$f" || fail "cp $f"
done
echo "$SESSION" > "$TARGET_DIR/session"
[ -s "$TARGET_DIR/session" ] || fail "cannot write session: no space on /var/local?"

# 5. registry: id → mesquite command
if ! sql_write "INSERT OR IGNORE INTO interfaces(interface) VALUES('application');
INSERT OR IGNORE INTO handlerIds(handlerId) VALUES('$APP_ID');
DELETE FROM properties WHERE handlerId='$APP_ID';
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','lipcId','$APP_ID');
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','command','/usr/bin/mesquite -l $APP_ID -c file://$TARGET_DIR/');
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','supportedOrientation','U');"; then
    fail "sqlite: $sql_err"
fi

# 6. the report: report.txt for the Save button, data.js for the page
sh "$TARGET_DIR/collect.ash" "$TARGET_DIR/report.txt" "$TARGET_DIR/data.js"
[ -s "$TARGET_DIR/report.txt" ] || fail "report is empty: no space on /var/local?"
grep -q "REPORT_OK" "$TARGET_DIR/data.js" 2>/dev/null || fail "collect did not finish"
echo "var SESSION = \"$SESSION\";" >> "$TARGET_DIR/data.js"
grep -q "var SESSION" "$TARGET_DIR/data.js" || fail "cannot write data.js: no space on /var/local?"
log "report: $(wc -l < "$TARGET_DIR/report.txt") lines"

# 7. watcher: saves the report when the page asks for it through the system log.
#    setsid moves it out of the scriptlet's process group so it outlives the launcher, and
#    detached streams keep it from holding the scriptlet's output open. nohup stands in where
#    there is no setsid, as on macOS for the tests
if command -v setsid > /dev/null 2>&1; then
    setsid sh "$TARGET_DIR/watcher.ash" < /dev/null > /dev/null 2>&1 &
else
    nohup sh "$TARGET_DIR/watcher.ash" < /dev/null > /dev/null 2>&1 &
fi

# 8. start, with a pause on each side: template.sh in examples/app-template says what each one
#    prevents. Here the first one also gives the watcher time to write its pid file
sleep 2
# watcher.log is published by the watcher itself, so after a failed start it holds the previous run
[ -f "$PID_FILE" ] || log "watcher did not start: documents/hwinfo/watcher.log is from an earlier run"
out=$(lipc-set-prop com.lab126.appmgrd start app://$APP_ID 2>&1)
log "launch rc=$? $out"
sleep 2

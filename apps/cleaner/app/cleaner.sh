#!/bin/sh
# Name: Cleaner
# Author: dersergioni
# DontUseFBInk

# The Cleaner launcher: backs up the registry, installs the working copy, registers the app,
# builds the list, starts the watcher and opens the page. The steps it shares with the template
# are explained in examples/app-template/app/template.sh

# The paths, the app id, the pid file and sql_write come from common.ash next to this book, where scan.ash
# and the watcher take theirs from. CLEANER_ROOT, empty on the Kindle, runs the launcher on a
# computer against a folder that mirrors the device: tests/run.sh does that
if [ ! -f "${CLEANER_ROOT:-}/mnt/us/documents/cleaner/common.ash" ]; then
    /mnt/us/libkh/bin/fbink -q -y -2 "Cleaner FAIL: no documents/cleaner/common.ash" 2>/dev/null
    exit 1
fi
# shellcheck source=common.ash
. "${CLEANER_ROOT:-}/mnt/us/documents/cleaner/common.ash"
SOURCE_DIR="$DOCS"
TARGET_DIR="$DIR"
LOG="$DOCS/launcher.log"
PROC="${CLEANER_ROOT:-}/proc"
# The session tag: commands from the page carry it, so the watcher can drop log lines of earlier runs
SESSION=$(date '+%s')

FBINK="/mnt/us/libkh/bin/fbink"
show() { [ -x "$FBINK" ] && "$FBINK" -q -y -2 "$1"; }

log() { echo "$1" >> "$LOG"; }
fail() { log "FAIL: $1"; show "Cleaner FAIL: $1"; sleep 6; exit 1; }

# the log accumulates: after a new tap the previous run is still readable
echo "--- $(date '+%Y-%m-%d %H:%M:%S') session $SESSION" >> "$LOG"
log "start"

# 1. the WAF sources live in the same folder as the launcher
[ -f "$SOURCE_DIR/index.html" ] || fail "no documents/cleaner/index.html"

# 2. registry backup: Cleaner changes appreg.db, so a rollback must exist. Copy with sqlite itself:
#    a plain cp would take an inconsistent snapshot of a database another process writes to. Keep the last three
err=$(sqlite3 "$DB" ".backup '$SOURCE_DIR/appreg.db.$SESSION.bak'" 2>&1)
[ -n "$err" ] && fail "backup: $err"
[ -s "$SOURCE_DIR/appreg.db.$SESSION.bak" ] || fail "backup is empty"
# The numbers are launch times, so after the clock was set back this launch's copy would sort as
# the oldest: it is skipped by name
others=0
find "$SOURCE_DIR" -maxdepth 1 -name 'appreg.db.*.bak' | sort -r | while IFS= read -r old; do
    [ "$old" = "$SOURCE_DIR/appreg.db.$SESSION.bak" ] && continue
    others=$((others + 1))
    [ "$others" -gt 2 ] && rm -f "$old"
done

# 3. unload the page of the previous launch before its files go
out=$(lipc-set-prop com.lab126.appmgrd stop app://$APP_ID 2>&1)
log "stop rc=$? $out"

# 4. stop the old watcher by its pid file, but only if /proc/<pid>/cmdline names this app's
#    watcher: the file outlives a reboot, and the number may now be HW Info's or any process
if [ -f "$PID_FILE" ]; then
    oldpid=$(cat "$PID_FILE")
    if grep -q "$TARGET_DIR/watcher.ash" "$PROC/$oldpid/cmdline" 2>/dev/null; then
        kill "$oldpid" 2>/dev/null
        n=0
        while [ -d "$PROC/$oldpid" ] && [ "$n" -lt 5 ]; do sleep 1; n=$((n + 1)); done
        # before the hard signal make sure the number is still ours
        if grep -q "$TARGET_DIR/watcher.ash" "$PROC/$oldpid/cmdline" 2>/dev/null; then kill -9 "$oldpid" 2>/dev/null; fi
        log "old watcher $oldpid stopped"
    fi
    rm -f "$PID_FILE"
fi

# 5. working copy for Mesquite (not from /mnt/us: USB mode takes it away).
#    Copy only the app files: logs and database backups are not needed on the system partition.
#    The previous watcher log goes to the user disk first: the working copy is recreated below
cp "$TARGET_DIR/watcher.log" "$SOURCE_DIR/watcher-prev.log" 2>/dev/null
rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR/done" || fail "mkdir $TARGET_DIR"
for f in index.html app.js data.js config.xml common.ash scan.ash watcher.ash cleaner.sh; do
    cp "$SOURCE_DIR/$f" "$TARGET_DIR/$f" || fail "cp $f"
done
echo "$SESSION" > "$TARGET_DIR/session"
[ -s "$TARGET_DIR/session" ] || fail "cannot write session: no space on /var/local?"

# 6. registry: id → mesquite command. Registration comes before the scan, otherwise Cleaner
#    would see its own working copy as an unregistered folder
if ! sql_write "INSERT OR IGNORE INTO interfaces(interface) VALUES('application');
INSERT OR IGNORE INTO handlerIds(handlerId) VALUES('$APP_ID');
DELETE FROM properties WHERE handlerId='$APP_ID';
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','lipcId','$APP_ID');
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','command','/usr/bin/mesquite -l $APP_ID -c file://$TARGET_DIR/');
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','supportedOrientation','U');"; then
    fail "sqlite: $sql_err"
fi

# 7. list of installed WAFs for the page. The page itself shows a scan error
sh "$TARGET_DIR/scan.ash" > "$TARGET_DIR/data.js"
grep -q "SCAN_OK" "$TARGET_DIR/data.js" || fail "scan did not finish"
echo "var SESSION = \"$SESSION\";" >> "$TARGET_DIR/data.js"
grep -q "var SESSION" "$TARGET_DIR/data.js" || fail "cannot write data.js: no space on /var/local?"
log "apps: $(grep -c '"id"' "$TARGET_DIR/data.js")"

# 8. watcher: runs the commands the page writes to the system log.
#    setsid moves it out of the scriptlet's process group so it outlives the launcher, and
#    detached streams keep it from holding the scriptlet's output open. nohup stands in where
#    there is no setsid, as on macOS for the tests
if command -v setsid > /dev/null 2>&1; then
    setsid sh "$TARGET_DIR/watcher.ash" < /dev/null > /dev/null 2>&1 &
else
    nohup sh "$TARGET_DIR/watcher.ash" < /dev/null > /dev/null 2>&1 &
fi

# 9. start, with a pause on each side: template.sh in examples/app-template says what each one
#    prevents. Here the first one also gives the watcher time to write its pid file
sleep 2
# watcher.log is published by the watcher itself, so after a failed start it holds the previous run
[ -f "$PID_FILE" ] || log "watcher did not start: documents/cleaner/watcher.log is from an earlier run"
out=$(lipc-set-prop com.lab126.appmgrd start app://$APP_ID 2>&1)
log "launch rc=$? $out"
sleep 2

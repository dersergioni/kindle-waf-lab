#!/bin/sh
# Name: Cleaner Uninstall
# Author: dersergioni
# DontUseFBInk

# Removes Cleaner completely, including documents/cleaner/ with its registry backups and archives,
# and then this book. Cleaner cannot delete itself.

APP_ID="io.github.dersergioni.cleaner"
DB="/var/local/appreg.db"
PID_FILE="/var/local/cleaner-watcher.pid"
DOCS="/mnt/us/documents/cleaner"
SELF="/mnt/us/documents/cleaner_uninstall.sh"
FBINK="/mnt/us/libkh/bin/fbink"
show() { [ -x "$FBINK" ] && "$FBINK" -q -y -2 "$1"; }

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

# 1. unload the page: appmgrd keeps a WAF loaded even after exit
lipc-set-prop com.lab126.appmgrd stop app://$APP_ID 2>/dev/null

# 2. stop the watcher, if /proc/<pid>/cmdline names it, and wait for it to end: otherwise it
#    would recreate its files in the folders being deleted
if [ -f "$PID_FILE" ]; then
    pid=$(cat "$PID_FILE")
    if grep -q /var/local/mesquite/cleaner/watcher.ash "/proc/$pid/cmdline" 2>/dev/null; then
        kill "$pid" 2>/dev/null
        n=0
        while [ -d "/proc/$pid" ] && [ "$n" -lt 5 ]; do sleep 1; n=$((n + 1)); done
        grep -q /var/local/mesquite/cleaner/watcher.ash "/proc/$pid/cmdline" 2>/dev/null && kill -9 "$pid" 2>/dev/null
    fi
    rm -f "$PID_FILE"
fi

# 3. the registry first: if the database is busy, the app stays whole and so does this book, to
#    try again
if ! sql_write "DELETE FROM properties WHERE handlerId='$APP_ID';
DELETE FROM handlerIds WHERE handlerId='$APP_ID';"; then
    show "Cleaner Uninstall FAIL: $sql_err"
    sleep 6
    exit 1
fi

# 4. the files: the working copy, the data folder Mesquite names after the id, localStorage (on the
#    user disk, under the code folder name) and the app's folder in documents/
rm -rf /var/local/mesquite/cleaner "/var/local/mesquite/$APP_ID" /mnt/us/.active_content_sandbox/cleaner "$DOCS"

# 5. one { } group: the shell reads it whole before running it, so the script can delete itself
#    halfway through
{
    show "Cleaner removed"
    rm -rf "$SELF" "${SELF%.sh}.sdr"
    sleep 4
    # the app's books disappear from the library after a rescan
    lipc-set-prop com.lab126.scanner doFullScan 1 2>/dev/null
}

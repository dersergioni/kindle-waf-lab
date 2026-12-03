#!/bin/sh
# Name: App Template
# Author: dersergioni
# DontUseFBInk

# The launcher of the app template. In the Kindle library this file is the "App Template" book, and a tap
# runs it as root. The header above is read by sh_integration, first 6 lines only:
#   # Name:   - the book title, everything up to the end of the line;
#   # Author: - the book author;
#   # DontUseFBInk - do not print stdout and stderr on the screen. Without it sh_integration
#     clears the whole screen before printing, and the top status bar looks broken
#     until the next full redraw.
# The shebang has no effect: sh_integration runs the file as `sh -l template.sh`.
# LF line endings only: with CRLF every line ends with \r, so } becomes }\r and no longer
# closes a function, and sh stops there with a syntax error.
#
# What the launcher does: unloads the previous instance, copies the WAF to the system
# partition, registers it in the app registry and asks the app manager to open it.
# The log of each run is documents/template/launcher.log, visible over USB.

# Sources: the book's folder on the user disk, visible over USB
SOURCE_DIR="/mnt/us/documents/template"
# Working copy on the system partition. Mesquite reads the app from here: in USB disk
# mode /mnt/us is handed over to the computer and disappears from the firmware itself
TARGET_DIR="/var/local/mesquite/template"
# The .log extension, not .txt: the Kindle would show a .txt file as yet another book in the library
LOG="/mnt/us/documents/template/launcher.log"
# App registry: SQLite, app id → launch command
DB="/var/local/appreg.db"
# One id for everything: widget id in config.xml, APP_ID here, app://<id> in lipc
APP_ID="io.github.dersergioni.template"

# With # DontUseFBInk the script's output is invisible, so the script prints its errors itself: FBInk
# from the jailbreak writes a line straight to the e-ink. -y -2 is the second line from the bottom,
# -q suppresses FBInk's own diagnostic output
FBINK="/mnt/us/libkh/bin/fbink"
show() { [ -x "$FBINK" ] && "$FBINK" -q -y -2 "$1"; }

log() { echo "$1" >> "$LOG"; }
fail() { log "FAIL: $1"; show "App Template FAIL: $1"; sleep 6; exit 1; }

# Writes the statements in $1 to the registry as one transaction: all of them or none. appmgrd
# keeps appreg.db open, so a write can find it busy and is tried again for 5 seconds. The SQL goes
# in on stdin with -bail: sqlite3 stops at the first failed statement, and the transaction it
# leaves open is rolled back. Given as an argument, a newer sqlite3 runs the rest of the line after
# an error, a COMMIT included. Success is exit status 0 with nothing printed, and on failure the
# reason is in sql_err. Every script here that writes the registry carries this function:
# apps/cleaner/tests/run.sh tests the copy in Cleaner's common.ash and checks the others against it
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

# the log keeps only the last run. The time in the first line tells a fresh log
# from one left over from an earlier run
: > "$LOG"
log "start $(date '+%Y-%m-%d %H:%M:%S')"

# 1. the WAF sources live in the same folder as the launcher
[ -f "$SOURCE_DIR/index.html" ] || fail "no documents/template/index.html"

# 2. unload the page of the previous launch before its files go. appmgrd keeps a WAF loaded in
#    the background even after exit: without stop the start below would show the old instance
#    with the old config.xml and page, the deploy would have no effect, and until then that page
#    would run on a working copy being replaced
out=$(lipc-set-prop com.lab126.appmgrd stop app://$APP_ID 2>&1)
log "stop rc=$? $out"

# 3. every tap recreates the working copy from the whole folder, the launcher and the log
#    included, which is more than needed but simple
rm -rf "$TARGET_DIR"
mkdir -p "$(dirname "$TARGET_DIR")"
cp -r "$SOURCE_DIR" "$TARGET_DIR" || fail "cp to $TARGET_DIR"

# 4. the registry. App properties:
#      lipcId - the name under which the appmgrd service knows the app;
#      command - what launches it: mesquite -l <id> -c file://<folder>/. All stock
#        WAFs, from Store to the browser, are registered the same way;
#      supportedOrientation - U, as in KAnki: portrait orientation. Which other
#        values exist is not known.
#    INSERT OR IGNORE does not duplicate rows in interfaces and handlerIds. Old properties
#    are deleted so that properties of earlier launcher versions do not linger.
#    interfaces lists handler kinds, not apps: its one application row is shared by all apps
if ! sql_write "INSERT OR IGNORE INTO interfaces(interface) VALUES('application');
INSERT OR IGNORE INTO handlerIds(handlerId) VALUES('$APP_ID');
DELETE FROM properties WHERE handlerId='$APP_ID';
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','lipcId','$APP_ID');
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','command','/usr/bin/mesquite -l $APP_ID -c file://$TARGET_DIR/');
INSERT INTO properties(handlerId,name,value) VALUES('$APP_ID','supportedOrientation','U');"; then
    fail "sqlite: $sql_err"
fi

# 5. start, with a pause on each side. Without the pause after the start the app closes by
#    itself a second after it opens. Without the pause before it, the library sometimes flashes
#    over the app before the app comes back. Both look like races with sh_integration, which
#    returns to the library when this script ends. The script is often killed during the second
#    pause, so nothing that must run comes after the start
sleep 2
out=$(lipc-set-prop com.lab126.appmgrd start app://$APP_ID 2>&1)
log "launch rc=$? $out"
sleep 2

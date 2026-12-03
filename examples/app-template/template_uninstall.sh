#!/bin/sh
# Name: App Template Uninstall
# Author: dersergioni
# DontUseFBInk

# Removes the app template completely, including documents/template/, and then this book.

APP_ID="io.github.dersergioni.template"
DB="/var/local/appreg.db"
DOCS="/mnt/us/documents/template"
SELF="/mnt/us/documents/template_uninstall.sh"
FBINK="/mnt/us/libkh/bin/fbink"
show() { [ -x "$FBINK" ] && "$FBINK" -q -y -2 "$1"; }

# One transaction with retries, as in app/template.sh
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

# 1. unload the page: appmgrd keeps a WAF loaded even after exit,
#    and a live page could write its data again after the removal
lipc-set-prop com.lab126.appmgrd stop app://$APP_ID 2>/dev/null

# 2. the registry first: if the database is busy, the app stays whole and so does this book, to
#    try again. interfaces stays: its application row belongs to every app
if ! sql_write "DELETE FROM properties WHERE handlerId='$APP_ID';
DELETE FROM handlerIds WHERE handlerId='$APP_ID';"; then
    show "App Template Uninstall FAIL: $sql_err"
    sleep 6
    exit 1
fi

# 3. the files: the working copy, the data folder Mesquite names after the id, localStorage (on the
#    user disk, under the code folder name) and the app's folder in documents/
rm -rf /var/local/mesquite/template "/var/local/mesquite/$APP_ID" /mnt/us/.active_content_sandbox/template "$DOCS"

# 4. one { } group: the shell reads it whole before running it, so the script can delete itself
#    halfway through
{
    show "App Template removed"
    rm -rf "$SELF" "${SELF%.sh}.sdr"
    sleep 4
    # the app's books disappear from the library after a rescan
    lipc-set-prop com.lab126.scanner doFullScan 1 2>/dev/null
}

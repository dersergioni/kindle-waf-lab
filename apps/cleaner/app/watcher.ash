#!/bin/sh
# Runs the commands that the Cleaner page writes to the system log through kindle.device.log.
# Format: CLEANER:<action>:<target>:<nonce>:<session>, for example CLEANER:remove:io.github.dersergioni.template:1789714512345:1789714426
# The nonce makes a command single-use. The session tag drops lines from earlier runs,
# which stay behind because the log outlives them.

# The paths, sql_write and the checks shared with scan.ash, which builds the list by the same rules
# shellcheck source=common.ash
. "$(dirname "$0")/common.ash"

LOG="$DIR/watcher.log"
CMDS="$WORK/cmds"
# the end of the log, read on each pass
WINDOW="$WORK/window"
TAIL_BYTES=65536
BACKUPS="$DOCS/removed"
# the id for the log filter, its dots escaped
APP_RE=$(printf '%s' "$APP_ID" | sed 's/\./\\./g')
# Exit 15 minutes after the start at the latest. A test on a computer sets a shorter limit
MAX_SECONDS="${CLEANER_MAX_SECONDS:-900}"
# Exit after 3 minutes if the page never answered
GRACE_SECONDS=180
# Passes of the loop, not seconds: each pass is a sleep 2 plus the work, so this is 60 to 90 s.
# The page pings every 20 seconds, so that is three missed pings
IDLE_PASSES=30

mkdir -p "$WORK" "$DIR/done"
SESSION=$(cat "$DIR/session" 2>/dev/null)

# The log is written to the system partition: an open file on /mnt/us would get in the way of USB mode.
# The copy for reading over USB is refreshed after every command
say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$1" >> "$LOG"; }
publish_log() { cp "$LOG" "$DOCS/watcher.log" 2>/dev/null; }

# Reads with the retry of sql_write. The answer goes to sql_out, the error to sql_err.
# Without checking the exit code a busy database would look like an empty answer, and the
# "is there a registry entry" checks would work backwards
sql_read() {
    n=0
    while [ "$n" -lt 5 ]; do
        if sql_out=$(sqlite3 "$DB" "$1" 2>"$WORK/sqlerr"); then
            sql_err=""
            return 0
        fi
        sql_err=$(cat "$WORK/sqlerr" 2>/dev/null)
        case "$sql_err" in
            *locked* | *busy*) n=$((n + 1)); sleep 1 ;;
            *) return 1 ;;
        esac
    done
    return 1
}

# a real folder, not a symlink
is_real_subdir() {
    [ -d "$1" ] || return 1
    [ -L "$1" ] && return 1
    return 0
}

# The file done/<key>.js is the answer to the page, which loads it as a script
answer() {
    # quotes and line breaks from sqlite messages would break this script
    # shellcheck disable=SC1003  # the pattern is a literal backslash, not an escape
    text=$(printf '%s' "$2" | tr -d '"\\\r' | tr '\n' ' ')
    printf 'CLEANER_DONE("%s", "%s");\n' "$1" "$text" > "$DIR/done/$1.js"
    [ -s "$DIR/done/$1.js" ] || say "answer $1 not written: no space?"
}

refresh_list() {
    if sh "$DIR/scan.ash" > "$WORK/data.js"; then
        # the launcher adds the session tag, a rebuild has to put it back, otherwise
        # the page could not send a single command after a reload
        echo "var SESSION = \"$SESSION\";" >> "$WORK/data.js"
        mv "$WORK/data.js" "$DIR/data.js"
    else
        say "scan failed, list not updated"
    fi
}

# Writes documents/cleaner/removed/$1, an archive of the entries $3... of the folder $2. The
# name ends in $STAMP, the command's session and nonce, so a second delete of a folder does not
# write over the first one's archive. Renamed from .part only on success: a half-written
# archive would pass for a good one
write_archive() {
    wa_arc="$BACKUPS/$1"
    wa_dir="$2"
    shift 2
    if mkdir -p "$BACKUPS" 2>/dev/null && tar czf "$wa_arc.part" -C "$wa_dir" "$@" 2>/dev/null &&
        mv "$wa_arc.part" "$wa_arc"; then
        return 0
    fi
    rm -f "$wa_arc.part" 2>/dev/null
    return 1
}

# Copy of a folder before deletion: without it the files cannot be recovered. No archive,
# no delete: every caller keeps the folder when this returns 1, and ok_note tells the page which
archive_dir() {
    if write_archive "$1.$STAMP.tgz" "$MESQ" "$1"; then
        say "archive in documents/cleaner/removed/$1.$STAMP.tgz"
        return 0
    fi
    say "archive of $1 not written, $1 kept"
    ok_note="${ok_note:+$ok_note; }$1 kept: its archive was not written"
    return 1
}

# Unload the app first: appmgrd keeps a WAF loaded after you leave it, and a running Mesquite
# would lose its files mid-flight
unload_app() {
    lipc-set-prop com.lab126.appmgrd stop "app://$1" 2>/dev/null
}

# Checks before deleting an app. On refusal it answers the page right away and returns 1,
# on success it puts the code folder name into name. remove and reinstall call it before anything
# else, so a refusal stops everything
check_app() {
    id="$1"
    key="$2"
    is_system "$id" && { answer "$key" "err: system app"; say "skip $id: system"; publish_log; return 1; }
    [ "$id" = "$APP_ID" ] && { answer "$key" "err: this is Cleaner itself"; say "skip $id: this is Cleaner"; publish_log; return 1; }

    if ! sql_read "SELECT value FROM properties WHERE handlerId='$id' AND name='command' LIMIT 1"; then
        answer "$key" "err: registry unavailable"
        say "sqlite: $sql_err"
        publish_log
        return 1
    fi
    # An entry that does not point into mesquite is not Cleaner's to remove, its registry rows included:
    # otherwise Cleaner could unregister anything at all. The path from the registry is not used
    # as is: app_dir gives the folder name, and the path is built from it, otherwise a line like
    # .../mesquite/../../etc would lead rm outside mesquite
    if ! app_dir "$sql_out"; then
        answer "$key" "err: entry does not point to $MESQ"
        say "skip $id: path [$REG_PATH]"
        publish_log
        return 1
    fi
    name="$APP_DIR"
    if is_system_dir "$name" || [ "$MESQ/$name" = "$DIR" ]; then
        answer "$key" "err: system folder $name"
        say "skip $id: system folder"
        publish_log
        return 1
    fi
    return 0
}

# remove and reinstall: every check and every archive first, then the registry entry, and only then
# the files. Up to the registry write nothing is deleted, so when the code folder cannot be archived
# or appmgrd holds the registry, the app stays whole. $3 is the code folder from check_app, $4 the action
remove_app() {
    id="$1"
    key="$2"
    code_dir="$3"

    unload_app "$id"
    dir_rows_sql "$code_dir"
    if ! sql_read "$DIR_SQL AND handlerId != '$id'"; then
        answer "$key" "err: registry unavailable"
        say "sqlite: $sql_err"
        publish_log
        return
    fi
    shared=$(folder_user "$sql_out" "$code_dir")
    # the code folder is the app: without its archive nothing is deleted
    if [ -z "$shared" ] && is_real_subdir "$MESQ/$code_dir" && ! archive_dir "$code_dir"; then
        answer "$key" "err: $ok_note"
        publish_log
        return
    fi
    # The data, the localStorage and, for remove, the folder in documents/. Each one that passes its
    # checks and its archive goes into del_*, the others stay, and ok_note says why
    plan_data "$id"
    plan_box "$code_dir" "$id"
    del_src=""
    del_sdr=""
    [ "$4" = "remove" ] && plan_src "$id"

    # The archives are on a FAT written back later than the ext3 of the registry and the folders:
    # without sync a hard reset could keep the delete and lose the archive
    sync
    # one transaction, see sql_write: the entry goes whole or not at all
    if ! sql_write "DELETE FROM properties WHERE handlerId='$id';
DELETE FROM handlerIds WHERE handlerId='$id';"; then
        answer "$key" "err: registry not written, nothing deleted: $sql_err"
        say "sqlite: $sql_err"
        say "$id: registry not written, nothing deleted"
        publish_log
        return
    fi
    say "$id: registry entry removed"

    left=0
    [ -n "$del_data" ] && delete_path "$del_data"
    [ -n "$del_box" ] && delete_path "$del_box"
    if [ -n "$del_src" ] && delete_path "$del_src"; then
        [ -n "$del_sdr" ] && delete_path "$del_sdr"
        # the book disappears from the library after a rescan
        lipc-set-prop com.lab126.scanner doFullScan 1 2>/dev/null
    fi
    if [ -n "$shared" ]; then
        # the folder belongs to another registration too: only this app's entry goes
        ok_note="${ok_note:+$ok_note; }folder $code_dir kept, it is used by $shared"
        say "$id: folder $code_dir kept, used by $shared"
    elif is_real_subdir "$MESQ/$code_dir"; then
        delete_path "$MESQ/${code_dir:?}"
    elif [ -L "$MESQ/$code_dir" ]; then
        ok_note="${ok_note:+$ok_note; }$code_dir is a symlink and was kept"
        say "$id: $code_dir is a symlink, kept"
    else
        say "$id: there was no code folder"
    fi
    if [ "$left" = 1 ]; then
        ra_answer="err: entry removed, but $ok_note"
    else
        ra_answer="ok${ok_note:+: $ok_note}"
    fi
    answer "$key" "$ra_answer"
    say "$id: $ra_answer"
    publish_log
}

# Deletes what remove_app has checked and archived. The registry entry is gone by then, so a
# failure cannot be undone: ok_note tells the page what is left
delete_path() {
    rm -rf "$1" 2>/dev/null
    if [ -e "$1" ] || [ -L "$1" ]; then
        say "$1 was not deleted"
        ok_note="${ok_note:+$ok_note; }${1#"${CLEANER_ROOT:-}"} was not deleted"
        left=1
        return 1
    fi
    say "removed $1"
    return 0
}

# The launcher folder on the user disk: once it is gone, the book disappears from the library.
# Only remove takes it, and only if the launcher in it belongs to this app. The page does not
# send the path: find_src in common.ash finds it, by the same rules the list was built with.
# When the folder holds other files, only the launcher goes, with the .sdr the library made
# beside it. Archives what goes and puts the paths into del_src and del_sdr
plan_src() {
    del_src=""
    del_sdr=""
    ps_id="$1"
    [ "$ps_id" = "$APP_ID" ] && return 1
    ps_src=$(find_src "$ps_id")
    case $? in
        0) ;;
        2)
            say "more than one launcher in documents/ has id $ps_id, none of them deleted"
            ok_note="${ok_note:+$ok_note; }documents/ kept: more than one launcher has this id"
            return 1
            ;;
        *) return 1 ;;
    esac
    case "$ps_src" in
        "$DOCS" | "$DOCS"/*) return 1 ;;
        "$DOCUMENTS"/?*) ;;
        *) return 1 ;;
    esac

    # what goes into the archive, relative to documents/
    ps_rel=${ps_src#"$DOCUMENTS"/}
    set -- "$ps_rel"
    ps_sdr=""
    if [ -f "$ps_src" ]; then
        ps_dir=$(dirname "$ps_src")
        if [ -d "${ps_src%.sh}.sdr" ] && [ ! -L "${ps_src%.sh}.sdr" ]; then
            ps_sdr="${ps_src%.sh}.sdr"
            set -- "$@" "${ps_sdr#"$DOCUMENTS"/}"
        fi
        # what kept the folder, its first three files
        ps_other=$(foreign_files "$ps_dir" "$ps_id")
        ps_n=$(printf '%s\n' "$ps_other" | wc -l)
        ps_list=$(printf '%s\n' "$ps_other" | head -n 3 | tr '\n' ',' | sed 's/,$//; s/,/, /g')
        [ "$ps_n" -gt 3 ] && ps_list="$ps_list and $((ps_n - 3)) more"
        ok_note="${ok_note:+$ok_note; }documents/${ps_dir#"$DOCUMENTS"/} kept: it holds other files ($ps_list)"
    fi

    arc="documents-$(echo "$ps_rel" | tr '/' '-').$STAMP.tgz"
    if ! write_archive "$arc" "$DOCUMENTS" "$@"; then
        say "archive of $ps_rel not written, keeping it"
        ok_note="${ok_note:+$ok_note; }documents/$ps_rel kept: its archive was not written"
        return 1
    fi
    say "archive in documents/cleaner/removed/$arc"
    del_src="$ps_src"
    del_sdr="$ps_sdr"
    return 0
}

# The app's localStorage: Mesquite keeps it on the user disk, in $SANDBOX/<code folder>.
# Taken silently, as part of remove and reinstall. $1 is the code folder, $2 the app id.
# Archives it and puts its path into del_box
plan_box() {
    del_box=""
    pb_name="$1"
    is_safe "$pb_name" || return 1
    is_system_dir "$pb_name" && return 1
    [ "$pb_name" = "cleaner" ] && return 1
    is_real_subdir "$SANDBOX/$pb_name" || return 1
    # Another registration with the same code folder uses the same storage, see folder_user
    sql_read "SELECT handlerId, value FROM properties WHERE name='command' AND handlerId != '$2'" || return 1
    [ -n "$(folder_user "$sql_out" "$pb_name")" ] && return 1

    arc="sandbox-$pb_name.$STAMP.tgz"
    if ! write_archive "$arc" "$SANDBOX" "$pb_name"; then
        say "archive of the localStorage of $pb_name not written, keeping it"
        ok_note="${ok_note:+$ok_note; }localStorage kept: its archive was not written"
        return 1
    fi
    say "archive in documents/cleaner/removed/$arc"
    del_box="$SANDBOX/${pb_name:?}"
    return 0
}

# The folder Mesquite creates under the app id. On the Paperwhite 2 it holds whitelistCerts and
# invalidatedTimeStamp, while localStorage lives in $SANDBOX. Taken silently, as part of remove
# and reinstall. Archives it and puts its path into del_data
plan_data() {
    del_data=""
    pd_name="$1"
    is_safe "$pd_name" || return 1
    is_system "$pd_name" && return 1
    is_system_dir "$pd_name" && return 1
    [ "$MESQ/$pd_name" = "$DIR" ] && return 1
    is_real_subdir "$MESQ/$pd_name" || return 1
    # a folder with a manifest is an app, not its data
    [ -f "$MESQ/$pd_name/config.xml" ] && return 1
    # no dot in the name: not a data folder but firmware, see is_system_dir
    [ "${pd_name#*.}" = "$pd_name" ] && return 1
    # A folder the registry points at belongs to some app, even when it holds no manifest:
    # remove_app deletes it together with its entry. remove_dir refuses such a folder for the same reason
    sql_read "SELECT 1 FROM properties WHERE value GLOB '*$MESQ/$pd_name*' LIMIT 1" || return 1
    [ -n "$sql_out" ] && return 1

    archive_dir "$pd_name" || return 1
    del_data="$MESQ/${pd_name:?}"
    return 0
}

remove_dir() {
    name="$1"
    key="$2"
    [ "$name" = "cleaner" ] && { answer "$key" "err: this is Cleaner itself"; say "skip $name: this is Cleaner"; publish_log; return; }
    # the data folder is named by the id: deleting it would remove the files the running page is using
    [ "$name" = "$APP_ID" ] && { answer "$key" "err: this is Cleaner data"; say "skip $name: Cleaner data"; publish_log; return; }
    is_system_dir "$name" && { answer "$key" "err: system folder"; say "skip $name: system folder"; publish_log; return; }
    [ -L "$MESQ/$name" ] && { answer "$key" "err: $name is a symlink"; say "skip $name: symlink"; publish_log; return; }
    is_real_subdir "$MESQ/$name" || { answer "$key" "err: no such folder"; say "skip $name: no such folder"; publish_log; return; }

    # The app id comes from its own manifest, since the folder name says nothing about ownership.
    # A folder without config.xml is a data folder, which may go if its name is not the firmware's
    if [ -f "$MESQ/$name/config.xml" ]; then
        wid=$(widget_id "$MESQ/$name")
        if [ -z "$wid" ] || is_system "$wid"; then
            answer "$key" "err: looks like a system app ($wid)"
            say "skip $name: widget id [$wid]"
            publish_log
            return
        fi
    elif is_system "$name"; then
        answer "$key" "err: data of a system app"
        say "skip $name: data of a system app"
        publish_log
        return
    elif [ "${name#*.}" = "$name" ]; then
        # no dot in the name: firmware, see is_system_dir
        answer "$key" "err: firmware folder, not app data"
        say "skip $name: no manifest and no dot in the name"
        publish_log
        return
    fi

    # a folder that the registry points to is not an orphan: it can only be deleted together with
    # the entry. The same rule as in the list
    dir_rows_sql "$name"
    if ! sql_read "$DIR_SQL"; then
        answer "$key" "err: registry unavailable"
        say "sqlite: $sql_err"
        publish_log
        return
    fi
    if dir_registered "$sql_out" "$name"; then
        answer "$key" "err: folder is registered in appreg.db"
        say "skip $name: has a registry entry"
        publish_log
        return
    fi

    if ! archive_dir "$name"; then
        answer "$key" "err: $ok_note"
        publish_log
        return
    fi
    # on the disk before the folder goes, see remove_app
    sync
    if rm -rf "$MESQ/${name:?}" && [ ! -d "$MESQ/$name" ]; then
        answer "$key" "ok${ok_note:+: $ok_note}"
        say "removed dir $name"
    else
        answer "$key" "err: folder was not deleted"
        say "$name: folder was not deleted"
    fi
    publish_log
}

# A mark per malformed or unknown command, so that it is logged once and not on every pass
mark_bad() {
    seen="$DIR/done/_bad_$(echo "$1" | tr -cd 'A-Za-z0-9._-' | cut -c1-40)"
    [ -f "$seen" ] && return
    echo "$2" > "$seen"
    say "$2: $1"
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
        # remove: the app with its code, data, localStorage and the folder in documents/.
        # reinstall: the same without the folder in documents/, so the book stays and its next
        # tap installs the app from scratch. rmdir: a folder in mesquite no entry uses
        remove | reinstall | rmdir)
            is_safe "$target" || { mark_bad "$action:$target" "malformed command"; return; }
            alive=1
            changed=1
            # a note for the "ok" answer: what the command left in place
            ok_note=""
            # the archives this command writes share it, see write_archive
            STAMP="$SESSION.$nonce"
            if [ "$action" = rmdir ]; then
                remove_dir "$target" "$target.$nonce"
            else
                # check_app answers a refusal, remove_app the rest
                check_app "$target" "$target.$nonce" && remove_app "$target" "$target.$nonce" "$name" "$action"
            fi
            ;;
        *) mark_bad "$action:$target" "unknown command" ;;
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
        changed=0
        # Only lines the runtime wrote for this app, in the log's order, see "Who can send a
        # command" in docs/kindle-bridge.md. A line read again on a later pass is skipped by its
        # mark in done/. The first line goes when the window starts inside it
        tail -c "$TAIL_BYTES" "$SYSLOG" > "$WINDOW" 2>/dev/null
        first=1
        [ "$(wc -c < "$WINDOW")" -lt "$TAIL_BYTES" ] || first=2
        tail -n +"$first" "$WINDOW" |
            grep -o "^[^]]*mesquite\[[0-9][0-9]*\]: I $APP_RE:wafjs:CLEANER:[a-z][a-z]*:[A-Za-z0-9._-][A-Za-z0-9._-]*:[0-9][0-9]*:[0-9][0-9]*" |
            sed 's/.*:CLEANER:/CLEANER:/' > "$CMDS"
        # read splits each line at the colons, without a process per field for every ping
        while IFS=: read -r _ action target nonce session; do
            run "$action" "$target" "$nonce" "$session"
        done < "$CMDS"
        # a ping or a command of this session: the page is open and working
        if [ "$alive" = "1" ]; then
            seen_app=1
            idle=0
        fi
        [ "$changed" = "1" ] && refresh_list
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

# only this watcher's own folder: a newer watcher may be running beside it
rm -rf "$WORK"
# remove the pid file only if it is still ours: the next watcher may have overwritten it
[ "$(cat "$PID_FILE" 2>/dev/null)" = "$$" ] && rm -f "$PID_FILE"
say "watcher stopped"
publish_log

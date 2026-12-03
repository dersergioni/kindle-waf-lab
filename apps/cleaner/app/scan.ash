#!/bin/sh
# Builds the list of installed WAFs into a data file for the page.

# The paths and the checks shared with watcher.ash, which decides by the same rules
# shellcheck source=common.ash
. "$(dirname "$0")/common.ash"

SEEN="$WORK/seen"

mkdir -p "$WORK" 2>/dev/null

# Quotes, backslashes and control characters from the registry would break parsing of data.js
escape() {
    printf '%s' "$1" | sed 's/[[:cntrl:]]//g; s#\\#\\\\#g; s#"#\\"#g'
}

emit() {
    printf '  { "id": "%s", "dir": "%s", "kb": %s, "files": %s, "date": "%s", "system": %s, "self": %s, "orphan": %s, "data": %s, "dataDir": "%s", "dataKb": %s, "srcDir": "%s", "srcKb": %s, "boxDir": "%s", "boxKb": %s },\n' \
        "$(escape "$1")" "$(escape "$2")" "$3" "$4" "$5" "$6" "$7" "$8" "${9:-false}" "$(escape "${10}")" "${11:-0}" "$(escape "${12}")" "${13:-0}" "$(escape "${14}")" "${15:-0}"
}

# The list stops on an error the page shows. The message comes from sqlite3, so it is escaped
# like every other string in data.js
fatal() {
    printf 'var SCAN_ERROR = "%s";\n' "$(escape "$1")"
    echo "var APPS = [null];"
    echo "var SCAN_OK = 1;"
    rm -rf "$WORK"
    exit 0
}

# List of app ids. Without the registry the list stops, because an empty answer would look like
# "no registrations" and turn every folder into an "orphan"
ids=$(sqlite3 "$DB" "SELECT DISTINCT handlerId FROM properties WHERE name='command' AND value LIKE '%$MESQ/%'" 2>&1) ||
    fatal "registry unavailable: $(printf '%s\n' "$ids" | head -n 1)"

: > "$SEEN"
echo "var SCAN_ERROR = \"\";"
echo "var APPS = ["

# Read line by line: otherwise an id with spaces or quotes would split into several "apps"
printf '%s\n' "$ids" |
while IFS= read -r id; do
    is_safe "$id" || continue

    cmd=$(sqlite3 "$DB" "SELECT value FROM properties WHERE handlerId='$id' AND name='command' LIMIT 1" 2>/dev/null)
    # the code folder from the -c file://... part of the command, by the watcher's rule
    name=""
    app_dir "$cmd" && name="$APP_DIR"
    path="$REG_PATH"
    [ -n "$REG_RESOLVED" ] && printf '%s\n' "$REG_RESOLVED" >> "$SEEN"
    if is_system "$id" || is_system_dir "$name"; then system=true; else system=false; fi
    # An entry the watcher refuses for its path, through .. for example, is left out like one
    # outside mesquite: its remove button could only fail. Firmware stays, its row has no buttons
    [ -z "$name" ] && [ "$system" = "false" ] && continue

    # Size is counted only for a folder right in mesquite, so that a registry line cannot send du
    # across the whole user partition
    dir=""
    if [ -n "$name" ] && [ -d "$MESQ/$name" ]; then
        dir="$MESQ/$name"
    fi

    kb=0
    files=0
    when=""
    if [ -n "$dir" ]; then
        kb=$(du -sk "$dir" 2>/dev/null | cut -f1)
        files=$(find "$dir" -type f 2>/dev/null | wc -l | tr -d ' ')
        when=$(date -r "$dir" '+%Y-%m-%d %H:%M' 2>/dev/null)
    fi

    # another id that starts Cleaner's folder is Cleaner too: the watcher refuses it the same way
    if [ "$id" = "$APP_ID" ] || [ "$MESQ/$name" = "$DIR" ]; then self=true; else self=false; fi

    # The data folder, named after the app id, is shown in the app's row, not as an entry of its own
    data_dir=""
    data_kb=0
    if [ "${id#*.}" != "$id" ] && [ -d "$MESQ/$id" ] && [ ! -L "$MESQ/$id" ] && [ "$MESQ/$id" != "$path" ]; then
        data_dir="$MESQ/$id"
        data_kb=$(du -sk "$data_dir" 2>/dev/null | cut -f1)
        printf '%s\n' "$data_dir" >> "$SEEN"
    fi

    src_dir=""
    src_kb=0
    if [ "$system" = "false" ] && [ "$self" = "false" ]; then
        src_dir=$(find_src "$id")
        [ -n "$src_dir" ] && src_kb=$(du -sk "$src_dir" 2>/dev/null | cut -f1)
    fi

    # localStorage, on the user disk under the code folder name
    box_dir=""
    box_kb=0
    if [ "$system" = "false" ] && [ "$self" = "false" ] && [ -n "$name" ] &&
        [ -d "$SANDBOX/$name" ] && [ ! -L "$SANDBOX/$name" ]; then
        box_dir="$SANDBOX/$name"
        box_kb=$(du -sk "$box_dir" 2>/dev/null | cut -f1)
    fi

    emit "$id" "$path" "${kb:-0}" "${files:-0}" "$when" "$system" "$self" "false" "false" "$data_dir" "${data_kb:-0}" "$src_dir" "${src_kb:-0}" "$box_dir" "${box_kb:-0}"
done

# Folders with no registry entry: left over from half-removed apps.
# Compare against the paths from the registry, not a query by name: the registry may store a path
# without the trailing slash, and then a stock app would land here as an "orphan"
for dir in "$MESQ"/*; do
    [ -d "$dir" ] || continue
    # a symlink is not an app, Cleaner must not delete it
    [ -L "$dir" ] && continue
    name=$(basename "$dir")
    is_safe "$name" || continue
    grep -qxF "$dir" "$SEEN" 2>/dev/null && continue
    # An entry whose id the list skips, a path written another way or a value that mentions the
    # folder counts as registered too, by the same rule as in the watcher. A registry error keeps
    # the folder off the list
    dir_rows_sql "$name"
    rows=$(sqlite3 "$DB" "$DIR_SQL" 2>&1) || continue
    dir_registered "$rows" "$name" && continue

    kb=$(du -sk "$dir" 2>/dev/null | cut -f1)
    files=$(find "$dir" -type f 2>/dev/null | wc -l | tr -d ' ')
    when=$(date -r "$dir" '+%Y-%m-%d %H:%M' 2>/dev/null)
    # Cleaner's own working copy without registration: the app must not delete it
    if [ "$name" = "cleaner" ] || [ "$name" = "$APP_ID" ]; then self=true; else self=false; fi
    # a firmware folder is recognised both by a name from the list and by an id-like name
    if is_system_dir "$name" || is_system "$name"; then system=true; else system=false; fi
    # A manifest with a firmware id, or with none that can be read, is the firmware's, as in the
    # watcher. Without config.xml it is a data folder, and without a dot in the name the
    # firmware's, see is_system_dir
    if [ -f "$dir/config.xml" ]; then
        data=false
        wid=$(widget_id "$dir")
        if [ -z "$wid" ] || is_system "$wid"; then system=true; fi
    else
        data=true
    fi
    if [ "$data" = "true" ] && [ "${name#*.}" = "$name" ]; then
        system=true
        data=false
    fi
    emit "$name" "$dir" "${kb:-0}" "${files:-0}" "$when" "$system" "$self" "true" "$data" "" "0" "" "0"
done

rm -rf "$WORK"
echo "  null"
echo "];"
echo "var SCAN_OK = 1;"

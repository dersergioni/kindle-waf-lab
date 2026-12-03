#!/bin/sh
# Shared by the launcher, scan.ash and watcher.ash: the paths, the registry write and the checks
# that decide what Cleaner may delete. Kept in one file, so that the list the page shows and the
# checks the watcher makes before a delete cannot drift apart. Loaded with ".", never run on its own.

# The variables are used by the scripts that load this file
# shellcheck disable=SC2034

# Every device path starts with CLEANER_ROOT, empty on the Kindle. tests/run.sh sets it to a
# folder that mirrors the device tree
APP_ID="io.github.dersergioni.cleaner"
DB="${CLEANER_ROOT:-}/var/local/appreg.db"
MESQ="${CLEANER_ROOT:-}/var/local/mesquite"
# Cleaner's own working copy, recreated by the launcher at every start
DIR="$MESQ/cleaner"
# Temporary files, a folder per process: the launcher's scan, the watcher and the scans it runs
# can overlap, and so can an old watcher the launcher failed to stop with the new one. None of
# them may delete or overwrite the files of another
WORK="$DIR/work/$$"
# localStorage of every WAF, in a folder named after its code folder
SANDBOX="${CLEANER_ROOT:-}/mnt/us/.active_content_sandbox"
DOCUMENTS="${CLEANER_ROOT:-}/mnt/us/documents"
# Cleaner's folder on the user disk: logs, registry backups and archives of deleted apps
DOCS="$DOCUMENTS/cleaner"
SYSLOG="${CLEANER_ROOT:-}/var/log/messages"
# On the system partition: the user disk disappears in USB mode, and the pid must stay readable
PID_FILE="${CLEANER_ROOT:-}/var/local/cleaner-watcher.pid"

# One transaction on the registry: every script that writes it has this function, explained in
# examples/app-template/app/template.sh. tests/run.sh runs this copy and checks the others against it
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

# Firmware and jailbreak app ids
is_system() {
    case "$1" in
        com.lab126.* | com.amazon.* | tech.hackerdude.* | org.kindlemodding.*) return 0 ;;
        *) return 1 ;;
    esac
}

# Folders of the firmware and known add-ons: their names have no dots, so prefixes do not help.
# A data folder is named after an app id, which has a dot, so a folder with neither a dot nor a
# manifest is the firmware's as well, shared for one
is_system_dir() {
    case "$1" in
        store | browser | pillow | search | home | reader | payment | audibleupsell | shared | features | mesquito | kual | kmc | mkk | hotfix) return 0 ;;
        *) return 1 ;;
    esac
}

# The folder a registry command starts its app from, the file://... part after -c, in one
# spelling, so that the checks can compare it as text. mesquite//foo/ and mesquite/./foo/. name
# the same folder as mesquite/foo, so repeated slashes, . parts and the trailing slash go.
# REG_PATH keeps a .. part: a path through .. never equals a folder in mesquite, and the watcher
# refuses such an entry. REG_RESOLVED applies it as text: it is what the checks that keep a
# folder use, and for them keeping one folder too many is the safe mistake. Both are empty when the
# command has no file:// folder. Shell built-ins only: the list runs this for every registration,
# and each process costs time on the Paperwhite 2's one core
reg_path() {
    REG_PATH=""
    REG_RESOLVED=""
    rp_url="${1##*-c file://}"
    [ "$rp_url" != "$1" ] || return 0
    rp_url="${rp_url%% *}"
    [ -n "$rp_url" ] || return 0
    # part by part: the trailing / the loop adds ends it
    rp_rest="$rp_url/"
    while [ -n "$rp_rest" ]; do
        rp_part="${rp_rest%%/*}"
        rp_rest="${rp_rest#*/}"
        case "$rp_part" in
            "" | .) ;;
            ..)
                REG_PATH="$REG_PATH/.."
                REG_RESOLVED="${REG_RESOLVED%/*}"
                ;;
            *)
                REG_PATH="$REG_PATH/$rp_part"
                REG_RESOLVED="$REG_RESOLVED/$rp_part"
                ;;
        esac
    done
    REG_PATH="${REG_PATH:-/}"
    REG_RESOLVED="${REG_RESOLVED:-/}"
}

# The code folder of the app the command $1 starts, put into APP_DIR, when it is a folder right
# in mesquite with a plain name. Returns 1 otherwise: such an entry is not Cleaner's to remove,
# so the watcher refuses it and the list leaves it out, like an entry outside mesquite
app_dir() {
    reg_path "$1"
    APP_DIR="${REG_PATH##*/}"
    [ "$REG_PATH" = "$MESQ/$APP_DIR" ] && is_safe "$APP_DIR"
}

# Prints the id of the first row of $1 ("id|value", read by the caller, so that a registry error
# reaches it) that uses the folder mesquite/$2: its command starts an app from the folder,
# however reg_path finds it written, or its value names the folder or a file in it. A longer
# name that begins with this one, tmpl2 for tmpl, is another folder
folder_user() {
    printf '%s\n' "$1" | while IFS= read -r fu_line; do
        fu_value="${fu_line#*|}"
        reg_path "$fu_value"
        fu_named=0
        case "$fu_value" in
            *"$MESQ/$2" | *"$MESQ/$2"[!A-Za-z0-9._-]*) fu_named=1 ;;
        esac
        if [ "$REG_RESOLVED" = "$MESQ/$2" ] || [ "$fu_named" = 1 ]; then
            printf '%s\n' "${fu_line%%|*}"
            break
        fi
    done
    return 0
}

# Whether the registry holds on to the folder mesquite/$2, so that it is no orphan: it is named
# after a registered id, a command starts an app from it or a value names it, by the rule of
# folder_user. $1 is the rows "id|value" that the query from dir_rows_sql selects, read by the
# caller. The rule of folder_user also keeps a folder that a remove would delete when another
# entry uses it
dir_registered() {
    case "
$1" in
        *"
$2|"*) return 0 ;;
    esac
    [ -n "$(folder_user "$1" "$2")" ]
}
# The query for the rows dir_registered needs, put into DIR_SQL: every command, and every value
# that names the folder mesquite/$1. $1 is a name is_safe has passed
dir_rows_sql() {
    DIR_SQL="SELECT handlerId, value FROM properties WHERE (name='command' OR value GLOB '*$MESQ/$1*')"
}

# The app id in the manifest of the folder $1. The attributes of <widget> may span several lines
widget_id() {
    tr '\n' ' ' < "$1/config.xml" | sed -n 's#.*<widget[^>]*id="\([^"]*\)".*#\1#p'
}

# The name goes into SQL, into a path and into a file name: only simple names pass.
# ., .. and hidden names are cut off separately, otherwise rm -rf would climb up the tree
is_safe() {
    case "$1" in
        "" | . | .. | *..* | */* | .* | -*) return 1 ;;
        *[!A-Za-z0-9._-]*) return 1 ;;
    esac
    [ "${#1}" -le 64 ] || return 1
    return 0
}

# What in a launcher folder is not part of the app, one path per line, relative to the folder
# and sorted. Nothing printed means the whole folder may go. The app is its launchers, the .sdr
# folders the library makes beside them, what a web app is made of, its .ash helpers and its
# logs, and the ._* and .DS_Store files a Mac leaves on FAT. Anything else is the user's or
# another app's: a book, a .txt (the library shows it as a book), another launcher, a symlink.
# A folder that cannot be listed in full counts as holding something else.
# $1 is the folder, $2 the app id
foreign_files() {
    { (cd "$1" && find .) 2>/dev/null || echo "./(unreadable)"; } | while IFS= read -r ff; do
        [ "$ff" = "." ] && continue
        case "$ff" in
            # what is inside an .sdr belongs to the book the .sdr stands beside
            */*.sdr/*) continue ;;
            ./*.sdr)
                ff_book="$1/${ff#./}"
                ff_book="${ff_book%.sdr}.sh"
                if [ -d "$1/$ff" ] && [ ! -L "$1/$ff" ] && [ -f "$ff_book" ] && [ ! -L "$ff_book" ] &&
                    grep -qF "APP_ID=\"$2\"" "$ff_book" 2>/dev/null; then
                    continue
                fi
                printf '%s\n' "${ff#./}"
                continue
                ;;
        esac
        if [ -L "$1/$ff" ]; then
            printf '%s\n' "${ff#./}"
            continue
        fi
        [ -d "$1/$ff" ] && continue
        case "${ff##*/}" in
            .DS_Store | ._*) continue ;;
            *.sh) grep -qF "APP_ID=\"$2\"" "$1/$ff" 2>/dev/null && continue ;;
            *.html | *.htm | *.js | *.css | *.json | *.xml | *.png | *.jpg | *.jpeg | *.gif | *.svg | *.ico) continue ;;
            *.woff | *.woff2 | *.ttf | *.otf | *.ash | *.log) continue ;;
        esac
        printf '%s\n' "${ff#./}"
    done | LC_ALL=C sort
}

# What to delete in documents/ together with the app. The launcher is a .sh with the line
# APP_ID="<id>", as HW Info's, the template's and KAnki's are. Only one level deep.
# The answer is the whole folder when it holds nothing but the app (see foreign_files),
# otherwise only the launcher itself: the folder holds the user's files or other apps' books.
# Prints the path and returns 0, returns 1 when there is nothing to delete, and 2 when more
# than one launcher has this id, in two folders or beside other files: a copy or a backup among
# them, and which one belongs to the app cannot be told, so documents/ is left alone
find_src() {
    fs_dir=""
    fs_launcher=""
    fs_launchers=0
    for sh in "$DOCUMENTS"/*/*.sh; do
        [ -f "$sh" ] || continue
        [ -L "$sh" ] && continue
        grep -qF "APP_ID=\"$1\"" "$sh" 2>/dev/null || continue
        src=$(dirname "$sh")
        # a launcher in a second folder, whatever its name
        [ -n "$fs_dir" ] && [ "$src" != "$fs_dir" ] && return 2
        fs_dir="$src"
        fs_launcher="$sh"
        fs_launchers=$((fs_launchers + 1))
    done
    [ -n "$fs_dir" ] || return 1
    case "$(basename "$fs_dir")" in
        .* | *[!A-Za-z0-9._-]*) return 1 ;;
    esac
    [ -L "$fs_dir" ] && return 1
    if [ -z "$(foreign_files "$fs_dir" "$1")" ]; then
        printf '%s\n' "$fs_dir"
        return 0
    fi
    [ "$fs_launchers" -eq 1 ] || return 2
    case "$(basename "$fs_launcher")" in
        .* | *[!A-Za-z0-9._-]*) return 1 ;;
    esac
    printf '%s\n' "$fs_launcher"
    return 0
}

#!/bin/sh
# Tests for Cleaner's launcher, list and delete rules, run on a computer against a fake device
# tree. Every case builds a fresh tree, runs cleaner.sh, scan.ash or watcher.ash in it, and
# checks what is left. lipc-set-prop is a stub that records its calls.
#
# Usage: apps/cleaner/tests/run.sh
# With busybox installed, the scripts run under BusyBox ash with BusyBox tools first in PATH,
# as on the Kindle. Without it they run with the system shell and tools, which REQUIRE_BUSYBOX=1
# (set in CI) turns into a failure. KEEP=1 keeps the trees for a look afterwards.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
APP="$HERE/../app"
# every tree and every rm -rf below sits inside TMP
TMP=$(mktemp -d) || exit 1
if [ "${KEEP:-}" = 1 ]; then echo "trees in $TMP"; else trap 'rm -rf "$TMP"' EXIT; fi

command -v sqlite3 > /dev/null 2>&1 || { echo "sqlite3 is needed: the scripts read and write the registry with it"; exit 1; }

if command -v busybox > /dev/null 2>&1; then
    mkdir "$TMP/busybox"
    bb=$(command -v busybox)
    for applet in $(busybox --list); do ln -s "$bb" "$TMP/busybox/$applet"; done
    PATH="$TMP/busybox:$PATH"
    [ "$(command -v sh)" = "$TMP/busybox/sh" ] || { echo "sh does not resolve to BusyBox"; exit 1; }
    echo "running under $(busybox | head -n 1)"
elif [ "${REQUIRE_BUSYBOX:-}" = 1 ]; then
    echo "busybox not found, and REQUIRE_BUSYBOX=1"
    exit 1
else
    echo "busybox not found: running with the system shell and tools"
fi

# the firmware tools the scripts call. The stub's own text, not expanded here
mkdir "$TMP/stubs"
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "$*" >> "$LIPC_CALLS"\n' > "$TMP/stubs/lipc-set-prop"
chmod +x "$TMP/stubs/"*
PATH="$TMP/stubs:$PATH"
export PATH

SESSION=1790500000
CLEANER="io.github.dersergioni.cleaner"
TEMPLATE="io.github.dersergioni.template"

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
# every path given exists / none of them exists, symlinks included
present() { for p in "$@"; do [ -e "$p" ] || [ -L "$p" ] || return 1; done; }
absent() { for p in "$@"; do if [ -e "$p" ] || [ -L "$p" ]; then return 1; fi; done; }
# the file exists and does not hold the text: a missing file must not pass for an empty one
lacks() { [ -f "$1" ] && ! grep -qF -- "$2" "$1"; }

# ---------- The fake device ----------

# A registration as the launchers write it: the id and three properties
reg() {
    sqlite3 "$DB" "INSERT INTO handlerIds VALUES('$1');
INSERT INTO properties VALUES('$1','command','/usr/bin/mesquite -l $1 -c file://$2/${3:+ $3}');
INSERT INTO properties VALUES('$1','lipcId','$1');
INSERT INTO properties VALUES('$1','supportedOrientation','U');"
}
waf() {
    mkdir -p "$MESQ/$1"
    printf '<widget id="%s" version="1.0">\n' "$2" > "$MESQ/$1/config.xml"
    echo '<html></html>' > "$MESQ/$1/index.html"
}
launcher() {
    mkdir -p "$DOCUMENTS/$(dirname "$1")"
    printf '#!/bin/sh\n# Name: %s\nAPP_ID="%s"\n' "$1" "$2" > "$DOCUMENTS/$1"
}

case_no=0
fresh() {
    case_no=$((case_no + 1))
    R="$TMP/case$case_no"
    # what the test itself records stays outside the device tree
    OUT="$TMP/out$case_no"
    DB="$R/var/local/appreg.db"
    MESQ="$R/var/local/mesquite"
    DIR="$MESQ/cleaner"
    DOCUMENTS="$R/mnt/us/documents"
    REMOVED="$DOCUMENTS/cleaner/removed"
    BOX="$R/mnt/us/.active_content_sandbox"
    SYSLOG="$R/var/log/messages"
    LIPC_CALLS="$OUT/lipc.calls"
    export LIPC_CALLS
    mkdir -p "$OUT" "$MESQ" "$DOCUMENTS/cleaner" "$BOX" "$R/var/log" "$R/etc"
    : > "$SYSLOG"
    : > "$LIPC_CALLS"
    echo "root:x:0:0" > "$R/etc/passwd"

    # the schema of appreg.db on the Paperwhite 2, the tables Cleaner touches
    sqlite3 "$DB" "CREATE TABLE interfaces ( interface TEXT PRIMARY KEY NOT NULL ON CONFLICT IGNORE );
CREATE TABLE handlerIds ( handlerId TEXT PRIMARY KEY NOT NULL ON CONFLICT IGNORE );
CREATE TABLE properties ( handlerId TEXT NOT NULL REFERENCES handlerIds( handlerId ), name TEXT NOT NULL, value TEXT, PRIMARY KEY (handlerId, name) ON CONFLICT REPLACE );
INSERT INTO interfaces VALUES('application');"

    # firmware: an app with extra arguments after the folder, and a shared folder
    reg com.lab126.browser "$MESQ/browser" "-j"
    waf browser com.lab126.browser
    mkdir -p "$MESQ/shared"

    # Cleaner itself, installed the way the launcher does it
    reg "$CLEANER" "$DIR"
    mkdir -p "$DIR/done" "$MESQ/$CLEANER" "$BOX/cleaner"
    cp "$APP/common.ash" "$APP/scan.ash" "$APP/watcher.ash" "$DIR/"
    echo "$SESSION" > "$DIR/session"
    launcher cleaner/cleaner.sh "$CLEANER"

    # the template with all four folders: code, data, localStorage and its book
    reg "$TEMPLATE" "$MESQ/template"
    waf template "$TEMPLATE"
    mkdir -p "$MESQ/$TEMPLATE" "$BOX/template/resource/LocalStorage"
    echo x > "$MESQ/$TEMPLATE/invalidatedTimeStamp"
    echo db > "$BOX/template/resource/LocalStorage/file__0.localstorage"
    launcher template/template.sh "$TEMPLATE"
    echo '<html></html>' > "$DOCUMENTS/template/index.html"
    # what such a folder holds on the device besides the code: the launcher's log, the .sdr the
    # library makes beside every book, and the files a Mac leaves when copying to FAT
    mkdir -p "$DOCUMENTS/template/css" "$DOCUMENTS/template/img" "$DOCUMENTS/template/template.sdr"
    echo 'body {}' > "$DOCUMENTS/template/css/style.css"
    echo png > "$DOCUMENTS/template/img/icon.png"
    echo start > "$DOCUMENTS/template/launcher.log"
    echo pos > "$DOCUMENTS/template/template.sdr/template.pds"
    echo mac > "$DOCUMENTS/template/._index.html"
    echo mac > "$DOCUMENTS/template/.DS_Store"

    # two registrations sharing one code folder and its localStorage,
    # and a book folder shared with another app
    reg com.example.notes "$MESQ/notes"
    reg com.example.shared "$MESQ/notes"
    waf notes com.example.notes
    mkdir -p "$BOX/notes"
    echo db > "$BOX/notes/file__0.localstorage"
    launcher lab/notes.sh com.example.notes
    launcher lab/other.sh com.example.other
    mkdir -p "$DOCUMENTS/lab/notes.sdr" "$DOCUMENTS/lab/other.sdr"
    echo pos > "$DOCUMENTS/lab/notes.sdr/notes.pds"
    echo pos > "$DOCUMENTS/lab/other.sdr/other.pds"

    # one launcher in two folders, a copy among them
    reg io.github.dersergioni.hwinfo "$MESQ/hwinfo"
    waf hwinfo io.github.dersergioni.hwinfo
    launcher hwinfo/hwinfo.sh io.github.dersergioni.hwinfo
    launcher "My Backup/hwinfo.sh" io.github.dersergioni.hwinfo

    # entries that point outside mesquite: elsewhere on the disk, and out of the tree with ..
    reg com.example.kual "$R/mnt/us/extensions/kual"
    mkdir -p "$R/mnt/us/extensions/kual" "$MESQ/com.example.kual"
    echo x > "$MESQ/com.example.kual/whitelistCerts"
    reg com.example.escape "$MESQ/../../../etc"

    # leftovers: a code folder and a data folder nothing is registered for, and a symlink
    waf notes_old com.example.notes
    mkdir -p "$MESQ/com.example.gone"
    echo x > "$MESQ/com.example.gone/whitelistCerts"
    ln -s template "$MESQ/link"
}

# ---------- Running the scripts ----------

scan() { CLEANER_ROOT="$R" sh "$DIR/scan.ash" > "$OUT/data.js"; }

# A sqlite3 that does $2 when its arguments match the pattern $1 and is the real one otherwise,
# and a run with it first in PATH: a registry that fails in one particular way
fake_sqlite() {
    mkdir -p "$OUT/bin"
    printf '#!/bin/sh\ncase "$*" in %s) %s ;; esac\nexec "%s" "$@"\n' "$1" "$2" "$(command -v sqlite3)" > "$OUT/bin/sqlite3"
    chmod +x "$OUT/bin/sqlite3"
}
# A program $1 with the shell code $2 as its body, first in PATH for with_fake
fake_bin() {
    mkdir -p "$OUT/bin"
    printf '#!/bin/sh\n%s\n' "$2" > "$OUT/bin/$1"
    chmod +x "$OUT/bin/$1"
}
with_fake() (
    PATH="$OUT/bin:$PATH"
    export PATH
    "$@"
)

# The row of one app in data.js, and whether it holds a field
row() { grep -F "\"id\": \"$1\"," "$OUT/data.js"; }
row_has() { row "$1" | grep -qF -- "$2"; }

nonce=1790500001000
# A command line as the runtime writes it for a page's kindle.device.log
send() {
    nonce=$((nonce + 1000))
    printf 'Nov 26 21:00:00 kindle user.info mesquite[1234]: I %s:wafjs:CLEANER:%s:%s:%s:%s:\n' \
        "$CLEANER" "$1" "$2" "${3:-$nonce}" "${4:-$SESSION}" >> "$SYSLOG"
}

# One pass of the watcher: it reads the log, runs the commands and exits at the time limit.
# Its stderr goes to a file, as on the Kindle, where the launcher detaches it
watch() { CLEANER_ROOT="$R" CLEANER_MAX_SECONDS=1 sh "$DIR/watcher.ash" 2>> "$OUT/watcher.err"; }

answer() { cat "$DIR/done/$1".[0-9]*.js 2>/dev/null; }
answered() { answer "$1" | grep -qF -- "$2"; }
rows() { [ "$(sqlite3 "$DB" "SELECT count(*) FROM properties WHERE handlerId='$1'")" = "$2" ]; }
# an archive of this session named $1 lists $2, or one of its files holds the text $2
archived() {
    for ar_f in "$REMOVED/$1.$SESSION".[0-9]*.tgz; do
        [ -s "$ar_f" ] && tar tzf "$ar_f" | grep -qF -- "$2" && return 0
    done
    return 1
}
archive_holds() {
    for ar_f in "$REMOVED/$1.$SESSION".[0-9]*.tgz; do
        [ -s "$ar_f" ] && tar xzOf "$ar_f" | grep -qF -- "$2" && return 0
    done
    return 1
}
archives_of() { set -- "$REMOVED/$1.$SESSION".[0-9]*.tgz; [ -e "$1" ] && echo "$#" || echo 0; }
called() { grep -qxF -- "$1" "$LIPC_CALLS"; }
no_archives() { [ -z "$(ls -A "$REMOVED" 2>/dev/null)" ]; }
# no process left its temporary folder in work/
no_work() { [ -z "$(ls -A "$DIR/work" 2>/dev/null)" ]; }
# watcher.log has a line with $1 and a later one with $2: the log is read to see what happened in what order
logged_before() {
    lb_first=$(grep -nF -- "$1" "$DIR/watcher.log" | head -n 1 | cut -d: -f1)
    lb_then=$(grep -nF -- "$2" "$DIR/watcher.log" | head -n 1 | cut -d: -f1)
    [ -n "$lb_first" ] && [ -n "$lb_then" ] && [ "$lb_first" -lt "$lb_then" ]
}

# Everything a command could change: every path outside Cleaner's own two folders,
# and every registry row of both tables
snapshot() {
    {
        (cd "$R" && find . \( -path ./var/local/mesquite/cleaner -o -path ./mnt/us/documents/cleaner \) -prune -o -print)
        sqlite3 "$DB" "SELECT 'reg ' || handlerId || ' ' || name || ' ' || value FROM properties" 2>/dev/null
        sqlite3 "$DB" "SELECT 'reg ' || handlerId FROM handlerIds" 2>/dev/null
    } | LC_ALL=C sort
}
before() { snapshot > "$OUT/before"; }
unchanged() { snapshot > "$OUT/after" && cmp -s "$OUT/before" "$OUT/after"; }
# Since before(): nothing appeared, and whatever went is one of the given paths, a path
# under one of them, or a registry row of a given "reg <id>"
only_gone() {
    snapshot > "$OUT/after"
    [ -z "$(LC_ALL=C comm -13 "$OUT/before" "$OUT/after")" ] || return 1
    LC_ALL=C comm -23 "$OUT/before" "$OUT/after" > "$OUT/gone"
    while IFS= read -r line; do
        allowed=0
        for p in "$@"; do
            case "$line" in "$p" | "$p"/* | "$p "*) allowed=1 ;; esac
        done
        [ "$allowed" = 1 ] || return 1
    done < "$OUT/gone"
}

# ---------- Shared code ----------

echo "-- cleaner.sh installs what the page and the watcher need"
copied=" $(sed -n 's/^for f in \(.*\); do$/\1/p' "$APP/cleaner.sh") "
copies_all() {
    for f in "$APP"/*.ash "$APP"/*.html "$APP"/*.js "$APP"/*.xml; do
        case "$copied" in *" $(basename "$f") "*) ;; *) echo "not copied: $(basename "$f")"; return 1 ;; esac
    done
}
check "the launcher copies every helper, page and manifest file" copies_all

echo "-- every script that writes the registry does it the tested way"
# HW Info's and the template's launchers and the uninstall books are standalone scriptlets, so each
# carries its own copy of sql_write. The copy in common.ash is the one the cases below run, and the
# others must match it
REPO="$HERE/../../.."
sql_write_of() { sed -n '/^sql_write() {$/,/^}$/p' "$1"; }
same_sql_write() {
    ref=$(sql_write_of "$APP/common.ash")
    [ -n "$ref" ] || return 1
    for f in "$@"; do
        [ "$(sql_write_of "$REPO/$f")" = "$ref" ] || { echo "differs: $f"; return 1; }
    done
}
check "the launchers and the uninstall books carry the tested sql_write" same_sql_write \
    apps/cleaner/cleaner_uninstall.sh \
    apps/hwinfo/app/hwinfo.sh apps/hwinfo/hwinfo_uninstall.sh \
    examples/app-template/app/template.sh examples/app-template/template_uninstall.sh
# a write that goes around it: sqlite3 called with SQL that changes the registry
direct_writes() {
    find "$REPO/apps" "$REPO/examples" -path '*/tests' -prune -o \( -name '*.sh' -o -name '*.ash' \) -print |
        while IFS= read -r f; do grep -HnE 'sqlite3 [^|]*"(INSERT|DELETE|UPDATE|REPLACE|BEGIN)' "$f"; done
}
check "no script writes the registry around sql_write" [ -z "$(direct_writes)" ]

# ---------- The launcher ----------

# The book as the deploy script leaves it in documents/cleaner, and a tap on it. The watcher it
# starts inherits the short time limit, and the stub lipc-set-prop records stop and start
install_book() { cp "$APP"/* "$DOCUMENTS/cleaner/"; }
launch() { CLEANER_ROOT="$R" CLEANER_MAX_SECONDS=1 sh "$DOCUMENTS/cleaner/cleaner.sh" 2>> "$OUT/launcher.err"; }
appmgrd_calls() { grep -o 'appmgrd [a-z]* app://[a-z.]*' "$LIPC_CALLS" | tr '\n' ' '; }

echo "-- cleaner.sh launches Cleaner"
fresh
install_book
launch
check "the working copy is installed" present "$DIR/index.html" "$DIR/watcher.ash" "$DIR/common.ash"
check "the session tag is the launch time" grep -q '^[0-9]\{10\}$' "$DIR/session"
check "Cleaner is registered with its working copy" \
    [ "$(sqlite3 "$DB" "SELECT value FROM properties WHERE handlerId='$CLEANER' AND name='command'")" = \
    "/usr/bin/mesquite -l $CLEANER -c file://$DIR/" ]
check "the registry is backed up" present "$DOCUMENTS/cleaner/appreg.db.$(cat "$DIR/session").bak"
check "the list is built, with the session tag" grep -q "var SESSION = \"$(cat "$DIR/session")\"" "$DIR/data.js"
check "the app is stopped, then started" [ "$(appmgrd_calls)" = "appmgrd stop app://$CLEANER appmgrd start app://$CLEANER " ]
check "the launch is logged" grep -q "^launch rc=0" "$DOCUMENTS/cleaner/launcher.log"

echo "-- the running page is unloaded before its files go"
fresh
install_book
# the working copy of the previous launch, which a loaded page still uses
echo old > "$DIR/old-copy"
fake_bin lipc-set-prop "echo \"\$*\" >> '$LIPC_CALLS'
case \"\$*\" in *'appmgrd stop'*) [ -f '$DIR/old-copy' ] && echo yes > '$OUT/stopped-first' ;; esac
exit 0"
with_fake launch
check "stop comes while the old working copy is still there" [ -f "$OUT/stopped-first" ]
check "and the app is started after it" [ "$(appmgrd_calls)" = "appmgrd stop app://$CLEANER appmgrd start app://$CLEANER " ]

echo "-- registry backups after the clock was set back"
fresh
install_book
# three backups from launches while the clock ran ahead: their numbers are larger than this one's
for n in 1999999991 1999999992 1999999993; do
    cp "$DB" "$DOCUMENTS/cleaner/appreg.db.$n.bak"
done
launch
backups() { set -- "$DOCUMENTS/cleaner"/appreg.db.*.bak; echo "$#"; }
check "this launch's backup is kept" present "$DOCUMENTS/cleaner/appreg.db.$(cat "$DIR/session").bak"
check "three are kept" [ "$(backups)" = 3 ]
check "the oldest of the others went" absent "$DOCUMENTS/cleaner/appreg.db.1999999991.bak"

echo "-- the pid file names another app's watcher"
fresh
install_book
# The number in the pid file outlives a reboot on /var/local, so after one it may belong to any
# process: here a process that /proc shows as HW Info's watcher, which must live on
sleep 20 &
other=$!
mkdir -p "$R/proc/$other"
printf 'sh\000%s\000' "$R/var/local/mesquite/hwinfo/watcher.ash" > "$R/proc/$other/cmdline"
echo "$other" > "$R/var/local/cleaner-watcher.pid"
launch
check "HW Info's watcher is left alone" kill -0 "$other"
kill "$other" 2>/dev/null
wait "$other" 2>/dev/null

echo "-- the pid file names Cleaner's own watcher"
fresh
install_book
sleep 20 &
own=$!
mkdir -p "$R/proc/$own"
printf 'sh\000%s\000' "$DIR/watcher.ash" > "$R/proc/$own/cmdline"
echo "$own" > "$R/var/local/cleaner-watcher.pid"
launch
wait "$own"
check "the old watcher is stopped" [ "$?" -gt 128 ]

# ---------- The list ----------

echo "-- scan.ash builds the list"
fresh
# a firmware entry whose path the watcher would refuse: firmware is listed whatever its path
reg com.lab126.odd "$MESQ/browser/../odd"
# another id that starts Cleaner's own folder
reg com.example.copycat "$DIR"
scan
check "the list is complete" grep -q "SCAN_OK = 1" "$OUT/data.js"
# sizes are not checked: du counts blocks, and they differ between file systems
check "the template row has its data folder" row_has "$TEMPLATE" "\"dataDir\": \"$MESQ/$TEMPLATE\""
check "the template row has its book folder" row_has "$TEMPLATE" "\"srcDir\": \"$DOCUMENTS/template\""
check "the template row has its localStorage" row_has "$TEMPLATE" "\"boxDir\": \"$BOX/template\""
check "a firmware app is tagged system" row_has com.lab126.browser '"system": true'
check "a firmware folder is tagged system" row_has shared '"system": true'
check "Cleaner's own row is tagged self" row_has "$CLEANER" '"self": true'
check "another entry for Cleaner's folder is tagged self" row_has com.example.copycat '"self": true'
check "an entry outside mesquite and its data folder are left out" lacks "$OUT/data.js" com.example.kual
check "an entry that climbs out of mesquite is left out" lacks "$OUT/data.js" com.example.escape
check "a firmware entry with such a path is still listed" row_has com.lab126.odd '"system": true'
check "its row counts no folder" row_has com.lab126.odd '"dir": "'"$MESQ"'/browser/../odd", "kb": 0, "files": 0'
check "a shared book folder offers only the launcher" row_has com.example.notes "\"srcDir\": \"$DOCUMENTS/lab/notes.sh\""
check "a launcher found in two folders offers nothing in documents/" row_has io.github.dersergioni.hwinfo '"srcDir": ""'
check "an unregistered code folder is an orphan" row_has notes_old '"orphan": true, "data": false'
check "a folder without a manifest is app data" row_has com.example.gone '"orphan": true, "data": true'
check "a symlink gets no row" lacks "$OUT/data.js" '"id": "link"'
check "the scan leaves no work files" no_work

fresh
echo "not a database" > "$DB"
scan
check "an unreadable registry is an error, not an empty list" grep -q 'SCAN_ERROR = "registry unavailable' "$OUT/data.js"
check "a scan that stops on an error leaves no work files" no_work
fresh
# an error with a backslash at the end, which would escape the closing quote in data.js
fake_sqlite '*"SELECT DISTINCT"*' "printf '%s\\n' 'Error: no such file C:\\kindle\\' >&2; exit 1"
with_fake scan
check "the error stays a valid string in data.js" \
    grep -qxF 'var SCAN_ERROR = "registry unavailable: Error: no such file C:\\kindle\\";' "$OUT/data.js"

# ---------- Deleting an app ----------

echo "-- remove"
fresh
before
send remove "$TEMPLATE"
watch
check "the answer is ok" answered "$TEMPLATE" '"ok")'
check "the code folder was archived" archived template template/config.xml
check "the data folder was archived" archived "$TEMPLATE" "$TEMPLATE/invalidatedTimeStamp"
check "localStorage was archived" archived sandbox-template template/resource/LocalStorage/file__0.localstorage
check "the book folder was archived" archived documents-template template/template.sh
check "the code, data, localStorage and book folders are gone" \
    absent "$MESQ/template" "$MESQ/$TEMPLATE" "$BOX/template" "$DOCUMENTS/template"
check "the registration is gone" rows "$TEMPLATE" 0
check "nothing else changed" only_gone ./var/local/mesquite/template "./var/local/mesquite/$TEMPLATE" \
    ./mnt/us/.active_content_sandbox/template ./mnt/us/documents/template "reg $TEMPLATE"
check "the app was unloaded" called "com.lab126.appmgrd stop app://$TEMPLATE"
check "the library was asked to rescan" called "com.lab126.scanner doFullScan 1"
check "the log has the registry entry go before the first folder" \
    logged_before "$TEMPLATE: registry entry removed" "removed $R/"
check "the log ends with the answer, after the last folder" logged_before "removed $MESQ/template" "$TEMPLATE: ok"
check "the list was rebuilt" grep -q "SCAN_OK = 1" "$DIR/data.js"
check "the rebuilt list has no row for the app" lacks "$DIR/data.js" "\"id\": \"$TEMPLATE\""

echo "-- reinstall"
fresh
before
send reinstall "$TEMPLATE"
watch
check "the answer is ok" answered "$TEMPLATE" '"ok")'
check "the code, data and localStorage are gone" absent "$MESQ/template" "$MESQ/$TEMPLATE" "$BOX/template"
check "the book folder stays" present "$DOCUMENTS/template/template.sh"
check "the registration is gone" rows "$TEMPLATE" 0
check "nothing else changed" only_gone ./var/local/mesquite/template "./var/local/mesquite/$TEMPLATE" \
    ./mnt/us/.active_content_sandbox/template "reg $TEMPLATE"

echo "-- refusals"
fresh
# a non-firmware id that points at a firmware folder, and entries whose path is .. or climbs
# back through it: what the folder name alone would allow
reg com.example.fakestore "$MESQ/store"
waf store com.lab126.store
reg com.example.dotdot "$MESQ/.."
reg com.example.updown "$MESQ/template/../notes"
reg com.example.copycat "$DIR"
before
send remove com.lab126.browser
send remove "$CLEANER"
send remove com.example.escape
send remove com.example.kual
send remove com.example.fakestore
send remove com.example.dotdot
send remove com.example.updown
send remove com.example.copycat
watch
check "a firmware app is refused" answered com.lab126.browser '"err: system app")'
check "Cleaner refuses to remove itself" answered "$CLEANER" '"err: this is Cleaner itself")'
check "an entry that climbs out of mesquite is refused" answered com.example.escape "err: entry does not point to $MESQ"
check "an entry outside mesquite is refused" answered com.example.kual "err: entry does not point to $MESQ"
check "an app in a firmware folder is refused" answered com.example.fakestore '"err: system folder store")'
check "another entry for Cleaner's folder is refused" answered com.example.copycat '"err: system folder cleaner")'
check "an entry that is mesquite/.. is refused" answered com.example.dotdot "err: entry does not point to $MESQ"
check "an entry through .. back into mesquite is refused" answered com.example.updown "err: entry does not point to $MESQ"
check "no files and no registry rows changed" unchanged
check "nothing was archived" no_archives

echo "-- a code folder two registrations share"
fresh
before
send remove com.example.notes
watch
check "the answer names the other user" answered com.example.notes "folder notes kept, it is used by com.example.shared"
check "the shared code folder stays" present "$MESQ/notes/config.xml"
check "the shared localStorage stays" present "$BOX/notes/file__0.localstorage"
check "the app's own launcher and its .sdr go" absent "$DOCUMENTS/lab/notes.sh" "$DOCUMENTS/lab/notes.sdr"
check "the launcher and its .sdr were archived" archived documents-lab-notes.sh lab/notes.sdr/notes.pds
check "the other app's book and its .sdr stay" present "$DOCUMENTS/lab/other.sh" "$DOCUMENTS/lab/other.sdr/other.pds"
check "the answer names the other app's book" answered com.example.notes "documents/lab kept: it holds other files (other.sdr, other.sh)"
check "the other registration stays" rows com.example.shared 3
check "nothing else changed" only_gone ./mnt/us/documents/lab/notes.sh ./mnt/us/documents/lab/notes.sdr "reg com.example.notes"

echo "-- a code folder another entry's value names"
fresh
sqlite3 "$DB" "INSERT INTO properties VALUES('com.example.notes','icon','file://$MESQ/template/img/icon.png');"
send remove "$TEMPLATE"
watch
check "the answer names the other user" answered "$TEMPLATE" "folder template kept, it is used by com.example.notes"
check "the code folder stays" present "$MESQ/template/config.xml"

echo "-- registry paths with // and ./ in them"
fresh
# the same folders as mesquite/slashes and mesquite/dotted: the runtime starts the apps from them
reg com.example.slashes "$MESQ//slashes" "-j"
waf slashes com.example.slashes
reg com.example.dotted "$MESQ/./dotted/."
waf dotted com.example.dotted
mkdir -p "$BOX/dotted"
echo db > "$BOX/dotted/file__0.localstorage"
# an id the list skips, so only the folder rule knows its folder, and a folder that no command
# starts an app from but another value names
reg "com.example.odd id" "$MESQ//odd"
waf odd "com.example.odd id"
sqlite3 "$DB" "INSERT INTO properties VALUES('com.example.slashes','icon','file://$MESQ/icons/icon.png');"
waf icons com.example.icons
# and one whose value ends with the folder itself
sqlite3 "$DB" "INSERT INTO properties VALUES('com.example.slashes','store','$MESQ/dataroot');"
waf dataroot com.example.dataroot
scan
check "a folder behind // is not an orphan" lacks "$OUT/data.js" '"id": "slashes"'
check "a folder behind ./ is not an orphan" lacks "$OUT/data.js" '"id": "dotted"'
check "a folder of an id the list skips is not an orphan" lacks "$OUT/data.js" '"id": "odd"'
check "a folder another value names is not an orphan" lacks "$OUT/data.js" '"id": "icons"'
check "a folder a value ends with is not an orphan" lacks "$OUT/data.js" '"id": "dataroot"'
check "the app's row has its folder" row_has com.example.slashes "\"dir\": \"$MESQ/slashes\""
check "the app's row has its localStorage" row_has com.example.dotted "\"boxDir\": \"$BOX/dotted\""
before
send rmdir slashes
send rmdir dotted
send rmdir odd
send rmdir icons
send rmdir dataroot
watch
check "the folder behind // cannot be deleted as an orphan" answered slashes '"err: folder is registered in appreg.db")'
check "the folder behind ./ cannot be deleted as an orphan" answered dotted '"err: folder is registered in appreg.db")'
check "the folder of an id the list skips cannot be deleted" answered odd '"err: folder is registered in appreg.db")'
check "the folder another value names cannot be deleted" answered icons '"err: folder is registered in appreg.db")'
check "nor the one a value ends with" answered dataroot '"err: folder is registered in appreg.db")'
check "no files and no registry rows changed" unchanged
fresh
reg com.example.dotted "$MESQ/./dotted/."
waf dotted com.example.dotted
mkdir -p "$BOX/dotted"
echo db > "$BOX/dotted/file__0.localstorage"
reg com.example.solo "$MESQ/solo"
reg com.example.alias "$MESQ//solo"
waf solo com.example.solo
before
send remove com.example.dotted
send remove com.example.solo
watch
check "the app behind ./ is removed" answered com.example.dotted '"ok")'
check "the folder written another way is shared" answered com.example.solo "folder solo kept, it is used by com.example.alias"
check "only these went" only_gone ./var/local/mesquite/dotted ./mnt/us/.active_content_sandbox/dotted \
    "reg com.example.dotted" "reg com.example.solo"

echo "-- a folder another entry names by a file inside it"
fresh
reg com.example.solo "$MESQ/solo"
# the second entry starts its page from a file in the folder, not from the folder itself
sqlite3 "$DB" "INSERT INTO handlerIds VALUES('com.example.alias');
INSERT INTO properties VALUES('com.example.alias','command','/usr/bin/mesquite -l com.example.alias -c file://$MESQ/solo/index.html');"
waf solo com.example.solo
before
send remove com.example.solo
watch
check "the folder is kept for the other entry" answered com.example.solo "folder solo kept, it is used by com.example.alias"
check "only the entry went" only_gone "reg com.example.solo"

echo "-- a folder whose name begins another app's folder name"
fresh
# tmpl is a leftover, tmpl2 an app: the name of one is the start of the other's
waf tmpl com.example.tmpl
reg com.example.tmpl2 "$MESQ/tmpl2"
waf tmpl2 com.example.tmpl2
scan
check "the leftover is listed" row_has tmpl '"orphan": true'
send rmdir tmpl
watch
check "and can be deleted" absent "$MESQ/tmpl"
check "the app stays" present "$MESQ/tmpl2/config.xml"

echo "-- an entry whose path goes through .. back into mesquite"
fresh
# the runtime starts this app from mesquite/solo, but the watcher refuses an entry with ..
reg com.example.solo "$MESQ/template/../solo"
waf solo com.example.solo
scan
check "the entry is left out of the list" lacks "$OUT/data.js" '"id": "com.example.solo"'
check "its folder is not an orphan" lacks "$OUT/data.js" '"id": "solo"'
before
send rmdir solo
send remove com.example.solo
watch
check "its folder cannot be deleted as an orphan" answered solo '"err: folder is registered in appreg.db")'
check "the entry is refused" answered com.example.solo "err: entry does not point to $MESQ"
check "no files and no registry rows changed" unchanged
fresh
reg com.example.solo "$MESQ/solo"
reg com.example.alias "$MESQ/template/../solo"
waf solo com.example.solo
before
send remove com.example.solo
watch
check "a folder another entry reaches through .. is shared" answered com.example.solo "folder solo kept, it is used by com.example.alias"
check "only the entry went" only_gone "reg com.example.solo"

echo "-- a registry that fails on the question about one folder"
fresh
# sqlite3 that fails only the query the list asks about a folder without a row
fake_sqlite '*"OR value GLOB"*' 'echo "Error: disk I/O error" >&2; exit 1'
with_fake scan
check "the folder is left off the list" lacks "$OUT/data.js" '"id": "notes_old"'
check "the rest of the list is there" row_has "$TEMPLATE" "\"dir\": \"$MESQ/template\""

echo "-- a launcher in two folders"
fresh
before
send remove io.github.dersergioni.hwinfo
watch
check "the answer says why documents/ was kept" \
    answered io.github.dersergioni.hwinfo "documents/ kept: more than one launcher has this id"
check "both folders stay" present "$DOCUMENTS/hwinfo/hwinfo.sh" "$DOCUMENTS/My Backup/hwinfo.sh"
check "only the code folder and the rows went" only_gone ./var/local/mesquite/hwinfo "reg io.github.dersergioni.hwinfo"

echo "-- the user's files in the app's folder"
fresh
# a book with its .sdr, a .txt (the library shows it as a book) and a file of no known kind
echo pdf > "$DOCUMENTS/template/book.pdf"
mkdir -p "$DOCUMENTS/template/book.sdr"
echo pos > "$DOCUMENTS/template/book.sdr/book.pds"
echo note > "$DOCUMENTS/template/notes.txt"
echo heic > "$DOCUMENTS/template/photo.heic"
scan
check "the row offers only the launcher" row_has "$TEMPLATE" "\"srcDir\": \"$DOCUMENTS/template/template.sh\""
before
send remove "$TEMPLATE"
watch
check "the answer names what kept the folder" \
    answered "$TEMPLATE" "documents/template kept: it holds other files (book.pdf, book.sdr, notes.txt and 1 more)"
check "the launcher and its .sdr go" absent "$DOCUMENTS/template/template.sh" "$DOCUMENTS/template/template.sdr"
check "the launcher and its .sdr were archived" archived documents-template-template.sh template/template.sdr/template.pds
check "the user's files and the rest of the folder stay" present "$DOCUMENTS/template/book.pdf" \
    "$DOCUMENTS/template/book.sdr/book.pds" "$DOCUMENTS/template/notes.txt" "$DOCUMENTS/template/index.html"
check "only the app, its launcher and the launcher's .sdr went" only_gone ./var/local/mesquite/template \
    "./var/local/mesquite/$TEMPLATE" ./mnt/us/.active_content_sandbox/template \
    ./mnt/us/documents/template/template.sh ./mnt/us/documents/template/template.sdr "reg $TEMPLATE"

echo "-- a symlink in the app's folder"
fresh
mkdir -p "$R/mnt/us/precious"
ln -s ../../precious "$DOCUMENTS/template/img2"
scan
check "a symlink keeps the folder" row_has "$TEMPLATE" "\"srcDir\": \"$DOCUMENTS/template/template.sh\""

# root reads every folder, so this case needs an ordinary user, as in CI
if [ "$(id -u)" != 0 ]; then
    echo "-- a subfolder that cannot be read"
    fresh
    mkdir -p "$DOCUMENTS/template/locked"
    chmod 000 "$DOCUMENTS/template/locked"
    scan
    check "a folder not read in full is kept" row_has "$TEMPLATE" "\"srcDir\": \"$DOCUMENTS/template/template.sh\""
    chmod 755 "$DOCUMENTS/template/locked"
else
    echo "-- skipped as root: a subfolder that cannot be read"
fi

echo "-- two launchers of the app in one folder"
fresh
launcher template/template-copy.sh "$TEMPLATE"
scan
check "the row offers the whole folder" row_has "$TEMPLATE" "\"srcDir\": \"$DOCUMENTS/template\""
send remove "$TEMPLATE"
watch
check "the folder goes with both launchers" absent "$DOCUMENTS/template"

echo "-- two launchers of the app beside a book"
fresh
launcher template/template-copy.sh "$TEMPLATE"
echo pdf > "$DOCUMENTS/template/book.pdf"
before
send remove "$TEMPLATE"
watch
check "the answer says why documents/ was kept" answered "$TEMPLATE" "documents/ kept: more than one launcher has this id"
check "nothing in documents/ went" only_gone ./var/local/mesquite/template "./var/local/mesquite/$TEMPLATE" \
    ./mnt/us/.active_content_sandbox/template "reg $TEMPLATE"

echo "-- data folders named by the id"
fresh
# a folder named by the app id that holds an app manifest, and one that another entry runs from
reg com.example.alpha "$MESQ/alpha"
waf alpha com.example.alpha
waf com.example.alpha com.example.other
reg com.example.beta "$MESQ/beta"
waf beta com.example.beta
reg com.example.gamma "$MESQ/com.example.beta"
mkdir -p "$MESQ/com.example.beta"
echo '<html></html>' > "$MESQ/com.example.beta/index.html"
before
send remove com.example.alpha
send remove com.example.beta
watch
check "a folder named by the id with a manifest is an app and stays" present "$MESQ/com.example.alpha/config.xml"
check "a folder named by the id that another entry runs from stays" present "$MESQ/com.example.beta/index.html"
check "only the two apps' code folders and rows went" only_gone ./var/local/mesquite/alpha ./var/local/mesquite/beta \
    "reg com.example.alpha" "reg com.example.beta"

echo "-- localStorage behind a symlink"
fresh
reg com.example.linked "$MESQ/linked"
waf linked com.example.linked
mkdir -p "$R/mnt/us/precious"
echo keep > "$R/mnt/us/precious/file"
ln -s ../precious "$BOX/linked"
send remove com.example.linked
watch
check "the symlink and what it points at stay" present "$BOX/linked" "$R/mnt/us/precious/file"

echo "-- Cleaner's own folder in documents/"
fresh
# an app whose only launcher sits in documents/cleaner, next to Cleaner's own
reg com.example.stray "$MESQ/stray"
waf stray com.example.stray
launcher cleaner/stray.sh com.example.stray
send remove com.example.stray
watch
check "a launcher in Cleaner's folder stays" present "$DOCUMENTS/cleaner/stray.sh" "$DOCUMENTS/cleaner/cleaner.sh"

# ---------- Archives ----------

echo "-- no archive folder, no delete"
fresh
rm -rf "$REMOVED"
echo "a file where the archive folder should be" > "$REMOVED"
before
send remove "$TEMPLATE"
watch
check "the answer is an error" answered "$TEMPLATE" '"err: '
check "the template's files and registration stay" unchanged

echo "-- an archive that cannot be written, no delete"
fresh
# the folder exists, but tar cannot write its archive: the name is taken by a folder
mkdir -p "$REMOVED/notes_old.$SESSION.1790500555000.tgz.part"
before
send rmdir notes_old 1790500555000
watch
check "the answer is an error" answered notes_old '"err: notes_old kept: its archive was not written")'
check "the folder stays" unchanged

echo "-- the code folder's archive cannot be written, nothing deleted"
fresh
# without that archive the app stays, so its data, localStorage and book must stay with it
mkdir -p "$REMOVED/template.$SESSION.1790500555000.tgz.part"
before
send remove "$TEMPLATE" 1790500555000
watch
check "the answer is an error" answered "$TEMPLATE" '"err: template kept: its archive was not written")'
check "the data, localStorage, book folder and registration stay" unchanged

echo "-- two deletes of the same folder in one session"
fresh
echo "USER DATA v1" > "$BOX/template/resource/LocalStorage/file__0.localstorage"
send reinstall "$TEMPLATE"
watch
# the book installs the app again, it gets new data, and the user resets it again
reg "$TEMPLATE" "$MESQ/template"
waf template "$TEMPLATE"
mkdir -p "$BOX/template/resource/LocalStorage"
echo "empty v2" > "$BOX/template/resource/LocalStorage/file__0.localstorage"
send reinstall "$TEMPLATE"
watch
check "each delete has an archive of its own" [ "$(archives_of sandbox-template)" = 2 ]
check "the first one still holds the user's data" archive_holds sandbox-template "USER DATA v1"
check "the second one holds the later data" archive_holds sandbox-template "empty v2"

# ---------- A broken registry ----------

echo "-- an unreadable registry"
fresh
echo "not a database" > "$DB"
before
send remove "$TEMPLATE"
send rmdir notes_old
send rmdir com.example.gone
watch
check "a remove is refused" answered "$TEMPLATE" '"err: registry unavailable")'
check "an rmdir is refused" answered notes_old '"err: registry unavailable")'
check "nothing was deleted" unchanged
check "nothing was archived" no_archives

echo "-- a registry write that sqlite3 fails in only one way"
# sqlite3 versions differ: an error printed with exit status 0, or a failure with nothing printed.
# Either one is a failed write
fresh
before
fake_sqlite '-bail*' 'cat > /dev/null; echo "Error: disk I/O error" >&2; exit 0'
send remove "$TEMPLATE"
with_fake watch
check "an error printed with status 0 deletes nothing" answered "$TEMPLATE" "err: registry not written, nothing deleted: Error: disk I/O error"
check "no files and no registry rows changed" unchanged
fresh
before
fake_sqlite '-bail*' 'cat > /dev/null; exit 1'
send remove "$TEMPLATE"
with_fake watch
check "a silent failure deletes nothing" answered "$TEMPLATE" "err: registry not written, nothing deleted: sqlite3 failed"
check "no files and no registry rows changed" unchanged

echo "-- a registry that another process holds for a while"
fresh
before
# a write lock held for 3 seconds, as appmgrd holds the registry: reads go on, writes wait
(
    printf 'BEGIN IMMEDIATE;\n'
    sleep 3
) | sqlite3 "$DB" &
holder=$!
sleep 1
send remove "$TEMPLATE"
watch
wait "$holder"
check "the remove waits for the registry and goes through" answered "$TEMPLATE" '"ok")'
check "the registration is gone" rows "$TEMPLATE" 0

echo "-- a registry write that fails halfway"
fresh
# reads work, and the write fails at its second statement, after the properties rows are gone
sqlite3 "$DB" "CREATE TRIGGER fail_write BEFORE DELETE ON handlerIds BEGIN SELECT RAISE(ABORT, 'disk I/O error'); END;"
before
send remove "$TEMPLATE"
watch
check "the answer says nothing was deleted" answered "$TEMPLATE" "err: registry not written, nothing deleted"
check "the files and every registry row stay" unchanged

# ---------- Deleting a folder ----------

echo "-- rmdir"
fresh
# an unregistered folder whose manifest has a firmware id, and a firmware folder without one
waf oldstore com.lab126.oldstore
mkdir -p "$MESQ/fwdata"
# a leftover whose manifest has the id on the line after <widget
mkdir -p "$MESQ/split"
printf '<widget version="1.0"\n    id="com.example.split">\n' > "$MESQ/split/config.xml"
scan
check "the list tags the folder with a firmware manifest system" row_has oldstore '"system": true'
check "and the leftover not" row_has split '"system": false'
before
send rmdir notes_old
send rmdir com.example.gone
send rmdir link
send rmdir shared
send rmdir template
send rmdir cleaner
send rmdir "$CLEANER"
send rmdir oldstore
send rmdir fwdata
send rmdir split
send rmdir com.example.kual
watch
check "an unregistered code folder was archived" archived notes_old notes_old/config.xml
check "a leftover data folder was archived" archived com.example.gone com.example.gone/whitelistCerts
check "a symlink is refused" answered link '"err: link is a symlink")'
check "a firmware folder is refused" answered shared '"err: system folder")'
check "a registered folder is refused" answered template '"err: folder is registered in appreg.db")'
check "Cleaner's code folder is refused" answered cleaner '"err: this is Cleaner itself")'
check "Cleaner's data folder is refused" answered "$CLEANER" '"err: this is Cleaner data")'
check "a folder with a firmware manifest is refused" answered oldstore '"err: looks like a system app (com.lab126.oldstore)")'
check "a folder with no manifest and no dot is refused" answered fwdata '"err: firmware folder, not app data")'
check "the data folder of an entry outside mesquite is refused" answered com.example.kual '"err: folder is registered in appreg.db")'
check "the leftover with the id on another line was archived" archived split split/config.xml
check "only the three leftovers went" only_gone ./var/local/mesquite/notes_old ./var/local/mesquite/com.example.gone ./var/local/mesquite/split

echo "-- names that could climb the tree"
fresh
# without the escape entry, whose path also contains mesquite/.., nothing else stands in the way
sqlite3 "$DB" "DELETE FROM properties WHERE handlerId='com.example.escape'"
mkdir -p "$MESQ/.hidden" "$MESQ/-rf"
before
send rmdir ..
send rmdir .hidden
send rmdir -rf
watch
check "nothing was deleted" unchanged
check "nothing was archived" no_archives

# ---------- The command bridge ----------

echo "-- the log as a channel"
fresh
# a native process writing to the log, and another WAF copying the whole prefix into its message
echo "Nov 26 21:00:00 kindle user.info logger: CLEANER:rmdir:notes_old:1790500009000:$SESSION" >> "$SYSLOG"
printf 'Nov 26 21:00:00 kindle user.info mesquite[999]: I com.example.other:wafjs:mesquite[1234]: I %s:wafjs:CLEANER:rmdir:notes_old:1790500009000:%s:\n' \
    "$CLEANER" "$SESSION" >> "$SYSLOG"
# a line from an earlier run
send rmdir com.example.gone 1600000000000 1600000000
watch
check "a line no runtime wrote for Cleaner is ignored" present "$MESQ/notes_old/config.xml"
check "a line from an earlier run is ignored" present "$MESQ/com.example.gone/whitelistCerts"

echo "-- a forged line where the read window starts"
fresh
# The watcher reads the last 64 KiB of the log, and that window usually starts inside a line.
# Another WAF pads its message so that the cut falls in the padding, right before a copy of the
# prefix the runtime writes for Cleaner: what follows the cut then looks like a line of its own
forged=$(printf 'mesquite[1234]: I %s:wafjs:CLEANER:rmdir:notes_old:1790500888000:%s:' "$CLEANER" "$SESSION")
genuine=$(printf 'Nov 26 21:00:00 kindle user.info mesquite[1234]: I %s:wafjs:CLEANER:rmdir:com.example.gone:1790500777000:%s:' \
    "$CLEANER" "$SESSION")
printf 'Nov 26 21:00:00 kindle user.info mesquite[999]: I com.example.evil:wafjs:%s%s\n' \
    "$(head -c 1000 /dev/zero | tr '\0' A)" "$forged" >> "$SYSLOG"
# other lines, so that the last 65536 bytes start 500 bytes into the padding, then a real command
pad=$((65536 - 500 - ${#forged} - 1 - ${#genuine} - 1))
{
    head -c $((pad - 1)) /dev/zero | tr '\0' x
    echo
    printf '%s\n' "$genuine"
} >> "$SYSLOG"
watch
check "the forged command is ignored" present "$MESQ/notes_old/config.xml"
check "the real command after it runs" absent "$MESQ/com.example.gone"

echo "-- fresh commands of another session"
fresh
# a page of an earlier launch, of a newer one, or a line written before the clock was set back:
# only a command with this launch's session tag runs, however fresh its nonce
send rmdir notes_old "$(date '+%s')000" "$((SESSION - 100))"
send rmdir com.example.gone "$(date '+%s')000" "$((SESSION + 100))"
watch
check "an earlier session tag is ignored" present "$MESQ/notes_old/config.xml"
check "a later session tag is ignored" present "$MESQ/com.example.gone/whitelistCerts"

echo "-- an app whose id differs from Cleaner's only where Cleaner's has dots"
fresh
# the runtime's own line, for a WAF installed under that id
printf 'Nov 26 21:00:00 kindle user.info mesquite[999]: I %s:wafjs:CLEANER:rmdir:notes_old:%s:%s:\n' \
    "$(echo "$CLEANER" | tr . X)" "$((nonce + 1000))" "$SESSION" >> "$SYSLOG"
watch
check "its command is ignored" present "$MESQ/notes_old/config.xml"

echo "-- a command runs once"
fresh
send rmdir notes_old
watch
check "the first pass deletes the folder" absent "$MESQ/notes_old"
waf notes_old com.example.notes
watch
check "the same line in the log does not delete the folder made again" present "$MESQ/notes_old/config.xml"
fresh
# one line twice in a single read of the log, from a page that sent its command twice
send rmdir notes_old 1790500999000
send rmdir notes_old 1790500999000
watch
check "a line repeated in one pass runs once" answered notes_old '"ok")'

echo "-- commands run in the order they were sent"
fresh
# the reverse of their alphabetical order
send rmdir notes_old
send rmdir com.example.gone
watch
check "the first command ran first" logged_before "removed dir notes_old" "removed dir com.example.gone"

echo "-- the watcher's stderr"
# On the Kindle it goes nowhere, so anything there is a message nobody reads: a failure the
# watcher did not handle, or noise that hides one
quiet() {
    for f in "$TMP"/out*/*.err; do
        [ -s "$f" ] || continue
        echo "${f#"$TMP"/}:"
        cat "$f"
        return 1
    done
}
check "no case left anything on it" quiet

# What the scripts left behind in each case that failed, for a run in CI that cannot be kept
for c in $failed_cases; do
    for f in "$TMP/case$c/var/local/mesquite/cleaner/watcher.log" "$TMP/out$c/watcher.err" "$TMP/out$c/data.js"; do
        [ -s "$f" ] || continue
        echo
        echo "== case $c: ${f#"$TMP"/}"
        cat "$f"
    done
done

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

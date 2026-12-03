#!/bin/sh
# Deploys the Cleaner app to a Kindle connected over USB.
set -e
cd "$(dirname "$0")"

KINDLE="${KINDLE:-/Volumes/Kindle}"
DOCS="$KINDLE/documents"
APP="$DOCS/cleaner"

# 1. the Kindle is mounted as a disk
if [ ! -d "$DOCS" ]; then
    echo "No $DOCS: connect the Kindle over USB, or set KINDLE to where it is mounted"
    exit 1
fi

# 2. a scriptlet with CRLF line endings stops with a syntax error
for f in app/*.sh app/*.ash; do
    [ -f "$f" ] || continue
    if grep -q "$(printf '\r')" "$f"; then
        echo "CRLF line endings in the file, not copying: $f"
        exit 1
    fi
done

# 3. copy next to it first, then swap: unplugging the cable halfway will not leave the app
#    without index.html
rm -rf "$APP.new"
cp -R app "$APP.new"

# 4. carry over the logs, the registry backups and the archives of deleted apps, the only way back
#    after a delete. The next step deletes the old folder, so a copy that fails stops the deploy
#    while the originals are still there
if [ -d "$APP" ]; then
    for keep in "$APP"/*.log "$APP"/*.bak "$APP"/removed; do
        [ -e "$keep" ] || continue
        cp -R "$keep" "$APP.new/" || {
            echo "Could not carry over $keep. The app on the Kindle is untouched."
            rm -rf "$APP.new"
            exit 1
        }
    done
fi

rm -rf "$APP"
mv "$APP.new" "$APP"
# the ._* files macOS writes beside each copy on FAT would show up as broken books
find "$APP" -name '._*' -exec rm -f {} +
rm -f "$DOCS/._cleaner"
sync

echo "Done. Eject the Kindle before unplugging it"

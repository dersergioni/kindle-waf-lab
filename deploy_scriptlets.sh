#!/bin/sh
# Copies scriptlets to documents/ on a Kindle connected over USB: hello_test.sh and the uninstall
# books, which the app deploy scripts leave out so that they appear only when wanted.
# Usage: ./deploy_scriptlets.sh file.sh [file.sh ...]
set -e

KINDLE="${KINDLE:-/Volumes/Kindle}"
DOCS="$KINDLE/documents"

if [ "$#" -eq 0 ]; then
    echo "Usage: $0 file.sh [file.sh ...]"
    exit 1
fi

if [ ! -d "$DOCS" ]; then
    echo "No $DOCS: connect the Kindle over USB, or set KINDLE to where it is mounted"
    exit 1
fi

# check every file before copying any
for f in "$@"; do
    [ -f "$f" ] || { echo "no such file: $f"; exit 1; }
    # a scriptlet with CRLF line endings stops with a syntax error
    if grep -q "$(printf '\r')" "$f"; then
        echo "CRLF line endings in the file, not copying: $f"
        exit 1
    fi
done

for f in "$@"; do
    name=$(basename "$f")
    # the ._* file macOS writes beside the copy on FAT would show up as a broken book
    cp "$f" "$DOCS/$name"
    rm -f "$DOCS/._$name"
    echo "$name"
done
sync

echo "Done. Eject the Kindle before unplugging it"

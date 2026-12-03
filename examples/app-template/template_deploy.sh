#!/bin/sh
# Copies the app template to a Kindle connected over USB.
set -e
cd "$(dirname "$0")"

KINDLE="${KINDLE:-/Volumes/Kindle}"
DOCS="$KINDLE/documents"
PORT=8000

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

# 3. this computer's IP on the Wi-Fi network. On a Mac en0, the Wi-Fi of a MacBook, then en1, usually
#    the Wi-Fi of a Mac with an Ethernet port. On Linux the address of the default route
IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null ||
    ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
if [ -z "$IP" ]; then
    echo "Could not get this computer's IP: is it online?"
    exit 1
fi

# 4. copy next to the old folder first, then swap: unplugging the cable halfway will not leave
#    the app without index.html
rm -rf "$DOCS/template.new"
cp -R app "$DOCS/template.new"

# 5. the server address goes only into the copy on the Kindle. config.js in the project keeps localhost
printf '// Address of the test server. Written by template_deploy.sh\nvar API = "http://%s:%s";\n' "$IP" "$PORT" > "$DOCS/template.new/config.js"
echo "API: http://$IP:$PORT"

# 6. carry over the launcher log of the previous run
if [ -f "$DOCS/template/launcher.log" ]; then
    cp "$DOCS/template/launcher.log" "$DOCS/template.new/" || echo "Could not carry over launcher.log, it will be lost"
fi
rm -rf "$DOCS/template"
mv "$DOCS/template.new" "$DOCS/template"

# the ._* files macOS writes beside each copy on FAT would show up as broken books
find "$DOCS/template" -name '._*' -exec rm -f {} +
rm -f "$DOCS/._template"
sync

echo "Done. Eject the Kindle before unplugging it"

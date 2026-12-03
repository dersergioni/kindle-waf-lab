# App Template

The starting point for a new app. The page runs on the Kindle and tries out, once each, the mechanisms an app needs: requests to a server on your computer, text typed on the device, `localStorage`, error reporting and the way out. Its content is test data. Copy this folder to start a new app. Every file is commented.

Part of [the documentation](../../README.md#documentation).

## Files

- `app/` - copied to `documents/template/` on the Kindle:
  - `template.sh` - the launcher and the **App Template** book.
  - `config.xml` - the manifest, every setting commented.
  - `index.html` - the page: a status line instead of a console, `window.onerror`, one block per mechanism.
  - `app.js` - the page logic in ES5: `onTap`, a wrapper around `XMLHttpRequest`, `localStorage`, the **Home** button and the swipe handler.
  - `config.js` - the API address: `localhost` in the repository, the computer's IP on the Kindle.
- `server/template_server.py` - the test server in Python 3 without dependencies: CORS headers and the `OPTIONS` preflight for a desktop browser, status 400 for bad requests. It listens on all interfaces without a password, so run it only on a network you trust. Ctrl+C stops it.
- `server/test_template_server.py` - the server's tests, standard library only: `python3 -m unittest discover -s server` from this folder.
- `template_deploy.sh` - copies `app/` to the Kindle over USB and writes the computer's IP into `config.js`.
- `template_uninstall.sh` - the **App Template Uninstall** book: removes the app from the device.

To run shell commands from a page, see [The Kindle bridge](../../docs/kindle-bridge.md#from-javascript-to-the-shell).

## Using it

Run the commands from `examples/app-template/`, with the Kindle connected over USB and on the same Wi-Fi network as the computer:

```sh
# the test server, in a terminal of its own
python3 server/template_server.py

# the app, into documents/template/ on the Kindle
./template_deploy.sh
```

Then eject the Kindle and tap the **App Template** book. [Your first app](../../docs/first-app.md) walks through these steps with what to expect at each one.

The page has four blocks:

- **Server: GET and POST.** The counter is read from the server when the page opens, and **+1** sends a POST with a JSON body.
- **Server: sending text.** **Send** posts the field's text, and the server answers with the text and its length.
- **localStorage.** The number of times the app was opened on this device. It survives closing the app and a new deploy, and **Reset** sets it to 0. Cleaner's **reinstall** deletes it as well.
- **Error handling.** **Throw a JS error** calls a function that does not exist, and the status line shows `JS: …`.

A swipe anywhere on the page shows its direction in the status line.

To leave, use Home on the chrome bar or the app's own **Home** button.

After the computer's IP changes, run `./template_deploy.sh` again.

## Server API

```text
GET   /counter   → { "value": 0 }
POST  /counter   { "step": 1 }      → { "value": 1 }
POST  /echo      { "text": "abc" }  → { "text": "abc", "length": 3 }
```

The server keeps the counter in memory, so a restart sets it back to 0.

## How it works

A tap on the App Template book runs `template.sh` as root. The launcher unloads the previous instance, copies `documents/template/` to `/var/local/mesquite/template/`, registers `io.github.dersergioni.template` in `/var/local/appreg.db` and asks `appmgrd` to open the app. The page talks to the server with `XMLHttpRequest`, and Mesquite keeps its `localStorage` on the user disk in `/mnt/us/.active_content_sandbox/template/`, which the launcher leaves alone. The runtime also creates the data folder `/var/local/mesquite/io.github.dersergioni.template`.

Tested on the Paperwhite 2: the launcher, the registration, requests with a JSON body to the server on the computer, text typed on the on-screen keyboard, `localStorage` across a new deploy, `window.onerror`, `kindle.net.getWirelessState`, the dialog `internetRequired=yes` brings up in airplane mode, and the **Home** button.

## Removing the template

Removing the template takes a scriptlet on the Kindle, because USB does not reach the working copy and the registration. Deploy it from this folder, eject the Kindle, and tap the **App Template Uninstall** book:

```sh
../../deploy_scriptlets.sh template_uninstall.sh
```

It unloads the app, removes the `io.github.dersergioni.template` registration from `appreg.db` and deletes the working copy `/var/local/mesquite/template`, the data folder `/var/local/mesquite/io.github.dersergioni.template`, the `localStorage` folder `/mnt/us/.active_content_sandbox/template` and `documents/template/`. Then it deletes itself and has the library rescanned, so both books disappear.

[Cleaner](../../apps/cleaner/README.md) removes the template completely with its **remove** button, `documents/template/` included.

## Troubleshooting

- **Nothing opens after the tap.** Open `documents/template/launcher.log` over USB:
  - `FAIL: no documents/template/index.html` - the app folder is missing.
  - `FAIL: cp to …` - copying to `/var/local` failed.
  - `FAIL: sqlite: …` - the registry was busy or unreadable, so open the book again.
  - no log, or a `start` line older than the tap - the launcher did not run.
  - `launch rc=0`, but no app appears - check that the id in `config.xml` matches `APP_ID`.

  `template_deploy.sh` keeps the previous log, so the time in its first line tells a fresh log from an old one. A launcher that did not run at all is usually a copy made by hand with CRLF line endings, and `# DontUseFBInk` hides its errors from the screen.

- **The app closes on a tap.** A `mesquite_…_crash_….txt` file appears in `documents/`, which means Mesquite crashed. On the Paperwhite 2 the `kindle:gestures` block crashes Mesquite on the first tap when `<param name="gestures">` is missing from the manifest. See the comment at `kindle:gestures` in `app/config.xml`.
- **`HTTP 0` in the status line.** No response at all. `Wi-Fi is off` means the Kindle is offline. `Wi-Fi is on, server … is not responding` points to the computer: the IP in `config.js`, the server process, the firewall, or a different network.
- **`JS: …` in the status line.** A JavaScript error, with the line number in parentheses.
- **`no localStorage: …` in the localStorage block.** The engine refused the storage, and the text after the colon is its error message.

See also [Debugging](../../docs/writing-apps.md#debugging).

## Development on the computer

With the server running, open `app/index.html` in Chrome. `config.js` in the repository points to `localhost:8000`. Safari refuses requests from a `file://` page unless local file restrictions are disabled in its Develop menu, and the page then shows `HTTP 0` as if the server were down. A desktop browser has no `window.kindle`, so there the **Home** button reports that the exit failed.

# Your first app

Part of the [kindle-waf-lab documentation](../README.md#documentation).

The first app is the app template from this repository, a page that runs on the device and talks to a small test server on your computer. You open it from a book in the library, change it, deploy it again, and in the end remove it.

## What you need

- A jailbroken Kindle with two components the jailbreak installs: [sh_integration](https://github.com/KindleModding/sh_integration), which turns an `.sh` file in `documents/` into a book and runs it as root, and FBInk, which prints on the screen. The [Hello scriptlet](../examples/hello/README.md) checks that both work. If the device is not jailbroken yet, [KindleModding's guide](https://kindlemodding.org/jailbreaking/) picks the jailbreak for your model.
- A Mac or a Linux computer with Python 3. On a Mac it comes with the Command Line Tools (`xcode-select --install`).
- The Kindle and the computer on the same ordinary Wi-Fi network, with no guest network and no VPN in between. The Paperwhite 2 supports 2.4 GHz networks only.
- A USB cable, and a Kindle that mounts as a USB disk. The 2024 models and the Scribe connect over MTP instead ([the-ebook-reader](https://blog.the-ebook-reader.com/2024/11/01/how-to-connect-kindles-to-macs-to-transfer-connect-via-usb/)), and there the files have to be copied with an MTP tool.

## Step 1: get the code and start the server

Clone the repository and start the test server. Leave it running in its own terminal window.

```sh
git clone https://github.com/dersergioni/kindle-waf-lab.git
cd kindle-waf-lab/examples/app-template
python3 server/template_server.py
```

The server prints a line for every request, with the address it came from. It has no password and listens on all interfaces, so run it only on a network you trust.

## Step 2: deploy the app to the Kindle

Connect the Kindle over USB and wait for the disk to mount, then run the deploy script in a second terminal:

```sh
cd kindle-waf-lab/examples/app-template
./template_deploy.sh
```

It copies the app into `documents/template/` on the device, writes your computer's address into the copy on the Kindle, and prints two lines: the address it wrote, `API: http://192.168.x.x:8000`, and a reminder to eject the disk. It expects the Kindle at `/Volumes/Kindle`, where a Mac mounts it, and another path goes in the `KINDLE` variable, as in `KINDLE=/media/$USER/Kindle ./template_deploy.sh` on Linux.

Check the printed address. On a Mac the script uses `en0` and falls back to `en1`, but on a Mac with an Ethernet port `en0` is usually the cable. On Linux it takes the address of the default route. If the address is not your Wi-Fi one, the app shows `HTTP 0`. Fix it in `documents/template/config.js` on the device.

Eject the Kindle, and make sure it is on the same Wi-Fi network as your computer.

## Step 3: open the app

On the Kindle, the library now shows a book called **App Template**. Tap it.

The tap runs the launcher `template.sh` as root. It copies the app to a working copy on the system partition, registers it and starts it. After a few seconds the page appears, full screen, with a status line under the title.

The status line shows the server address for a moment, and then `ok`, which means the page reached the server. The counter shows `0`. On firmware 5.12 an "Application Error" dialog sometimes appears first. Dismiss it and wait 5 to 10 seconds.

If nothing opens, go to [If something goes wrong](#if-something-goes-wrong).

## Step 4: try the page

The page is a test bench for the mechanisms an app needs, one block each: a counter kept on the server, which **+1** changes there; text typed on the on-screen keyboard and sent to the server; a `localStorage` count of how many times the app was opened; and a button that throws a JavaScript error into the status line. A swipe shows its direction in the status line. [examples/app-template](../examples/app-template/README.md#using-it) describes each block.

## Step 5: change the app and deploy again

The template is the starting point for your own app, and this is the loop you will work in: edit the files in `app/`, run `./template_deploy.sh`, eject, and tap the book. Every tap reinstalls the app and restarts it, so a change to the page, the script or the manifest shows up without a reboot.

Two things survive a redeploy: the counter, because it lives on the server, and the `localStorage` count, because it lives on the user disk in `.active_content_sandbox/template/`, which the launcher does not touch.

## Step 6: read what the launcher did

Connect the Kindle again and open `documents/template/launcher.log` on the disk. It holds one run:

```text
start 2026-09-20 21:15:03
stop rc=0
launch rc=0
```

`launch rc=0` means the app manager accepted the start command. This file is the first place to look whenever a tap does nothing.

## Step 7: remove everything

Part of the app lives where USB does not reach, so removing it takes a scriptlet of its own. Connect the Kindle over USB and copy the uninstall scriptlet to it:

```sh
../../deploy_scriptlets.sh template_uninstall.sh
```

`deploy_scriptlets.sh` copies single scriptlets that belong to no app folder: the Hello test and the uninstall scripts. An app's deploy script leaves the uninstall script out, so its book appears only when you want to remove the app.

Eject the Kindle and tap the **App Template Uninstall** book.

It removes the app's registration, its working copy, its stored data and `documents/template/`, then deletes itself. The screen says `App Template removed` at the bottom for a few seconds, and after a rescan both books are gone from the library. A failure says `App Template Uninstall FAIL: …` in the same place. Stop the server with Ctrl+C in the first terminal as well.

## If something goes wrong

- **No book in the library.** The deploy script writes into `documents/`, so make sure you ejected the disk and give the library a few seconds to index it.
- **Two books with the same name.** A deploy copies the app to `documents/<app>.new` first and then swaps it in, so an interrupted deploy usually leaves the old app untouched. The leftover `.new` folder carries a launcher of its own and shows up as a second book until the next deploy clears it. If only `<app>.new` is left, renaming it back over USB restores the app.
- **Nothing opens after the tap.** Read `documents/template/launcher.log`. A `FAIL:` line names the step. If the log says `launch rc=0` and still nothing opens, check that the id in `config.xml` matches `APP_ID` in the launcher.
- **`HTTP 0` in the status line.** The page could not reach the server. Look at the server's terminal. If the server is running and opening the page added no line from the Kindle's address, the request never reached the computer. Then check that the Kindle is on the same network, that `documents/template/config.js` holds the computer's Wi-Fi address, and that the firewall lets Python accept incoming connections. The page asks the firmware whether Wi-Fi is on and says so when it is off.
- **`JS: …` in the status line.** A JavaScript error, with the line number, caught by `window.onerror`. The **Throw a JS error** button shows what such a line looks like.
- **The deploy script stops.** `No /Volumes/Kindle/documents: connect the Kindle over USB, or set KINDLE to where it is mounted` means the disk is not mounted there. `Could not get this computer's IP: is it online?` means the computer is offline or, on a Mac, uses an interface other than `en0` and `en1`.
- **The server does not start.** `Address already in use` means an older copy of it is still running.
- **The server prints a `BrokenPipeError` traceback.** The Kindle closed the connection before the answer was finished, which is what happens when you leave the app mid-request. The server keeps serving and the next request is answered normally.

See also [Debugging](writing-apps.md#debugging).

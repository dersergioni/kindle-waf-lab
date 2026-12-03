# Writing your own app

Part of the [kindle-waf-lab documentation](../README.md#documentation).

A new app starts as a copy of [examples/app-template](../examples/app-template/README.md), which is commented as a reference, and follows the same rules as Cleaner and HW Info: POSIX `sh` with LF endings, ES5 on the page, `.ash` for helper scripts and an uninstall scriptlet. It needs an app id in Java-package style, for example `io.github.<user>.notes`.

## From the template to your app

1. Copy `examples/app-template/` under the new name, for example `apps/notes/`.
2. Rename the three scripts after the app: `notes.sh` (the launcher, named after the app folder), `notes_deploy.sh`, `notes_uninstall.sh`. The deploy script copies only `app/`. The uninstall script lies next to it and reaches the Kindle separately, through `deploy_scriptlets.sh`, which puts it into the root of `documents/`. The uninstall scripts of all apps end up side by side there, and the prefix keeps them apart.
3. Set the id and the paths:
   - in the launcher: `# Name:`, `SOURCE_DIR`, `TARGET_DIR`, `LOG`, `APP_ID`.
   - in the deploy script: the app folder name, which must match `SOURCE_DIR` in the launcher.
   - in the uninstall script: `# Name:`, `APP_ID`, `DOCS`, `SELF`, the working copy path and the `localStorage` path under `/mnt/us/.active_content_sandbox/`.
   - in `config.xml`: `widget id` and `<name>`, plus `<description>` if the app has one. Keep the `kindle:gestures` block and `<param name="gestures">` together, because the block without the param crashes Mesquite on the first tap.
   - in `index.html`: the `<title>` and the heading.
   - the on-screen messages in the launcher and the uninstall script that name the template.
4. Replace the test blocks of `index.html` and `app.js` with your own page. Keep the status line, `window.onerror`, the `onTap` helper, the `xhr` wrapper and the **Home** button. Attach button handlers with `onTap` rather than `onclick`, so that buttons keep working without the gestures block too, where the engine drops some clicks.
5. Decide about the server. An app that needs none drops `server/`, `config.js` with its `<script>` tag in `index.html`, the `xhr` wrapper and the `API` code in `app.js`, the IP lines of the deploy script, and sets `internetRequired` to `no` in the manifest. [apps/hwinfo](../apps/hwinfo/README.md) is an app of that shape.
6. Deploy the app with its own deploy script. The uninstall scriptlet goes to the Kindle with `deploy_scriptlets.sh` only when you want to remove the app.

Eject the Kindle and tap the new book. The page opens, and `documents/<app>/launcher.log` ends with `launch rc=0`. If the book opens nothing, check first that the id is the same in all the files above.

## Designing for the device

A Kindle that runs WAFs is a small ARM computer with an e-ink screen, and memory, screen and chip differ from model to model. [KindleModding's models table](https://kindlemodding.org/kindle-hacking/models-table.html) tells which model you have. The Paperwhite 2, with the sources in [Inside the Paperwhite 2](paperwhite-2.md), has:

- **One core at 996 MHz.** JavaScript and the screen redraw share that core, so work on the page delays the redraw.
- **256 MiB of RAM and no swap.** Every loaded app is a runtime process of about 12 MiB of resident memory, and `appmgrd` keeps it after you leave. With four apps loaded, 7 MiB stayed free, the firmware sent a `systemMemoryLow` event, and the runtime of an open app logged `onSystemMemoryLow` every 25 seconds. Keep the DOM small, and unload an app you no longer need with `lipc-set-prop com.lab126.appmgrd stop app://<id>` from a scriptlet, delete it with Cleaner, or reboot.
- **An e-ink screen of 758×1024 with 16 shades of grey.** A full redraw is visible and takes a moment, so interfaces are built from large, high-contrast blocks that change rarely, without animation. A background process can redraw the whole screen with a black flash that clears ghosting, `fbink -q -f -s`, and a page can ask for it through [the bridge](kindle-bridge.md#from-javascript-to-the-shell).

Screen sizes differ between models, so a page should not assume 758×1024. The window size, the on-screen keyboard, the status bar and the chrome bar are commented where they matter, in the template's `index.html` and `config.xml`.

## What the web engine supports

WAFs run on WebKitGTK, the same engine as the system dialogs and the Experimental Browser. Write ES5. [Measurements on a Paperwhite 3](https://thorgalle.me/notes/documentation-for-the-kindle-browser), a model of the same platform on newer firmware, put the engine at WebKit 531-534, the level of Safari 4 and 5. `navigator.userAgent` does not help, because in a WAF it reports `AppleWebKit/999+`.

**Available**

- `var` and `function`
- `XMLHttpRequest`
- `JSON`
- `localStorage`
- the DOM
- simple CSS
- the `click` event
- `position: fixed`

**Missing**

- `fetch`
- `let` and `const`
- arrow functions
- classes
- template strings
- promises
- flex and grid
- touch events

Everything in the first list is used by the apps in this repository and works on the Paperwhite 2. The second list comes from the Paperwhite 3 measurements, except the touch events, whose absence was measured on the Paperwhite 2. `localStorage` lives on the user disk, as [Mesquite opens the page](how-an-app-starts.md#mesquite-opens-the-page) describes.

The same source reports that in the Experimental Browser `position: fixed` behaves as `static` and mouse events arrive only after a tap. In a WAF on the Paperwhite 2 `position: fixed` works, and Cleaner and HW Info keep their button bar with it.

`XMLHttpRequest` also reads local files over `file://`, from the app's own folder and from `/mnt/us`. The answer comes with status 0, which is normal for `file://`, and with the file's text in `responseText`. Requests to a server are shown in the template, whose `app.js` and `server/template_server.py` comment CORS and HTTPS.

The source reports only part of ES5, so the pages here also avoid `forEach`, `map`, `Object.keys` and `bind`. None of these were tried on the device.

## Touch

A touch reaches the page as mouse events. Without the `kindle:gestures` block [below](#gestures):

- a tap arrives as `mousedown` and `mouseup`, usually followed by `click`.
- a swipe arrives as `mousedown` and `mouseup` with different coordinates.
- in both cases `mousemove` events come along with them.
- during a swipe the runtime scrolls the page by a line or two on its own.
- there are no `touch*` events.

`click` is unreliable there. In a test of 100 taps on buttons, 13 got `mousedown` and `mouseup` but no `click`, on small and large buttons alike, with no pattern in distance or duration.

The template therefore recognises a tap itself, with the helper `onTap` in [examples/app-template/app/app.js](../examples/app-template/app/app.js).

## Gestures

The `kindle:gestures` block of the manifest asks the runtime to recognise gestures itself and to call the handlers of the [`kindle.gestures`](https://kindlemodding.org/wafs-and-mesquite/the-kindle-object/kindle-gestures.html) object. The template copies the Store's entries, together with `<param name="gestures" value="yes" />` in the `feature` block:

```xml
<kindle:gestures>
  <kindle:param name="tap" value="yes" properties="fire_on_tap:1 max_updown_delta:0" />
  <kindle:param name="swipe" value="yes" />
</kindle:gestures>
```

With the block:

- every tap calls `kindle.gestures.ontap` and then reaches the page as a `mousedown` and a `mouseup` at the same point and a `click`, 121 of 121 taps in a test.
- a swipe calls `kindle.gestures.onswipe(direction, x, y)`, where the direction is `up`, `down`, `left` or `right`, and sends no mouse events.
- a hold of two seconds arrives as a tap, and `onhold` is not called.

> [!WARNING]
> The block needs `<param name="gestures">`. Without it the page has no `kindle.gestures` object, and the first tap crashes Mesquite. The system log shows `mesquite (<pid>) segfault` and exit code 139.

The template also sets `ontap` and `onswipe` in `<head>`, before a tap can arrive, as in the configuration measured above. Whether that is required was not tested.

The browser's manifest also declares `drag`, `pinchzoom`, `multi_tap` and `hold`, none of them tried here.

## A way out

Every app needs a way back to the home screen. The Paperwhite 2 has no hardware home button, and the chrome bar with its buttons disappears when the manifest asks for `configureSearchBar=none`. The reliable way out is a button of your own on the page.

The template's **Home** button asks the app manager to open the home screen through [`kindle.messaging`](https://kindlemodding.org/wafs-and-mesquite/the-kindle-object/kindle-messaging.html):

```javascript
kindle.messaging.sendStringMessage(
  "com.lab126.appmgrd",
  "start",
  "app://com.lab126.booklet.home"
);
```

It needs `<param name="messaging" value="yes" />` in `<feature>`, and a permission for the service in `<kindle:messaging>`, which works as a whitelist of LIPC services.

## Debugging

Every check on the device costs a full deploy, so open `app/index.html` in a desktop browser first, with the sample data or the template's server, to check layout and logic. A desktop browser also runs `let`, arrow functions and template strings, while the Kindle's engine rejects a whole file that contains one, so check the syntax as well:

```sh
npx --yes acorn --ecma5 --silent app/app.js
```

The command prints nothing when the file is valid ES5 and names the line of the first construct the engine would reject.

The Kindle has no console and no developer tools, so the app reports on itself. The page writes progress and errors into a status line of its own, because `console.log` output cannot be read, and `window.onerror` in `index.html` catches JavaScript errors. The launcher writes what it did into `launcher.log` in the app folder, which you read over USB.

For anything deeper, a scriptlet with the line `cp /var/log/messages /mnt/us/documents/messages.log` copies the system log onto the user disk. Search the copy for your app id, for `wafjs`, the tag of the lines `kindle.device.log` writes, or for `mesquite`. A crashed runtime leaves `mesquite_<pid>_…_crash_<date>.txt` and a `.tgz` archive of the same name in `documents/`, and the archive holds the full system log of that moment as `syslog.txt`. The system log and the crash files carry the device serial number, so strip it before you share them.

## When the app is finished

Once the code has settled, the working copy and the registration can stay in place between launches, and the launcher can shrink to the `start` line and its two `sleep 2` pauses, plus the watcher start in an app with a [bridge](kindle-bridge.md). That saves a few seconds on every tap.

# The Kindle bridge

Part of the [kindle-waf-lab documentation](../README.md#documentation).

## The `kindle` objects

The `kindle` objects are enabled one by one with `<param>` entries in the `<feature>` block of the manifest, and an object exists on the page only when its param is there. The API is documented on [KindleModding](https://kindlemodding.org/wafs-and-mesquite/the-kindle-object/), except `kindle.appmgr`, whose lifecycle is described below.

| Object             | What it offers                                                                                                                         |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------- |
| `kindle.appmgr`    | lifecycle handlers `onload`, `ongo`, `onpause` and `onunload`, see below                                                               |
| `kindle.net`       | the Wi-Fi state: `getWirelessState()` returns `on` or `off`                                                                            |
| `kindle.device`    | `getDPI`, `setOrientation`, `log`                                                                                                      |
| `kindle.messaging` | `sendStringMessage` and `sendMessage`: a message to a LIPC service, which is how a "Home" button works                                 |
| `kindle.chrome`    | the runtime's own title bar, dialogs and spinner, for example `setTitleBar` and `setSpinnerState`                                      |
| `kindle.dev`       | most of `kindle.device`, plus `webkitLog` and account getters. `webkitLog('on')` does not bring `console.log` into `/var/log/messages` |
| `kindle.gestures`  | handlers for the gestures declared in the manifest. See the warning in [Gestures](writing-apps.md#gestures)                            |

Talking to a server needs none of them. `XMLHttpRequest` is enough.

The names each object holds on the Paperwhite 2, as a `for … in` loop lists them:

- `kindle.appmgr`: `back`, `forward`, `start`, `saveContext`.
- `kindle.messaging`: `receiveMessage`, `sendStringMessage`, `sendMessage`.
- `kindle.net`: `getWirelessState`, `setWirelessState`, `setWirelessPrompt`, `getActiveInterface`, `ensureConnection`, `ensureWifiConnection`, `roaming`, `registerNetworkEventListener`, `deregisterNetworkEventListener`, `registerHttpErrorListener`, `deregisterHttpErrorListener`, `backgroundRequestHeader`, `rffSessionId`, `confirmSSLException`.
- `kindle.device`: `log`, `getDPI`, `getCSSPixelsPerInch`, `setOrientation`, `hasScreenLight`, `getSoftwareVersionNumber`, `getSoftwareVersionString`, `getDeviceTypeString`, `getProcessMemory`, `clearCache`, `clearApplicationCache`, `clearCookies`, `loadResource`, `addDomainToWhitelist`, `setSensitivity`, `restartAfterPause`, `setScreenReaderSupport`, `controlStatus` and account and store getters.
- `kindle.chrome`: `setTitleBar`, `createHeader`, `createFooter`, `createDialog`, `createInputDialog`, `createContentWindow`, `setContentWinDisplay`, `hide`, `setSpinnerState`, `setEnforce96DPI`, `setMinimumFontSize`, `setImageRendering`, `setJavaScript`, `enableW3CStd`, `enableFrameFlattening`, `registerWindowOpenEventListener`, `deregisterWindowOpenEventListener`.

## The app lifecycle

`appmgrd` drives an app through its states, and the runtime passes each change to the page by calling a handler set on `kindle.appmgr`. The system log shows the runtime writing `Execute callback for event->N` for each event:

| Event | When                                                     | Handler                  |
| ----- | -------------------------------------------------------- | ------------------------ |
| 0     | right after the page loads                               | `kindle.appmgr.onload`   |
| 1     | the app is shown                                         | `kindle.appmgr.ongo`     |
| 2     | the user leaves the app                                  | `kindle.appmgr.onpause`  |
| 3     | `appmgrd` unloads the app, and the runtime process exits | `kindle.appmgr.onunload` |

A handler is a plain assignment such as `kindle.appmgr.onpause = function () { … };`. An event without a handler leaves `cannot find callback function for [N]` in the log. A `for … in` loop over `kindle.appmgr` lists every name you assign except these four, so a handler of yours that shows up in the loop has a mistyped name.

The page keeps running after `onpause`: its timers go on firing in the background until the app is unloaded. Sleep freezes the whole device, the page with it. Timers do not fire while it sleeps and go on after it wakes, and no lifecycle event marks either moment.

## From JavaScript to the shell

JavaScript in the runtime runs no commands and writes no files, so anything that changes the system goes through a bridge you build. This is the scheme the [Cleaner](../apps/cleaner/README.md) and [HW Info](../apps/hwinfo/README.md) apps use, and it needs no server:

1. Before starting the app, the launcher brings up a background process, the **watcher**.
2. The page writes a line with a command through `kindle.device.log`, which needs `<param name="device">`:

   ```javascript
   kindle.device.log(
     "wafjs",
     "CLEANER:remove:io.github.dersergioni.template:1789714512345:1789714426",
     "info"
   );
   ```

   The first argument is a tag the runtime puts into the log line, `wafjs` in the stock apps and in these, and the third is the log level. The line lands in `/var/log/messages` as `mesquite[<pid>]: I <app id>:wafjs:<line>:`. That log outlives an app restart, so every command carries two numbers. The nonce, the time in milliseconds, keeps one line from running twice and lets a retry count as a new command. The session tag, the launcher's start time in seconds, marks the run a line belongs to, and the watcher runs only lines with its own tag. The launcher unloads the page of the previous launch before it starts the watcher, so no page with an older tag is left to serve.

3. The watcher reads the log, runs the command and writes an answer file into the working copy.
4. Every two seconds the page loads that file again with a `<script>` tag, and the answer calls back into a function on the page. After a minute without an answer the page reports the failure. The page polls instead of using the tag's `onload` and `onerror` (guess, not verified: they may not fire for `file://` here). [`XMLHttpRequest` to `file://`](writing-apps.md#what-the-web-engine-supports) would work as well.

The watcher has to exit by itself. `appmgrd` cannot tell it whether the page is open, because its `activeApp` returns the id of the scriptlet launcher. So the page logs a ping on a timer, and the watcher exits when the pings stop or its own time limit runs out. The pings go on after the user leaves the app, until it is unloaded. A watcher whose limit passed during sleep exits on waking.

## Who can send a command

Any process can write to the system log, so a bridge that greps for the bare command would run a matching line from anyone. The watchers here require the whole line the runtime writes for their own app:

```sh
grep -o "^[^]]*mesquite\[[0-9][0-9]*\]: I $APP_RE:wafjs:CLEANER:[a-z][a-z]*:[A-Za-z0-9._-][A-Za-z0-9._-]*:[0-9][0-9]*:[0-9][0-9]*"
```

`$APP_RE` is the app id with its dots escaped, because a bare dot matches any character and the runtime's line for an app named `ioXgithubXdersergioniXcleaner` would pass. The `^[^]]*` anchor makes `mesquite[pid]` the first bracketed field. A page chooses its text but not the prefix the runtime writes in front of it, so another WAF cannot fake the line by putting that prefix into its own message. Nor can it start a line of its own, because a line feed or carriage return in the message reaches the log as a space. A native process can, with `logger` for example. The rule holds only for whole lines. The watcher reads the last 64 KiB of the log, and the window usually starts inside a line, so it drops that first piece. Otherwise another WAF could pad its message until the cut fell right before a copy of the prefix.

The nonce, the session tag and the name check (no path escape, SQL or shell characters) check the shape and age of a command, not its sender. A shared secret would not help either, because any app can read the app folders under `/var/local/mesquite`. On a device with one owner and apps you installed yourself, this is enough.

# HW Info

Shows the Kindle's hardware: a summary, the raw output of the commands behind it, and a button that saves the report to a file. Everything runs on the Kindle itself, and the commands only read.

Part of [the documentation](../../README.md#documentation). The numbers this app reports are collected in [Inside the Paperwhite 2](../../docs/paperwhite-2.md).

## Files

- `app/` - copied to `documents/hwinfo/` on the Kindle:
  - `hwinfo.sh` - the launcher and the **HW Info** book.
  - `collect.ash` - runs the commands into `report.txt` and turns the report into `data.js`.
  - `watcher.ash` - the background process that saves the report.
  - `config.xml` - the manifest, with every setting explained in [examples/app-template/app/config.xml](../../examples/app-template/app/config.xml).
  - `index.html`, `app.js` - the page.
  - `data.js` - a report from a Paperwhite 2 for development on the computer. On the Kindle `collect.ash` writes it.
- `hwinfo_deploy.sh` - copies `app/` to the Kindle over USB.
- `hwinfo_uninstall.sh` - the **HW Info Uninstall** book: removes HW Info from the device.

## Using it

Deploy from this folder, then eject the Kindle:

```sh
./hwinfo_deploy.sh
```

Tap the **HW Info** book. The page opens after a few seconds, once the report is collected:

- **Summary** shows the main facts in one table, from the SoC and the flash layout to the battery, the input devices and the loaded kernel modules.
- **System**, **Storage**, **Screen**, **Power** and **Buses** show the commands behind the summary, each with its output.
- **Up** and **Down** page one screen, and a swipe up or down does the same.
- **Save to file** writes the report to `documents/hwinfo/hwinfo-<date>-<time>.log`, a new file every time, and names it in the status line.
- **Home** leaves HW Info.

<p align="center">
  <img src="../../docs/images/hwinfo-summary-top.png" width="260" alt="The summary on a Paperwhite 2, top: device, board, firmware, kernel, SoC, CPU, RAM, flash, partitions, screen">
  <img src="../../docs/images/hwinfo-summary-bottom.png" width="260" alt="The summary, bottom: free space, panel, waveform, front light, battery, input devices, I2C devices, kernel modules">
</p>

A tap on the status line toggles an input trace: after each touch it lists the events the page received and how far the finger moved.

The report leaves out the serial number and the board id and keeps only the prefixes that identify the model. The `dmesg` lines under **Buses** are not cleaned, so check them for network names or adapter addresses before you share a report.

## What the summary knows

The model, board and eMMC maker tables and the paths in `collect.ash` are those of the Paperwhite 2. On other models the summary shows raw codes and skips the rows whose command fails. The comment above each table in `app/app.js` names its source.

## How it works

The launcher runs as root, so it collects the report before the page opens and writes it into `data.js`, which the page loads as a script. **Save to file** goes through [the Kindle bridge](../../docs/kindle-bridge.md#from-javascript-to-the-shell). The page logs `HWINFO:save:report:<nonce>:<session>`, the watcher copies `report.txt` to `documents/hwinfo/` and answers with `done/report.<nonce>.js`, and the page shows the file name. Besides `save`, the watcher knows only `ping`, the page's sign of life.

Paging uses Mesquite's own swipe gesture, `kindle.gestures.onswipe`. In a desktop browser the page falls back to mouse events.

## Removing HW Info

`documents/hwinfo/` holds the saved reports, and the uninstall deletes it. Copy them over USB first if you need them.

Deploy the uninstall scriptlet from this folder, eject the Kindle, and tap the **HW Info Uninstall** book:

```sh
../../deploy_scriptlets.sh hwinfo_uninstall.sh
```

The scriptlet unloads the page, stops the watcher, deletes the registry entry, the pid file `/var/local/hwinfo-watcher.pid`, the working copy `/var/local/mesquite/hwinfo`, the data folder `/var/local/mesquite/io.github.dersergioni.hwinfo`, the `localStorage` folder `/mnt/us/.active_content_sandbox/hwinfo` and `documents/hwinfo/`, then deletes itself and asks the library to rescan, so both books disappear.

## Troubleshooting

- **Nothing opens after the tap.** Open `documents/hwinfo/launcher.log` over USB. A `FAIL: …` line names the failed step, and `report: N lines` shows that the collector ran.
- **"no reply from watcher" after Save to file.** The watcher stops 15 minutes after the tap, so after a longer pause tap the **HW Info** book again. Otherwise `documents/hwinfo/watcher.log` shows whether the watcher started and whether the command reached it. Every launch overwrites that file, so the log of the previous run is kept next to it as `watcher-prev.log`.
- **"not saved: could not write documents/hwinfo/: the disk is full or in USB mode".** The user disk is out of space, or the Kindle is connected over USB and the firmware has unmounted it.
- **A summary row is missing.** The raw output of that command in its tab shows the error.

See also [Debugging](../../docs/writing-apps.md#debugging).

## Tests

`tests/run.sh` checks the command bridge on a computer. It builds a fake device tree, writes command lines into a fake system log the way the runtime does, and runs `watcher.ash` in it. A save writes the report, while lines the runtime did not write for HW Info, lines from an earlier run and a repeated line save nothing. With `busybox` installed the watcher runs under BusyBox, as on the Kindle, and CI runs it that way. From the repository root:

```sh
apps/hwinfo/tests/run.sh
```

CI's BusyBox is newer than the Kindle's, see [Cleaner's tests](../cleaner/README.md#tests).

Tested on the Paperwhite 2: the report and the summary, the Up and Down buttons and the input trace.

## Development on the computer

`app/index.html` opens in a browser with the sample `data.js`. A desktop browser has no `kindle.device.log`, so **Save to file** reports `no kindle.device.log: nothing to send the command with`.

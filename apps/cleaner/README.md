# Cleaner

Lists the WAFs installed on the Kindle and deletes the ones you choose, together with their data and their folder in `documents/`. Everything runs on the Kindle itself.

Part of [the documentation](../../README.md#documentation). What an app is made of is in [How an app starts](../../docs/how-an-app-starts.md), and the way Cleaner reaches the shell in [The Kindle bridge](../../docs/kindle-bridge.md).

## Files

- `app/` - copied to `documents/cleaner/` on the Kindle:
  - `cleaner.sh` - the launcher and the **Cleaner** book.
  - `scan.ash` - builds the list of apps into `data.js`.
  - `watcher.ash` - the background process that runs delete commands.
  - `common.ash` - the paths, the registry write and the checks the other three share, so the list and the deletes follow the same rules.
  - `config.xml` - the manifest, with every setting explained in [examples/app-template/app/config.xml](../../examples/app-template/app/config.xml).
  - `index.html`, `app.js` - the page.
  - `data.js` - a sample list for development on the computer. On the Kindle `scan.ash` writes it.
- `cleaner_deploy.sh` - copies `app/` to the Kindle over USB.
- `cleaner_uninstall.sh` - the **Cleaner Uninstall** book: removes Cleaner from the device.

## Using it

Deploy from this folder, then eject the Kindle:

```sh
./cleaner_deploy.sh
```

Tap the **Cleaner** book. The page opens after a few seconds.

Each row is one app: its id, code folder, size, number of files, date and tags, followed by the size of each other folder it owns. An app can own four folders: its code (`/var/local/mesquite/<folder>`), its data folder (`/var/local/mesquite/<id>`), its `localStorage` (`/mnt/us/.active_content_sandbox/<folder>`) and its folder in `documents/`. Each app row has two buttons:

- **remove** deletes the code, the data folder, `localStorage`, the registry entry and the folder in `documents/`, after which the book leaves the library.
- **reinstall** does the same but keeps the folder in `documents/`. The book remains in the library, and its next tap installs the app from scratch, with empty `localStorage`. The button appears only when the app has a folder in `documents/`.

The first tap turns the button into **Sure?**, and a second tap, at least 0.7 s and at most 10 s later, runs the command. The lower limit keeps a double tap on the slow screen from deleting anything.

<p align="center">
  <img src="../../docs/images/cleaner-sure.png" width="320" alt="Cleaner after a reinstall: the template row says its app and data were removed, and the HW Info row shows remove next to Sure?">
</p>

Folders in `/var/local/mesquite` without a registry entry, left over from half-removed apps, get rows of their own: a code folder is tagged "unregistered" and has a **delete folder** button, a data folder is tagged "app data" and has a **delete data** button.

The button bar at the top:

- **Show system (N)** lists the system apps, which are hidden by default.
- **Refresh** reloads the list.
- **Up** and **Down** flip one screen of a long list, and a swipe up or down does the same.
- **Home** leaves Cleaner.

## What is protected

- Firmware and jailbreak apps (`com.lab126.*`, `com.amazon.*`, `tech.hackerdude.*`, `org.kindlemodding.*`) and firmware folders (`store`, `browser`, `pillow`, `shared`, `features`, `kual`, `kmc`, `mkk` and others) are tagged "system" and have no delete buttons. The lists are written out by name, so a component missing from them is offered for deletion like any other app.
- Cleaner's own row has no delete buttons. Remove Cleaner with `cleaner_uninstall.sh`.
- A registry entry that points outside `/var/local/mesquite`, KUAL for example, stays untouched, and the list leaves it out.
- A folder that any registry entry uses, however the path is written, is never offered as "unregistered", and neither is any folder while the registry cannot be read.
- Before deleting an app, Cleaner unloads it with `lipc-set-prop com.lab126.appmgrd stop app://<id>`, so no running Mesquite loses its files.
- A folder or `localStorage` that another registration also uses stays, and only the deleted app's entry goes.
- In `documents/` the folder with the app's launcher goes whole only when it holds nothing but the app: its launchers and their `.sdr` folders, web files, `.ash` and `.log` files, and the `._*` and `.DS_Store` files a Mac leaves. When it holds a book, a `.txt` or another app's launcher, only the launcher and its `.sdr` go, and the answer names what kept the folder. The row shows in advance which of the two will go. When more than one launcher has the app's id and they sit in different folders or beside other files, all of them stay.
- Every launch backs up the registry to `documents/cleaner/appreg.db.<session>.bak` and keeps its own copy and the two newest others. If the backup fails, Cleaner does not start.
- Before deleting a folder, the watcher archives it into `documents/cleaner/removed/` and syncs the archive to the disk. A folder whose archive cannot be written stays, and when that is the code folder, the whole app stays.
- The registry entry goes after every archive and before any folder, in one transaction. If the registry cannot be written, because appmgrd holds it for example, nothing is deleted.

The watcher repeats every check the page makes, and the reason for a refusal appears in the row and in the status line.

## How it works

Cleaner runs its commands through [the Kindle bridge](../../docs/kindle-bridge.md#from-javascript-to-the-shell):

1. A tap on the **Cleaner** book runs the launcher: it backs up the registry, refreshes the working copy, registers the app, builds the list with `scan.ash` into `data.js` and starts `watcher.ash` in the background.
2. Mesquite opens the page with the list.
3. A tap on a button, then on **Sure?**, makes the page call `kindle.device.log("wafjs", "CLEANER:remove:<id>:<nonce>:<session>", "info")`.
4. The line lands in `/var/log/messages`.
5. The watcher reads the log, archives the app's folders, deletes its registry entry and then the folders, writes the answer `done/<id>.<nonce>.js` and rebuilds `data.js`.
6. The page loads the answer as a script and shows the result.

Only commands of the current launch run, and only from log lines the runtime wrote for Cleaner, see [Who can send a command](../../docs/kindle-bridge.md#who-can-send-a-command).

The watcher stops when the page goes quiet, or after 15 minutes at most. The page keeps pinging it from the background, so in practice the 15 minutes apply, and after that you tap the **Cleaner** book again before the next delete. `documents/cleaner/watcher.log` shows what the watcher did.

The watcher builds every path itself from a plain folder name and never deletes through a symlink. One edge case remains. When a symlink in `/var/local/mesquite` points at another folder there, the target is listed as "unregistered". Deleting it breaks the app that starts through the link, and its archive in `removed/` restores it.

## Removing Cleaner

`documents/cleaner/` holds the registry backups and the archives of deleted apps, and the uninstall deletes it. Copy them over USB first if you need them.

Deploy the uninstall scriptlet from this folder, eject the Kindle, and tap the **Cleaner Uninstall** book:

```sh
../../deploy_scriptlets.sh cleaner_uninstall.sh
```

The scriptlet stops Cleaner and deletes its registry entry, its pid file `/var/local/cleaner-watcher.pid`, `/var/local/mesquite/cleaner`, `/var/local/mesquite/io.github.dersergioni.cleaner`, `/mnt/us/.active_content_sandbox/cleaner` and `documents/cleaner/`, then deletes itself and has the library rescanned, so both books disappear. If the registry stays busy for 5 seconds, it stops with an error before deleting anything, and the book stays for a retry.

## Restoring after a delete

Restoring takes a scriptlet on the Kindle, because USB does not reach the registry and the app folders. Over USB, look in `documents/cleaner/` and note the two numbers in the archive names: the `<session>`, which the registry backup `appreg.db.<session>.bak` carries as well, and the `<nonce>` of the delete, which all its archives share. Then save the file below as `cleaner_restore.sh` in the repository root, deploy it from there with `./deploy_scriptlets.sh cleaner_restore.sh`, eject the Kindle and tap the **Cleaner Restore** book.

`cleaner_restore.sh`

```sh
#!/bin/sh
# Name: Cleaner Restore
# Author: you
# DontUseFBInk

SESSION=1789840599     # the first number: the launch, as in appreg.db.<session>.bak
NONCE=1789840612345    # the second number: the delete

# an app folder from its archive
tar xzf "/mnt/us/documents/cleaner/removed/template.$SESSION.$NONCE.tgz" -C /var/local/mesquite

# The registry as of that session. .restore goes through SQLite's locking, and the reboot
# right after keeps appmgrd from writing its old state back
if ! sqlite3 /var/local/appreg.db ".restore '/mnt/us/documents/cleaner/appreg.db.$SESSION.bak'"; then
    /mnt/us/libkh/bin/fbink -q -y -2 "registry restore failed, no reboot"
    exit 1
fi

# the book deletes itself, so that a second tap does not roll the registry back again
rm -rf /mnt/us/documents/cleaner_restore.sh /mnt/us/documents/cleaner_restore.sdr
/mnt/us/libkh/bin/fbink -q -y -2 "restored from session $SESSION, rebooting"
sleep 3
reboot
```

Restore the folders first and the registry last. If the screen keeps the message and nothing happens, hold the power button for about 20 seconds.

The registry backup of a launch is deleted at the third launch after it, while the archives stay, so restore the registry soon after the delete. A backup returns the registry to that launch, so entries deleted after it come back as well.

A folder deleted from `documents/` comes back the same way from `documents-<path>.<session>.<nonce>.tgz`, with `-C /mnt/us/documents`, and `localStorage` from `sandbox-<folder>.<session>.<nonce>.tgz`, with `-C /mnt/us/.active_content_sandbox`. Both are on the user disk, so unpacking them over USB on the computer works as well.

The registry copies hold the device's app registry, so strip identifiers before you share them. Nothing prunes `documents/cleaner/removed/`, so remove old archives over USB.

## Troubleshooting

- **The list is empty or has no apps.** Look at the `apps: N` line in `documents/cleaner/launcher.log`. A registry error appears in the status line.
- **After "Sure?" the row hangs and "no reply from watcher" appears.** `documents/cleaner/watcher.log` shows whether the watcher started, whether the command reached it and why it was refused. Each launch overwrites it and keeps the previous run as `watcher-prev.log`, so check the time stamps.
- **The status says "no kindle.device.log".** The manifest lacks `<param name="device">`, or the page was opened outside the runtime.

See also [Debugging](../../docs/writing-apps.md#debugging).

## Tests

`tests/run.sh` checks the launcher, the list and the delete rules on a computer. It builds a fake device tree with a registry, apps, their data and their books, runs `cleaner.sh`, `scan.ash` and `watcher.ash` in it, and checks what is left. Stand-ins inject the failures: a `sqlite3` that fails one query, a process that holds the registry, a watcher left from an earlier launch, a forged line in the log. It needs `sqlite3`. With `busybox` installed the scripts run under BusyBox, as on the Kindle, and CI runs them that way. From the repository root:

```sh
apps/cleaner/tests/run.sh
```

CI's BusyBox and sqlite are newer than the Kindle's 1.28.3 and 3.26.0. What the scripts rely on was checked on the device itself: `sqlite3 -bail` with the SQL on stdin rolls a failed transaction back, and a registry another process holds answers `database is locked`.

Tested on the Paperwhite 2: remove and reinstall on a real app, including the `localStorage` reset, a failed archive that leaves the app whole, paging and the button bar.

## Development on the computer

`app/index.html` opens in a browser with the sample `data.js`. A desktop browser has no `kindle.device.log`, so a delete reports `no kindle.device.log: nothing to send the command with`.

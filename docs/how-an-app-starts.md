# How an app starts

Part of the [kindle-waf-lab documentation](../README.md#documentation).

## What runs on a Kindle

A Kindle runs Linux with userspace programs written by **Lab126**, the Amazon division that builds the device, hence the service names `com.lab126.*`.

The Store, the browser and the apps in this repository are WAFs: folders of HTML and JavaScript run by a stock program called **Mesquite**, a WebKit runtime without a browser interface. Mesquite opens a folder that holds an app description and a start page, and shows that page full screen. The home screen and the reader are something else: Java _booklets_, written against the firmware's internal Java framework.

The firmware sets two rules for a WAF: it is a folder with a `config.xml` that Mesquite opens, and the app manager `appmgrd` starts only an app registered in the app registry `appreg.db`. Where the folder lives, how it gets there and what writes the registry are up to you.

This repository uses the launcher scheme common in the community, where your app opens with a tap on a "book" in the library. That book is a **scriptlet**, a shell script with an `.sh` extension. The library shows it as a book, and sh_integration, a jailbreak component, runs it as root when tapped. [KAnki](https://github.com/crizmo/KAnki/blob/172a7feac48bbbe7f89b068958a454db6cffec52/kanki.sh) uses the same scheme, and [Credits](../README.md#credits) says where it comes from.

A tap on the book leads to a running app in five steps:

1. sh_integration runs the `.sh` file as root.
2. The script asks `appmgrd` to unload any previous instance of the app, then copies the app files to `/var/local/mesquite/` and writes the app's id into `appreg.db`.
3. The script asks `appmgrd` to open the app. Both requests travel over LIPC, the firmware's message service on top of D-Bus.
4. Mesquite reads `config.xml` and opens the start page `index.html`.
5. The page runs, and can ask a server for data with `XMLHttpRequest`.

In the paths below, `myapp` stands for the folder name of your app. The template uses `template`, so its launcher is `documents/template/template.sh` and its working copy `/var/local/mesquite/template/`.

## The book is a shell script

[sh_integration](https://github.com/KindleModding/sh_integration) has two parts, and the jailbreak registers both in `appreg.db`. The library scanner indexes `documents/`, and for an `.sh` file it loads **Extractor**. Extractor reads the [header](https://kindlemodding.org/kindle-dev/scriptlets.html) from the first 6 lines of the file and registers the book, so a title and an author appear in the library. **Launcher** runs the script when the book is tapped, and afterwards asks the scanner for a full rescan.

The header is a block of comments:

```sh
#!/bin/sh
# Name: Silent Test
# Author: you
# DontUseFBInk
```

`Name` and `Author` label the book in the library. The value is everything after `# Name: ` up to the end of the line, so a comment on the same line lands in the title. The parser also understands `# Icon:` (a path to an image, or `data:image/...;base64,...`) and `# UseHooks` ([Removing an app](#removing-an-app)), and ignores other lines.

Launcher runs as the `framework` user and starts the script through the jailbreak's setuid helper, as `su -c "sh -l <file>"` ([launcher/main.c](https://github.com/KindleModding/sh_integration/blob/adb7ef5c570a25c76fd64e94837ae0f590bd3b9c/launcher/main.c#L152)). The shebang and the executable bit therefore do not matter, and everything after the header runs as root. [Why root survives a reboot](jailbreak.md#why-root-survives-a-reboot) describes the helper.

The shell is **ash** from **BusyBox**, a single executable holding simplified versions of the standard utilities: `sh`, `ls`, `cp`, `grep`, `sed` and the rest. ash is POSIX `sh`, with only some bash extensions depending on the build. Scripts for the Kindle are written in POSIX `sh`, and the utilities may lack flags you know from macOS or a desktop Linux.

> [!WARNING]
> Save scriptlets with LF line endings. With Windows CRLF endings every line ends in `\r`, and `sh` fails with a syntax error. The deploy scripts in this repository refuse to copy such a file, and `.gitattributes` keeps them LF in the repository.

## Printing on the screen

Without `# DontUseFBInk`, the script's stdout and stderr go to the screen, so command errors are visible. sh_integration prints them with **FBInk** ([source](https://github.com/NiLuJe/FBInk)), a community tool the jailbreak installs at `/mnt/us/libkh/bin/fbink`. FBInk writes straight into the **framebuffer**, the kernel's interface to the screen `/dev/fb0`, past the X11 graphics system. With the flag the script prints nothing. A finished scriptlet wants that, but while you debug, it also hides errors.

To show that output, sh_integration first clears the screen with `fbink -k`, which also wipes the status bar. The system then repaints only the parts of the bar that change, so it stays half-drawn until the next full redraw.

A working scriptlet therefore sets `# DontUseFBInk` and prints on its own, without clearing anything:

```sh
/mnt/us/libkh/bin/fbink -q -y -2 "text"
```

`-y -2` is the second line from the bottom, and `-q` hides FBInk's messages about setting up the display. The launchers in this repository call it only when something failed, so a successful run leaves the screen and the status bar alone, while an error is still visible.

## The launcher

The launcher `myapp.sh` is the book in the library. On a tap it:

1. unloads any previous instance with `lipc-set-prop com.lab126.appmgrd stop app://<id>`, so that no loaded page runs on files being replaced.
2. copies `documents/myapp/` to `/var/local/mesquite/myapp/`, deleting the previous copy first.
3. registers the app in `appreg.db`.
4. waits 2 seconds, starts the app with `lipc-set-prop com.lab126.appmgrd start app://<id>`, and waits 2 seconds more.

The launcher does not outlive the start for long. Within a few seconds, often before the 2-second pause after `start` is over, `appmgrd` ends sh_integration's Launcher, and the script dies with it without running its traps. A probe set to write a line every second after `start` wrote none. So nothing that must happen comes after `start`, and a process that has to stay, such as a watcher, is started before it, in a session of its own with `setsid`. Two launches of one book do not overlap either. A quick second tap started its launch only after the first had ended.

## Where the files live

The launcher copies the app from one partition to another:

| Path          | What it is                                                                                                                         | Over USB    |
| ------------- | ---------------------------------------------------------------------------------------------------------------------------------- | ----------- |
| `/mnt/us/`    | the user disk, a FAT partition, shown over USB as the "Kindle" disk. Your files land in `documents/`, that is `/mnt/us/documents/` | visible     |
| `/var/local/` | the system partition, where the firmware keeps the app registry and the working copies of apps                                     | not visible |

While the Kindle is mounted over USB, the firmware unmounts `/mnt/us`, and its files disappear from under any program that uses them. That is why the sources stay on the user disk, where you copy them over USB, and Mesquite runs the working copy in `/var/local`. The full partition table is in [The eMMC layout](paperwhite-2.md#the-emmc-layout).

The user disk is a FAT partition, which has no file owners and no permissions, and USB opens it without a password. So deploying is a plain file copy, and anyone with the USB cable can change the code that the next tap runs as root.

In this scheme one folder in `documents/` holds everything the app needs:

```text
documents/myapp/
  myapp.sh       the launcher, a book in the library
  helper.ash     a helper script: with an .sh extension it would become another book
  config.xml     the manifest, required
  index.html     the entry point
  app.js
  config.js      settings such as the API address, written by the deploy script
```

A scriptlet works from a nested folder, so the whole app lives in one folder and the library shows one book. The Kindle lists files of supported formats as books, `.txt` among them, so logs use `.log`, settings use `.js`, and helper scripts use `.ash`, named after the shell, and are run explicitly with `sh helper.ash`.

Since every tap deletes the previous working copy, leftover folders appear only when an app changes its id or its folder name.

## The registry

`appreg.db` is an [SQLite database](https://kindlemodding.org/kindle-hacking/appreg.html) at `/var/local/appreg.db`, and the launcher writes it with the firmware's `sqlite3` tool. An app's registration is four rows: its id in `handlerIds`, and the three properties `command`, `lipcId` and `supportedOrientation` (`U` for the upright screen) in `properties`. The command points Mesquite at the working copy:

```text
/usr/bin/mesquite -l io.github.<user>.myapp -c file:///var/local/mesquite/myapp/
```

`-l` is the id and `-c` the working copy. Stock WAFs are registered the same way. The launcher also makes sure the table `interfaces` has the row `application`. That table lists handler kinds, not apps, and the row is shared with the firmware's apps.

The schema, read with `sqlite3 /var/local/appreg.db .schema`, decides how to write the rows safely. In `properties` the primary key is `(handlerId, name)` with `ON CONFLICT REPLACE`, and `handlerIds` has a text key with `ON CONFLICT IGNORE`. So a plain `INSERT` replaces a property, duplicates are impossible, and `INSERT OR IGNORE` into `handlerIds` is safe. A property that an earlier version of your launcher wrote under a name the current one no longer uses would survive untouched, so delete the app's properties before inserting.

The id is the same everywhere: `widget id` in `config.xml`, and `APP_ID` in the launcher and in the uninstall script, which is also what the lipc commands interpolate into `app://<id>`. Guess, not verified: where it differs, a tap on the book opens nothing while the launcher log still says the start command returned 0.

## appmgrd and LIPC

`appmgrd` starts and stops apps by id. Scripts talk to it, and to the other Lab126 services, over LIPC. The Kindle has no terminal, so these commands run from a scriptlet, and their output appears on screen unless the header carries `# DontUseFBInk`:

```sh
# Open an app by id
lipc-set-prop com.lab126.appmgrd start app://io.github.dersergioni.template

# Go back to the home screen
lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home

# Battery charge in percent (-i: an integer property)
lipc-get-prop -i com.lab126.powerd battLevel
```

The unload before the start is required. `appmgrd` keeps a WAF loaded in the background after you leave it, and a repeated `start` brings that instance back with the old manifest and the old page. With `stop` first, a changed manifest takes effect the next time the app opens, with no reboot.

Both pauses around the start are needed too. Without the second one the app closes a second after it opens, and without the first one the library can flash over the app.

## Mesquite opens the page

`appmgrd` runs the registered command, and Mesquite opens the working copy. It reads the manifest `config.xml`, whose settings the [template's manifest](../examples/app-template/app/config.xml) comments one by one, and loads `index.html`. The engine is an old WebKit, at the level of Safari 4 and 5, so the page is written in ES5. [What the web engine supports](writing-apps.md#what-the-web-engine-supports) lists what works.

From there the page reaches your server with `XMLHttpRequest`, as the template shows, and the firmware through the `kindle` objects the manifest enables. [The Kindle bridge](kindle-bridge.md) describes those objects and how a page gets a shell command run.

Apart from the working copy, the runtime gives an app two folders of its own:

- `/var/local/mesquite/<app id>/`, the data folder, on the system partition. It holds two small files, `whitelistCerts` and `invalidatedTimeStamp`.
- `/mnt/us/.active_content_sandbox/<code folder>/` on the user disk, named after the code folder rather than the id. Its `resource/LocalStorage/file__0.localstorage` is the page's `localStorage`, an SQLite database. The folder is hidden, and USB shows it as `/Volumes/Kindle/.active_content_sandbox/`.

An update replaces only the working copy. These two folders stay, and the app keeps its `localStorage`. For a start with empty storage, delete the app's folder in `.active_content_sandbox` too, which is what Cleaner's **reinstall** does.

Next to the apps' folders in `/var/local/mesquite`, two more belong to the firmware and must not be deleted: `shared`, which holds scripts the stock WAFs share, and `features`. [Cleaner](../apps/cleaner/README.md#what-is-protected) protects a longer list.

## Removing an app

The working copy and the registration are on the system partition, which USB does not expose, so a scriptlet on the device removes them. It unloads the app, deletes its four rows and leaves `interfaces` alone, because the firmware's own apps rely on its `application` row. Then it deletes the working copy, the data folder, the `localStorage` folder and the app's folder in `documents/`, and last of all itself. [Cleaner](../apps/cleaner/README.md) does the same for any WAF.

sh_integration has a second mode that could replace a separate uninstall script. With the line `# UseHooks` in the header, it loads the file with `source` and calls one function for each event, instead of running the file from top to bottom:

```sh
#!/bin/sh
# Name: My App
# UseHooks

on_install() { :; }  # the book has appeared in the library
on_run() { :; }      # a tap on the book
on_remove() { :; }   # the book has been deleted from the library
```

All of the launcher's code then goes into `on_run`, because code outside the functions runs on every event, the library scan included. `on_remove` could clean up the working copy and the registration when the book is deleted. It does not work here:

- `on_install` runs at every library reindex rather than once, so it cannot hold a one-time install.
- in sh_integration 4.1.0 the `on_remove` call is broken: it [hands the command to `su` in place of the program name, without `-c`](https://github.com/KindleModding/sh_integration/blob/adb7ef5c570a25c76fd64e94837ae0f590bd3b9c/extractor/main.c#L352), so `su` starts with no command and the hook never runs, while `on_install` is called correctly with `su -c`.
- on the Paperwhite 2 a long press on a scriptlet book opens no menu, so the book cannot even be deleted from the library in the usual way.

That is why every app here ships a separate uninstall scriptlet.

# Reference

Part of the [kindle-waf-lab documentation](../README.md#documentation).

## Other ways to run code on a Kindle

A WAF is one of several ways to run code on a Kindle, and the one this repository teaches. Each way, with where it is documented:

| Way                                                                                   | Needs the jailbreak | Documented at                                                                                                                |
| ------------------------------------------------------------------------------------- | ------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| **WAF** - HTML and JavaScript in the stock Mesquite                                   | yes                 | this repository                                                                                                              |
| **Scriptlet** - an `.sh` file in `documents/` that the library shows as a book        | yes                 | [examples/hello](../examples/hello/README.md), [KindleModding](https://kindlemodding.org/kindle-dev/scriptlets.html)         |
| **KUAL extension** - a menu entry in the third-party launcher KUAL                    | yes                 | [KindleModding](https://kindlemodding.org/jailbreaking/Legacy/post-jailbreak/installing-kual-mrpi/)                          |
| **Native program** - C or C++ for ARM, on GTK2 or drawing into the framebuffer        | yes                 | [kindle-sdk](https://kindlemodding.org/kindle-dev/kindle-sdk.html), [koxtoolchain](https://github.com/koreader/koxtoolchain) |
| **Java app** - a booklet or a kindlet from Amazon's old development kit               | yes                 | little public documentation                                                                                                  |
| **Mesquito** - third-party WAFs without the jailbreak, through the cache of the Store | no                  | [README](https://github.com/KindleModding/Mesquito), archived in 2026                                                        |
| **KWebBrew** - HTML pages from a folder, opened in the Experimental Browser           | no                  | [README](https://github.com/KindleModding/KWebBrew/blob/main/README.md), archived in 2025                                    |

## Glossary

| Term                     | What it means                                                                                                                                                                                                       |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **`appmgrd`**            | The firmware's app manager. It starts and stops apps by id, and keeps a WAF loaded in the background after you leave it.                                                                                            |
| **`appreg.db`**          | The SQLite registry at `/var/local/appreg.db` that maps an app id to the command that starts it.                                                                                                                    |
| **booklet**              | An app of the firmware's internal Java framework: the home screen, the reader, the settings.                                                                                                                        |
| **chrome bar**           | The wide bar under the status bar, with the app title and buttons. Drawn by `com.lab126.chromebar`, controlled by `configureSearchBar` in a manifest.                                                               |
| **code folder**          | The folder in `/var/local/mesquite/` that a registered command starts an app from. For the apps here it is the working copy.                                                                                        |
| **data folder**          | The folder `/var/local/mesquite/<app id>/` that Mesquite creates for an app, with two small files of its own.                                                                                                       |
| **Experimental Browser** | The Kindle's built-in web browser, opened from the menu on the home screen. It runs on the same WebKit as the WAFs.                                                                                                 |
| **FBInk**                | A community tool that prints text and images straight into the framebuffer. The jailbreak installs it at `/mnt/us/libkh/bin/fbink`.                                                                                 |
| **framebuffer**          | The kernel's interface to the screen, `/dev/fb0`: pixels written there appear on the panel, bypassing X11.                                                                                                          |
| **KPM**                  | Kindle Package Manager, the community package manager, reached with `;kpm` commands in the search bar.                                                                                                              |
| **KUAL**                 | Kindle Unified Application Launcher, a third-party menu for scripts and extensions.                                                                                                                                 |
| **launcher**             | The scriptlet that copies a WAF to `/var/local/mesquite`, registers it in `appreg.db` and starts it through `appmgrd`. Not the same thing as the launcher inside sh_integration, which runs the scriptlet on a tap. |
| **LIPC**                 | The firmware's lightweight interprocess communication service, a wrapper over D-Bus. `lipc-set-prop` and `lipc-get-prop` talk to it from the shell.                                                                 |
| **Mesquite**             | The firmware program that runs a WAF: WebKit without the browser interface.                                                                                                                                         |
| **Mesquito**             | A community project that runs third-party WAFs without a jailbreak by replacing the Store's cache. Not the same thing as Mesquite.                                                                                  |
| **nonce**                | The device time in milliseconds that every bridge command carries, so that a log line runs once and a retry counts as a new command.                                                                                |
| **pillow**               | The firmware service that draws the system dialogs and the narrow status bar, itself HTML on WebKit.                                                                                                                |
| **Pinot**                | The board codename of the Paperwhite 2.                                                                                                                                                                             |
| **scriptlet**            | A shell script in `documents/` that the library shows as a book and runs as root when tapped. Made possible by sh_integration.                                                                                      |
| **`.sdr`**               | The sidecar folder the library creates beside every book, for bookmarks and reading position. It stays behind when the book itself is deleted over USB.                                                             |
| **session tag**          | The launcher's start time in seconds, carried by every bridge command, so that the watcher drops lines left in the log by earlier runs.                                                                             |
| **sh_integration**       | The jailbreak component that turns `.sh` files into books and runs them: an extractor plugin for the library scanner, plus a launcher.                                                                              |
| **WAF**                  | Web Application Framework: an app made of HTML and JavaScript that Mesquite runs.                                                                                                                                   |
| **Wario**                | The hardware platform of the Paperwhite 2, shared with the Kindle 2014, the Voyage and the Paperwhite 3.                                                                                                            |
| **watcher**              | The background process of Cleaner and HW Info that reads commands from the system log and runs them as root, described in [the Kindle bridge](kindle-bridge.md#from-javascript-to-the-shell).                       |
| **working copy**         | The copy of an app under `/var/local/mesquite/<code folder>/`, for example `/var/local/mesquite/template/`, that the registered start command points the runtime at. The launchers here recreate it at every start. |

## Where a claim comes from

The device behind this documentation:

| Device                                      | Firmware | Jailbreak    | Read with                                                             |
| ------------------------------------------- | -------- | ------------ | --------------------------------------------------------------------- |
| Kindle Paperwhite 2 (6th generation, Wi-Fi) | 5.12.2.2 | WinterBreak2 | `cat /etc/prettyversion.txt`, Settings → Device Options → Device Info |

Nothing here was run on another model. Other Kindles of the [Wario platform](paperwhite-2.md#where-it-sits-in-the-family) (Kindle 2014, Voyage, Paperwhite 3) run the same firmware family and are likely to behave the same way, and KindleModding [documents the mechanism](https://kindlemodding.org/wafs-and-mesquite/index.html) the apps rely on for Kindles in general.

A statement about the device was measured on this Paperwhite 2, unless it links a source or is marked "Guess, not verified": an explanation that fits what was seen but was never tested. [Inside the Paperwhite 2](paperwhite-2.md) gives the source of each value in its tables.

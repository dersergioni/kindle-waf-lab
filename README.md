# kindle-waf-lab

[![checks](https://github.com/dersergioni/kindle-waf-lab/actions/workflows/checks.yml/badge.svg)](https://github.com/dersergioni/kindle-waf-lab/actions/workflows/checks.yml)

Apps for a jailbroken Kindle, built as web pages with root shell scripts behind them. **WAF** is the firmware's own name for such an app, a Web Application Framework app, and has nothing to do with a web application firewall.

<p align="center">
  <img src="docs/images/cleaner-list.png" width="260" alt="Cleaner on the Kindle: the installed apps, each with its folders, sizes and remove and reinstall buttons">
  <img src="docs/images/hwinfo-summary-top.png" width="260" alt="HW Info on the Kindle: the summary of the Paperwhite 2 hardware, from the SoC to the e-ink panel">
  <img src="docs/images/template.png" width="260" alt="The app template on the Kindle: a counter kept on a server, localStorage and error handling">
</p>

Every Kindle with a touch screen runs Linux and carries a WebKit runtime, Mesquite, that Amazon uses for its Store and browser ([KindleModding](https://kindlemodding.org/wafs-and-mesquite/index.html)). After a jailbreak, that runtime opens your HTML and JavaScript as an app, and a shell script in the library runs as root when tapped. This repository builds apps on that scheme and documents how it works. Everything was tried on one device, a Kindle Paperwhite 2 (i.MX6 SoloLite, one Cortex-A9 core, 256 MiB of RAM) on firmware 5.12.2.2.

## Highlights

- [Inside the Paperwhite 2](docs/paperwhite-2.md) maps the hardware: the i.MX6 SoloLite and the chips on its I2C and SDIO buses, the eMMC layout, the boot chain and the e-ink framebuffer, with the source of every value.
- The root side is POSIX `sh` for the device's BusyBox 1.28 ash, and CI tests it under BusyBox against a fake device tree.
- Cleaner archives every folder before deleting it and changes the registry in one transaction between the archives and the first delete.

## What is inside

Two apps, a template and a smoke test:

| Folder                                                   | What it is                                                                                       |
| -------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| [apps/cleaner](apps/cleaner/README.md)                   | lists the WAFs on the device and removes the ones you choose, archiving each first               |
| [apps/hwinfo](apps/hwinfo/README.md)                     | reads the device's hardware and saves a report                                                   |
| [examples/app-template](examples/app-template/README.md) | the starting point for a new app: each mechanism tried once, with a test server on your computer |
| [examples/hello](examples/hello/README.md)               | the smallest thing that works: a shell script the library runs as a book, to check the jailbreak |

## How it works

A tap on a book in the library runs its shell script as root. The script copies the app into a working copy on the system partition, registers it in the app registry `appreg.db` and asks the app manager `appmgrd` to open it. Mesquite then shows the page full screen. A page that needs root, as Cleaner and HW Info do, sends its commands through the system log to a background process the same script started, and [the threat model](docs/kindle-bridge.md#who-can-send-a-command) says which forged lines that process refuses. [How an app starts](docs/how-an-app-starts.md) and [The Kindle bridge](docs/kindle-bridge.md) take this apart.

```mermaid
flowchart LR
    tap["tap on the book"] --> launcher["launcher script, root"]
    launcher -->|"copy, register"| reg[("appreg.db")]
    launcher -->|"start"| appmgrd["appmgrd"]
    appmgrd --> page["page in Mesquite"]
    launcher -->|"start in the background"| watcher["watcher, root"]
    page -->|"kindle.device.log"| log["/var/log/messages"]
    log -->|"command"| watcher
```

## Quick start

You need a jailbroken Kindle with sh_integration, connected over USB as a disk, see [What you need](docs/first-app.md#what-you-need). With the Kindle connected, from the repository root:

```sh
(cd apps/hwinfo && ./hwinfo_deploy.sh)
```

The script expects the Kindle at `/Volumes/Kindle`, where a Mac mounts it. On Linux, put the mount point in `KINDLE` first, as in `export KINDLE=/media/$USER/Kindle`. Then eject the Kindle and tap the **HW Info** book in the library. The other apps deploy the same way from their own folders, and [Your first app](docs/first-app.md) walks through the template, with its server, step by step.

The tests run on macOS or Linux with `sqlite3` and Python 3, and the shell ones under BusyBox when it is installed. Cleaner's tests take about two minutes:

```sh
apps/cleaner/tests/run.sh
apps/hwinfo/tests/run.sh
python3 -m unittest discover -s examples/app-template/server
```

## Documentation

A guide in seven parts. It assumes you can read shell scripts and JavaScript and are at home on a Linux command line, and needs no experience with e-readers.

1. [Your first app](docs/first-app.md): the template deployed, opened, changed and removed again
2. [How an app starts](docs/how-an-app-starts.md): what runs on a Kindle, the launcher, the registry, `appmgrd` and LIPC
3. [Writing your own app](docs/writing-apps.md): from the template, designing for e-ink, the web engine, touch and gestures, debugging
4. [The Kindle bridge](docs/kindle-bridge.md): the `kindle` objects, the app lifecycle, the way from JavaScript to the shell, who can send a command
5. [What the jailbreak did](docs/jailbreak.md): the WinterBreak2 chain, the payload, why root survives a reboot
6. [Inside the Paperwhite 2](docs/paperwhite-2.md): the SoC and what hangs off it, the eMMC layout, how it boots, the screen buffer
7. [Reference](docs/reference.md): other ways to run code on a Kindle, the glossary, where a claim comes from

## Disclaimer

This project is not affiliated with, endorsed by or sponsored by Amazon. Kindle is a trademark of Amazon.com, Inc.

The code here changes system files on the device. You may lose data, and an app may leave the device in a state you have to repair yourself. Each app's README lists the files it writes and the scriptlet that removes them. Cleaner edits the app registry, and [its README](apps/cleaner/README.md#what-is-protected) lists the guards.

## Credits

This repository builds on the Kindle modding community: [KindleModding](https://kindlemodding.org/) for the jailbreak, the wiki and the scriptlet tooling, [NiLuJe](https://github.com/NiLuJe) for FBInk and KindleTool, [MobileRead](https://wiki.mobileread.com/) for two decades of device documentation, and [KOReader](https://github.com/koreader/koreader) for showing what these devices can do.

The launchers register an app the way [KAnki](https://github.com/crizmo/KAnki) does: the `INSERT` into `appreg.db` follows its `kanki.sh`, which credits Hackerdude of KindleModding with the original.

## License

MIT, see [LICENSE](LICENSE).

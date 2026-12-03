# Hello

The smallest scriptlet, used to check that the jailbreak works. If the device is not jailbroken yet, [KindleModding's guide](https://kindlemodding.org/jailbreaking/) covers that.

Part of [the documentation](../../README.md#documentation). How a shell script becomes a book is explained in [The book is a shell script](../../docs/how-an-app-starts.md#the-book-is-a-shell-script).

`hello_test.sh` is the **Hello Test** book. It prints `HELLO. scriptlet works.` and keeps the text on screen for 4 seconds. Deploy it from the repository root, eject the Kindle and tap the book:

```sh
./deploy_scriptlets.sh examples/hello/hello_test.sh
```

An Application Error dialog may flash after the tap. Dismiss it and wait 5 to 10 seconds.

When the book or the text does not appear, sh_integration is not working, and apps will not start either. Type `;log` in the Kindle search bar first. The jailbreak takes this command over to run MRPI, its package installer, so a message from it on the screen means the jailbreak is in place ([KindleModding](https://kindlemodding.org/kindle-hacking/debug-commands.html)). Then type `;kmclog`, which writes diagnostic logs into `documents/kmc_log/` on the user disk, per [a WinterBreak issue](https://github.com/KindleModding/WinterBreak/issues/65). Logs can carry the device serial number, so strip it before you send them to anyone.

## Output on screen

This scriptlet has no `# DontUseFBInk` in its header, so its output goes to the screen, and the status bar stays half-drawn afterwards, as [Printing on the screen](../../docs/how-an-app-starts.md#printing-on-the-screen) explains. For a one-off check that is fine.

## Removing it

Connect the Kindle over USB, delete `documents/hello_test.sh` and the `documents/hello_test.sdr` folder the library creates next to it, and eject. The book disappears at the next library scan. The scriptlet writes no other files.

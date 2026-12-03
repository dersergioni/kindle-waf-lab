# Inside the Paperwhite 2

Part of the [kindle-waf-lab documentation](../README.md#documentation).

The hardware and firmware of the Paperwhite 2 this repository was built on. Writing an app needs only [Designing for the device](writing-apps.md#designing-for-the-device), and this page is for the curious. In the tables, "measured" means read from this device with the [HW Info](../apps/hwinfo/README.md) app, and anything else names its source.

## Where it sits in the family

Every Kindle with a touch screen runs firmware 5.x and has the WAF runtime, which first appeared on the Kindle Touch ([MobileRead Wiki](https://wiki.mobileread.com/wiki/Kindle_Touch_Hacking)). Lab126 groups the models of one hardware generation into a **platform** with a shared kernel. The Paperwhite 2 is on the Wario platform, together with the Kindle 2014, the Voyage and the Paperwhite 3. The kernel configuration `imx60_wario_defconfig` builds for all four (`BUILD_HOW-TO.txt` in the [GPL archive](https://www.amazon.com/gp/help/customer/display.html?nodeId=200203720) of firmware 5.12.2.2). Its own board codename is Pinot. Firmware 5.12.2.2 is the last one Amazon released for this model, per [the-ebook-reader's list of latest versions](https://blog.the-ebook-reader.com/2023/02/06/list-of-latest-software-version-for-each-kindle/).

## The chip and what hangs off it

```text
                 ┌──────────── i.MX6 SoloLite ────────────┐
LPDDR2 256 MiB ──┤ DDR     Cortex-A9 996 MHz         EPDC ├── E Ink panel
eMMC 2 GB ───────┤ uSDHC   NEON, VFPv3              I2C-0 ├── PMIC MAX77696
Wi-Fi AR6003 ────┤ SDIO                             I2C-1 ├── Cypress touch
micro-USB ───────┤ USB OTG                          UART1 ├── debug console
                 └────────────────────────────────────────┘
```

| Part               | What it is                                                                                                                                                                                 | Source                                                                                                                                                                                                           |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| SoC                | NXP i.MX6 SoloLite: a single Cortex-A9 core of revision r2p10, NEON and VFPv3, two clock rates - 996 and 396 MHz                                                                           | measured                                                                                                                                                                                                         |
| Memory             | 256 MiB LPDDR2                                                                                                                                                                             | size measured; the LPDDR2 type from the [kernel log of another Paperwhite 2](https://gist.github.com/gdamjan/13fc8c75a2f8bb34541da0948739baed)                                                                   |
| Flash              | a 2 GB eMMC: 3,842,048 sectors ≈ 1.83 GiB, maker id 0xFE (Numonyx)                                                                                                                         | measured; other units carry SanDisk ([88proof](http://88proof.com/hardware/kindle-20131009.html)), and 4 GB models exist ([MobileRead Wiki](https://wiki.mobileread.com/wiki/Kindle_Serial_Numbers))             |
| Screen             | 6" E Ink Carta, panel ED060XD4U2, 758×1024, 212 ppi, 16 shades of grey, 85 Hz                                                                                                              | panel and resolution measured; 85 Hz from the kernel sources; Carta, ppi and shades from Amazon's specs ([MobileRead Wiki](https://wiki.mobileread.com/wiki/Kindle_paperwhite_2))                                |
| Display controller | the EPDC inside the SoC, drivers `mxc_epdc_fb` and `mxc_epdc_eink`. The driver reads the waveform, the table of voltages that drives the pixel transitions, from flash on the panel itself | measured                                                                                                                                                                                                         |
| Touch              | a capacitive Cypress TrueTouch (driver `cyttsp4`) on bus I2C-1, address 0x24, `/dev/input/event1`                                                                                          | measured                                                                                                                                                                                                         |
| Power              | PMIC Maxim MAX77696 on bus I2C-0: voltage regulators, the e-ink panel supply, the front light, charging and charge measurement, the power button (`/dev/input/event0`), the clock          | chip and button measured; the set of functions from the kernel drivers in the GPL archive                                                                                                                        |
| Front light        | powered by the PMIC, brightness 0-4095 in the driver                                                                                                                                       | measured                                                                                                                                                                                                         |
| Battery            | about 1400 mAh: the driver fields `battery_lmd_mAH` = 1408 and `battery_mAH` = 1442                                                                                                        | measured                                                                                                                                                                                                         |
| Wi-Fi              | Atheros AR6003 on the SDIO bus, driver `ath6kl_sdio`, 2.4 GHz only, 802.11 b/g/n                                                                                                           | driver measured; the chip from the [kernel log of another Paperwhite 2](https://gist.github.com/gdamjan/13fc8c75a2f8bb34541da0948739baed); the band from the [FCC filing](https://fccid.io/S5Q-0725)             |
| USB                | micro-USB, with disk mode through the USB gadget `g_file_storage`                                                                                                                          | measured                                                                                                                                                                                                         |
| Cover sensor       | a Hall sensor, `wario_hall`                                                                                                                                                                | measured                                                                                                                                                                                                         |
| Console            | UART1 (`ttymxc0`), 115200 baud, 8N1, 1.8 V logic, pads on the board                                                                                                                        | port and speed measured (`/proc/cmdline`); 8N1 and 1.8 V from [88proof](http://88proof.com/hardware/kindle-20131009.html); the pads from [MobileRead](https://www.mobileread.com/forums/showthread.php?t=222229) |

The kernel is built for the whole Wario platform, so on the I2C buses it also registers devices of other models: `zforce2`, `wario_prox`, `max44009_als`, `fsr_keypad` and `drv26xx`. On this device no driver is bound to them. Guess, not verified, from the names: an infrared touch sensor, a proximity sensor, a light sensor, force sensors and a vibration motor of other Wario models.

## The eMMC layout

The flash is a single eMMC chip. Linux sees it as `/dev/mmcblk0`, and the two hardware boot partitions of the eMMC, 2 MiB each, as `mmcblk0boot0` and `mmcblk0boot1`. Sectors are 512 bytes, 2048 to a MiB.

| Area     | Sectors         | Start   | Size     | What is there                                                                                                           |
| -------- | --------------- | ------- | -------- | ----------------------------------------------------------------------------------------------------------------------- |
| raw area | 0-65535         | 0       | 32 MiB   | the kernel at offset 0x41000 (260 KiB), and the kernel of diags, the Lab126 service mode, at 0xE41000 (about 14.25 MiB) |
| p1       | 65536-782335    | 32 MiB  | 350 MiB  | the root `/`, ext3, read-only                                                                                           |
| p2       | 782336-913407   | 382 MiB | 64 MiB   | the diags system, mounted at `/usr/share/nh` in normal mode                                                             |
| p3       | 913408-1044479  | 446 MiB | 64 MiB   | `/var/local`, ext3                                                                                                      |
| p4       | 1044480-3842047 | 510 MiB | 1366 MiB | the user disk, FAT32                                                                                                    |

The partitions and the mount points are measured (`fdisk -l`, `/proc/mounts`). The kernel offsets come from the U-Boot configuration in the GPL archive, and p2 as the diags root from a [boot log of a Paperwhite 2](http://88proof.com/hardware/kindle-20131009.html).

Inside p4 there is a partition table of its own, and the FAT32 starts 8 KiB in. The firmware mounts that FAT at `/mnt/base-us`, and `/mnt/us` is its view through the FUSE driver `fsp`.

## How it boots

1. The boot ROM inside the SoC reads U-Boot from the eMMC boot partition.
2. U-Boot 2009.08 reads the kernel from the raw area at offset 0x41000 and starts it. The mode comes from the `bootmode` variable in idme, the area of flash that holds the settings written at the factory: normal boot, diags, fastboot and others.
3. The Linux 3.0.35 kernel starts its built-in initramfs. Its program `recovery-util` checks the partition table and looks on the user disk for update files `update*.bin`, then `kinit` mounts p1 as the read-only root.
4. The root system starts upstart, the init system of this firmware, and upstart starts X11, the Java framework, Mesquite and the rest of the Lab126 services.

In diags mode U-Boot starts a second kernel with the root on p2, the Lab126 service menu with the hardware tests.

The boot order is described from the U-Boot and kernel sources in the [GPL archive](https://www.amazon.com/gp/help/customer/display.html?nodeId=200203720) and from a [boot log of a Paperwhite 2](http://88proof.com/hardware/kindle-20131009.html). On this device only the kernel version was measured: `3.0.35-lab126`, built in December 2021.

The jailbreak does not need to run during this chain. It wrote its files onto the partitions the chain mounts, and [Why root survives a reboot](jailbreak.md#why-root-survives-a-reboot) lists them.

## The screen buffer

`virtual_size` reports 768×4096 where 758×1024 is visible. The driver aligns the row width to a multiple of 32, so 758 becomes 768 (the `mxc_epdc_fb` sources in the GPL archive). The height 4096 is 4 × 1024, and the whole buffer takes 768 × 4096 bytes, exactly 3 MiB, which is what the kernel parameter `video=mxcepdcfb:E60,bpp=8,x_mem=3M` asks for at 8 bits per pixel.

## How these values were taken

HW Info's launcher runs `apps/hwinfo/app/collect.ash` as root, mostly reading `/proc` and `/sys`, and the page saves the report to `documents/hwinfo/`.

> [!NOTE]
> `/proc/cpuinfo` on a Kindle prints the full serial number and board id. The serial number is enough to compute the device's default root password ([KindleTool](https://github.com/NiLuJe/KindleTool#usage), `kindletool info <serialno>`), so HW Info drops those two lines from its report. Do the same before sharing one.

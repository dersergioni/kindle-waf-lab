#!/bin/sh
# Collects hardware facts into a text report and turns the report into data.js for the page.
# Usage: sh collect.ash <report.txt> <data.js>
# Reads only. The serial number and board id are cut to their model prefixes.

REPORT="$1"
DATA="$2"

# "== Name" starts a page tab, "### command" starts the output of one command
section() { echo "== $1"; }

# The command runs in its own sh, so it may contain pipes and loops.
# Errors go into the report too: a failed command is visible next to its header
run() {
    echo "### $1"
    sh -c "$1" 2>&1
    echo
}

{
    section "System"
    run 'date'
    run 'cat /etc/prettyversion.txt'
    run 'uname -a'
    run 'cat /proc/cmdline'
    # /proc/cpuinfo on the Kindle prints the full serial number and board id
    run 'grep -v -E "^(Serial|BoardId)" /proc/cpuinfo'
    run 'cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_available_frequencies'
    run 'head -3 /proc/meminfo'
    # model prefixes only: the full serial number identifies the device
    run 'cut -c1-4 /proc/usid'
    run 'cut -c1-3 /proc/board_id'

    section "Storage"
    run 'cat /sys/block/mmcblk0/device/name /sys/block/mmcblk0/device/manfid /sys/block/mmcblk0/device/type'
    run 'cat /sys/block/mmcblk0/size /sys/block/mmcblk0boot0/size'
    run 'cat /proc/partitions'
    run 'fdisk -l /dev/mmcblk0'
    run 'cat /proc/mounts'
    run 'df -k'

    section "Screen"
    run 'cat /sys/class/graphics/fb0/modes /sys/class/graphics/fb0/mode /sys/class/graphics/fb0/rotate'
    run 'cat /sys/class/graphics/fb0/virtual_size /sys/class/graphics/fb0/bits_per_pixel /sys/class/graphics/fb0/stride'
    run 'cat /proc/eink/waveform/version /proc/eink/waveform/human_version /proc/eink/waveform/source'
    run 'cat /proc/eink/waveform/info'

    section "Power"
    run 'cat /sys/class/backlight/max77696-bl/max_brightness /sys/class/backlight/max77696-bl/brightness'
    run 'lipc-get-prop com.lab126.powerd flIntensity'
    # shellcheck disable=SC2016  # the command text is passed to the device shell, not expanded here
    run 'cd /sys/devices/system/wario_battery/wario_battery0 && for f in battery_capacity battery_voltage battery_mAH battery_lmd_mAH; do echo "$f: $(cat $f)"; done'
    run 'cat /sys/devices/system/wario_hall/wario_hall0/hall_enable'

    section "Buses"
    run 'cat /proc/bus/input/devices'
    # A device with a bound driver has a driver link. The kernel also registers chips of other models of the platform
    # shellcheck disable=SC2016  # the command text is passed to the device shell, not expanded here
    run 'for d in /sys/bus/i2c/devices/[0-9]*; do drv=$(readlink $d/driver); echo "${d##*/}: $(cat $d/name) -> ${drv##*/}"; done'
    run 'lsmod'
    run 'dmesg | grep -v max77696-rtc | grep -iE "Machine|silicon rev|LPDDR2|Memory:|mmc0|mmcblk0|cyttsp|max77696|ath6kl|epdc|eink"'
} > "$REPORT" 2>&1

# An empty report means the write itself failed, most likely no space on the 64 MiB /var/local.
# Stopping here leaves data.js without REPORT_OK, which is what the launcher checks, so it
# stops instead of opening an app with a blank summary
[ -s "$REPORT" ] || exit 1

# data.js: one string per report line. Tabs become spaces, other control characters go,
# backslashes and quotes are escaped. Apart from that, the lines reach the page unchanged
{
    echo "// Written by collect.ash on the Kindle: the report, one string per line."
    echo "var REPORT = ["
    tr '\t' ' ' < "$REPORT" | tr -d '\000-\010\013-\037' | sed 's/\\/\\\\/g; s/"/\\"/g; s/^/"/; s/$/",/'
    echo "null];"
    echo "var REPORT_OK = 1;"
} > "$DATA"

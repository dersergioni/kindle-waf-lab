// The HW Info page: draws the report from data.js as a summary and tabs, and asks the watcher to
// save it through the system log (docs/kindle-bridge.md). ES5 only, as on every page here.

function $(id) { return document.getElementById(id); }

function setStatus(text) {
  $("status").textContent = text;
  fitView();
}

// The fixed bar covers the top of the page: the content starts right below it.
// A long status line wraps and makes the bar taller, so every status change fits the view again
function fitView() { $("view").style.marginTop = ($("bar").offsetHeight + 8) + "px"; }

// Taps, as in examples/app-template/app/app.js, which explains them
var TAP_MOVE = 30;
var TAP_TIME = 600;
var tapStart = null;

function onTap(el, fn) { el.tapHandler = fn; }

// the element under the finger that has a tap handler, or null
function tapTarget(el) {
  while (el && el !== document) {
    if (el.tapHandler) return el;
    el = el.parentNode;
  }
  return null;
}

document.addEventListener("mousedown", function (e) {
  var el = tapTarget(e.target);
  tapStart = el ? { el: el, x: e.clientX, y: e.clientY, t: new Date().getTime() } : null;
}, true);

document.addEventListener("mouseup", function (e) {
  var s = tapStart;
  tapStart = null;
  if (!s || s.el.disabled) return;
  var dx = e.clientX - s.x;
  var dy = e.clientY - s.y;
  var near = dx * dx + dy * dy < TAP_MOVE * TAP_MOVE;
  if (new Date().getTime() - s.t < TAP_TIME && (tapTarget(e.target) === s.el || near)) s.el.tapHandler(e);
}, true);

document.addEventListener("click", function (e) {
  if (tapTarget(e.target)) {
    e.stopPropagation();
    e.preventDefault();
  }
}, true);

function label(button, text) {
  button.replaceChild(document.createTextNode(text), button.firstChild);
}

// ---------- The report ----------

// data.js holds the report as REPORT, one string per line. "== Name" starts a tab,
// "### command" starts the output of one command, and the lines after it are that output
function parse(lines) {
  var sections = [];
  var section = null;
  var command = null;
  var i, j;
  for (i = 0; i < lines.length; i++) {
    var line = lines[i];
    if (line === null) continue;
    if (line.indexOf("== ") === 0) {
      section = { name: line.substring(3), commands: [] };
      sections.push(section);
      command = null;
    } else if (line.indexOf("### ") === 0 && section) {
      command = { text: line.substring(4), lines: [] };
      section.commands.push(command);
    } else if (command) {
      command.lines.push(line);
    }
  }
  // every command in the report ends with an empty separator line
  for (i = 0; i < sections.length; i++) {
    for (j = 0; j < sections[i].commands.length; j++) {
      var output = sections[i].commands[j].lines;
      while (output.length && output[output.length - 1] === "") output.pop();
    }
  }
  return sections;
}

var SECTIONS = parse(typeof REPORT === "undefined" ? [] : REPORT);

// A failed command leaves an error message instead of data: such lines are skipped in the summary
var ERROR_LINE = /can't open|No such file|not found|Segmentation fault|Permission denied|Invalid argument/i;

// The output of one command, read by position: a `cat a b c` prints one line per file,
// and a file that is missing prints an error instead. Such a line becomes an empty slot,
// so the values that follow it keep their places
function slots(fragment) {
  var lines = raw(fragment);
  var kept = [];
  for (var i = 0; i < lines.length; i++) kept.push(ERROR_LINE.test(lines[i]) ? "" : lines[i]);
  return kept;
}

// Use a slot only if it has the expected shape: an unknown error text or a missing line would
// otherwise put a wrong value into the summary
function num(s) { return /^[0-9]+$/.test(s || "") ? s : ""; }
function token(s) { return /^[A-Za-z0-9_.,-]+$/.test(s || "") ? s : ""; }
function hex(s) { return /^(0x)?[0-9a-fA-F]+$/.test(s || "") ? s : ""; }

// The output lines of the first command whose text contains the fragment, errors dropped
function out(fragment) {
  var lines = raw(fragment);
  var kept = [];
  for (var i = 0; i < lines.length; i++) {
    if (!ERROR_LINE.test(lines[i])) kept.push(lines[i]);
  }
  return kept;
}

// Every line of that command, errors included
function raw(fragment) {
  for (var i = 0; i < SECTIONS.length; i++) {
    for (var j = 0; j < SECTIONS[i].commands.length; j++) {
      var c = SECTIONS[i].commands[j];
      if (c.text.indexOf(fragment) >= 0) return c.lines;
    }
  }
  return [];
}

// The value of a "name: value" line, as in /proc/cpuinfo and /proc/meminfo
function field(lines, name) {
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^([^:]+):\s*(.*)$/);
    if (m && m[1].replace(/\s+$/, "") === name) return m[2].replace(/\s+$/, "");
  }
  return "";
}

function mib(kib) { return Math.round(kib / 1024) + " MiB"; }

// ---------- Summary ----------

// Model code in characters 3-4 of the serial number: the Paperwhite 2 codes from fbink_device_id.c
// in FBInk and kindle_tool.h in KindleTool
var PAPERWHITE2_CODES = ["D4", "5A", "D5", "D6", "D7", "D8", "F2", "17", "60", "F4", "F9", "62", "61", "5F"];

// Board id prefixes of the Paperwhite 2 board Pinot, from include/boardid.h in Amazon's kernel source
var BOARDS = { "027": "PINOT_WFO", "02A": "PINOT", "02E": "PINOT_WFO_2GB", "02F": "PINOT_2GB" };

// "CPU part" of /proc/cpuinfo: ARM core numbers, from the ARM technical reference manuals
var CORES = { "0xc05": "Cortex-A5", "0xc07": "Cortex-A7", "0xc08": "Cortex-A8", "0xc09": "Cortex-A9",
  "0xd03": "Cortex-A53", "0xd04": "Cortex-A35", "0xd05": "Cortex-A55" };

// eMMC manufacturer ids, the CID_MANFID_* constants in drivers/mmc/core/card.h of the Linux kernel
var MAKERS = { "2": "SanDisk", "11": "Toshiba", "13": "Micron", "15": "Samsung", "45": "SanDisk",
  "70": "Kingston", "90": "SK Hynix", "fe": "Numonyx (Micron)" };

// "stored" and "built-in" in /proc/eink/waveform/source: where the display driver got the waveform
var WAVEFORM_SOURCE = { "stored": "from the panel flash", "built-in": "built into the kernel" };

function deviceRows(add) {
  var serial = out("/proc/usid")[0] || "";
  if (serial) {
    var known = false;
    for (var i = 0; i < PAPERWHITE2_CODES.length; i++) {
      if (serial.substring(2, 4) === PAPERWHITE2_CODES[i]) known = true;
    }
    add("Device", (known ? "Kindle Paperwhite 2, " : "") + "serial starts with " + serial);
  }
  var board = out("/proc/board_id")[0] || "";
  if (board) add("Board", board + (BOARDS[board] ? " = " + BOARDS[board] : ""));
  // the file ends with an unfilled template, "(~~otaVersion~~)" on 5.12.2.2
  add("Firmware", (out("prettyversion")[0] || "").replace(/\s*\(~~.*~~\)$/, ""));
  var uname = out("uname")[0] || "";
  add("Kernel", uname.replace(/^Linux \S+ /, "").replace(/ GNU\/Linux$/, ""));
}

function cpuRows(add) {
  var cpu = out("/proc/cpuinfo");
  add("SoC", field(cpu, "Hardware"));
  var part = field(cpu, "CPU part");
  if (part) {
    var text = CORES[part] || "core " + part;
    var variant = field(cpu, "CPU variant");
    var revision = field(cpu, "CPU revision");
    // r<variant>p<revision>: the ARM notation for the core revision
    if (variant && revision) text += " r" + parseInt(variant, 16) + "p" + revision;
    var cores = 0;
    for (var i = 0; i < cpu.length; i++) {
      if (/^processor\s*:/.test(cpu[i])) cores++;
    }
    text += ", " + (cores || 1) + (cores > 1 ? " cores" : " core");
    var features = " " + field(cpu, "Features") + " ";
    if (features.indexOf(" neon ") >= 0) text += ", NEON";
    if (features.indexOf(" vfpv4 ") >= 0) text += ", VFPv4";
    else if (features.indexOf(" vfpv3 ") >= 0) text += ", VFPv3";
    add("CPU", text);
  }
  var freqs = (out("scaling_available_frequencies")[0] || "").split(/\s+/);
  var mhz = [];
  for (var j = 0; j < freqs.length; j++) {
    if (/^\d+$/.test(freqs[j])) mhz.push(Math.round(freqs[j] / 1000));
  }
  if (mhz.length) add("Clock", mhz.join(", ") + " MHz");
  var mem = out("/proc/meminfo");
  var total = parseInt(field(mem, "MemTotal"), 10);
  var free = parseInt(field(mem, "MemFree"), 10);
  if (total) add("RAM", (total / 1024).toFixed(1) + " MiB for Linux" + (free ? ", " + (free / 1024).toFixed(1) + " MiB free at launch" : ""));
}

function storageRows(add) {
  var dev = slots("/sys/block/mmcblk0/device/name");
  var chip = token(dev[0]);
  var manfid = hex(dev[1]);
  if (chip && manfid) {
    var maker = MAKERS[parseInt(manfid, 16).toString(16)];
    // both files of that cat, or neither: with one line missing the boot partition size
    // would take the first place and be printed as the size of the disk
    var size = slots("/sys/block/mmcblk0/size");
    var text = chip + " by " + (maker || "maker " + manfid);
    if (size.length > 1 && num(size[0]) && num(size[1])) {
      text += ", " + (size[0] * 512 / 1073741824).toFixed(2) + " GiB";
      text += ", boot partitions of " + size[1] * 512 / 1048576 + " MiB";
    }
    add("Flash", text);
  }

  // partitions with sizes and mount points. The root is mounted as /dev/root
  var root = ((out("/proc/cmdline")[0] || "").match(/root=\/dev\/(\S+)/) || [])[1];
  var mounts = out("/proc/mounts");
  var parts = out("/proc/partitions");
  var list = [];
  for (var i = 0; i < parts.length; i++) {
    var p = parts[i].match(/\s(\d+)\s+(mmcblk0p\d+)$/);
    if (!p) continue;
    var where = "";
    for (var j = 0; j < mounts.length; j++) {
      var m = mounts[j].split(" ");
      if (m[1] && m[1].indexOf("/chroot") === 0) continue;
      if (m[0] === "/dev/" + p[2] || (p[2] === root && m[0] === "/dev/root")) {
        where = " at " + m[1] + " (" + m[2] + ", " + m[3].split(",")[0] + ")";
        break;
      }
    }
    list.push(p[2].replace("mmcblk0", "") + " " + mib(p[1]) + where);
  }
  if (list.length) add("Partitions", list.join("; "));

  // free space on the user disk and on the system partition with the apps
  var df = out("df -k");
  var disks = [];
  for (var k = 0; k < df.length; k++) {
    var d = df[k].split(/\s+/);
    if (d[5] === "/mnt/us" || d[5] === "/var/local") disks.push(d[5] + " " + mib(d[3]) + " free of " + mib(d[1]));
  }
  if (disks.length) add("Free space", disks.join("; "));
}

function screenRows(add) {
  var modes = slots("/sys/class/graphics/fb0/modes");
  var visible = ((modes[0] || "").match(/(\d+)x(\d+)/) || []);
  var buffer = slots("/sys/class/graphics/fb0/virtual_size");
  if (visible[0]) {
    var text = visible[1] + "×" + visible[2] + " visible";
    var vsize = /^[0-9]+,[0-9]+$/.test(buffer[0] || "") ? buffer[0] : "";
    if (vsize && num(buffer[1])) text += ", buffer " + vsize.replace(",", "×") + " at " + buffer[1] + " bits per pixel";
    add("Screen", text);
  }
  var wf = slots("/proc/eink/waveform/version");
  if (token(wf[1]) && wf[1].indexOf("_") > 0) {
    var tokens = wf[1].split("_");
    for (var i = 0; i < tokens.length; i++) {
      if (/^ED\d/.test(tokens[i])) add("Panel", tokens[i]);
    }
    add("Waveform", wf[1] + (wf[2] ? ", " + (WAVEFORM_SOURCE[wf[2]] || wf[2]) : ""));
  }
}

function powerRows(add) {
  var light = slots("max77696-bl");
  var slider = num(out("flIntensity")[0]);
  if (num(light[0]) && num(light[1])) add("Front light", light[1] + " of " + light[0] + (slider ? ", slider " + slider : ""));
  var bat = out("wario_battery");
  var capacity = field(bat, "battery_capacity");
  var voltage = field(bat, "battery_voltage");
  if (capacity) {
    add("Battery", capacity + " %, " + voltage + " mV; battery_mAH " + field(bat, "battery_mAH") +
      ", battery_lmd_mAH " + field(bat, "battery_lmd_mAH"));
  }
  var hall = out("hall_enable")[0];
  if (hall) add("Cover sensor", hall === "1" ? "enabled" : "disabled");
}

function busRows(add) {
  // /proc/bus/input/devices: N: Name="…" and H: Handlers=… eventN of the same device
  var input = out("/proc/bus/input/devices");
  var devices = [];
  var name = "";
  for (var i = 0; i < input.length; i++) {
    var n = input[i].match(/^N: Name="(.*)"/);
    if (n) name = n[1];
    var h = input[i].match(/^H: Handlers=.*\b(event\d+)/);
    if (h) devices.push(h[1] + " " + name);
  }
  if (devices.length) add("Input", devices.join("; "));

  // "0-003c: max77696 -> max77696": bus 0, address 0x3c, the name, then the driver or nothing
  var i2c = out("/sys/bus/i2c/devices");
  var bound = [];
  var unbound = [];
  for (var j = 0; j < i2c.length; j++) {
    var m = i2c[j].match(/^(\d+-[0-9a-f]+): (\S+) ->\s*(\S*)$/);
    if (!m) continue;
    if (m[3]) bound.push(m[2] + " at " + m[1]);
    else unbound.push(m[2]);
  }
  if (bound.length) add("I2C with a driver", bound.join("; "));
  if (unbound.length) add("I2C without a driver", unbound.join(", "));

  var lsmod = out("lsmod");
  var modules = [];
  for (var k = 1; k < lsmod.length; k++) {
    var mod = lsmod[k].split(/\s+/)[0];
    if (mod) modules.push(mod);
  }
  if (modules.length) add("Kernel modules", modules.join(", "));
}

function summary() {
  var rows = [];
  function add(key, value) { if (value) rows.push([key, value]); }
  deviceRows(add);
  cpuRows(add);
  storageRows(add);
  screenRows(add);
  powerRows(add);
  busRows(add);
  return rows;
}

// ---------- Drawing ----------

function text(tag, value, className) {
  var el = document.createElement(tag);
  if (className) el.className = className;
  el.appendChild(document.createTextNode(value));
  return el;
}

function drawSummary(view) {
  var rows = summary();
  if (!rows.length) {
    view.appendChild(text("p", "No data for the summary: see the other tabs."));
    return;
  }
  var table = document.createElement("table");
  var body = document.createElement("tbody");
  for (var i = 0; i < rows.length; i++) {
    var tr = document.createElement("tr");
    tr.appendChild(text("td", rows[i][0], "key"));
    tr.appendChild(text("td", rows[i][1]));
    body.appendChild(tr);
  }
  table.appendChild(body);
  view.appendChild(table);
}

function drawSection(view, section) {
  for (var i = 0; i < section.commands.length; i++) {
    var c = section.commands[i];
    view.appendChild(text("h2", "$ " + c.text));
    view.appendChild(text("pre", c.lines.length ? c.lines.join("\n") : "(no output)"));
  }
}

var tabs = [];

function openTab(index) {
  var view = $("view");
  view.innerHTML = "";
  if (index === 0) drawSummary(view);
  else drawSection(view, SECTIONS[index - 1]);
  for (var i = 0; i < tabs.length; i++) tabs[i].className = i === index ? "on" : "";
  window.scrollTo(0, 0);
}

function tabButton(index, title) {
  var b = text("button", title);
  onTap(b, function () { openTab(index); });
  tabs.push(b);
  $("tabs").appendChild(b);
}

tabButton(0, "Summary");
for (var s = 0; s < SECTIONS.length; s++) tabButton(s + 1, SECTIONS[s].name);
openTab(0);

if (typeof REPORT_OK === "undefined") setStatus("data.js not loaded to the end: the report is incomplete");
else setStatus("Collected " + (out("date")[0] || "at launch") + ".");

// ---------- Paging ----------

// One screen minus two lines of overlap, so the eye finds its place after the flip
function page(direction) {
  var step = window.innerHeight - $("bar").offsetHeight - 40;
  window.scrollBy(0, direction * Math.max(step, 100));
}

onTap($("up"), function () { page(-1); });
onTap($("down"), function () { page(1); });

// A swipe in a desktop browser: a mostly vertical drag of at least SWIPE_MIN px flips a screen.
// On the Kindle swipes arrive through kindle.gestures below
var SWIPE_MIN = 80;
var press = null;

// Input trace: a tap on the status line switches it on and off. With it on, every touch
// shows which events reached the page, so a swipe that does nothing can be explained.
// The counts start at the finger going down and are shown half a second after it goes up:
// the click of a tap and the scroll of a page flip arrive after mouseup and belong to the same touch
var tracing = false;
var counts = {};
var TRACE_DELAY = 500;

function count(e) {
  if (tracing) counts[e.type] = (counts[e.type] || 0) + 1;
}

var TRACED = ["mousedown", "mousemove", "mouseup", "touchstart", "touchmove", "touchend", "click"];
for (var t = 0; t < TRACED.length; t++) document.addEventListener(TRACED[t], count, true);
window.addEventListener("scroll", count, false);

document.addEventListener("mousedown", function (e) {
  press = { x: e.clientX, y: e.clientY };
  counts = { mousedown: 1 };
}, true);

function showTrace(dy, swipe) {
  // switched off in the meantime
  if (!tracing) return;
  var parts = [];
  for (var name in counts) parts.push(name + " " + counts[name]);
  setStatus("trace: " + parts.join(", ") + "; finger moved " + (dy > 0 ? "up " : dy < 0 ? "down " : "") + Math.abs(dy) + " px" + (swipe ? ", page flip" : ""));
}

document.addEventListener("mouseup", function (e) {
  if (!press) return;
  var dx = press.x - e.clientX;
  var dy = press.y - e.clientY;
  press = null;
  var swipe = Math.abs(dy) >= SWIPE_MIN && Math.abs(dy) > Math.abs(dx);
  if (tracing) setTimeout(function () { showTrace(dy, swipe); }, TRACE_DELAY);
  if (swipe) {
    page(dy > 0 ? 1 : -1);
  }
}, true);

// With the kindle:gestures block of config.xml a swipe on the Kindle reaches the page only as
// kindle.gestures.onswipe, with no mouse events, so the mouse handlers above page only in a
// desktop browser. "up" is a finger moving up, which shows the next screen
if (window.kindle && kindle.gestures) {
  kindle.gestures.onswipe = function (direction) {
    if (tracing) setStatus("trace: gesture swipe " + direction + (direction === "up" || direction === "down" ? ", page flip" : ""));
    if (direction === "up") page(1);
    else if (direction === "down") page(-1);
  };
}

onTap($("status"), function () {
  tracing = !tracing;
  counts = {};
  // the touch that switches the trace is not traced itself
  press = null;
  setStatus(tracing ? "trace on: swipe or tap, the events appear here" : "trace off");
});

// ---------- Bridge to the watcher ----------

// The command goes to the system log, the watcher started by the launcher runs it
function send(command, quiet) {
  if (!window.kindle || !kindle.device || !kindle.device.log) {
    if (!quiet) setStatus("no kindle.device.log: nothing to send the command with");
    return false;
  }
  kindle.device.log("wafjs", "HWINFO:" + command, "info");
  return true;
}

function session() { return typeof SESSION === "undefined" ? "" : SESSION; }

// A sign of life for the watcher, see "From JavaScript to the shell" in docs/kindle-bridge.md
function ping() {
  if (session()) send("ping:app:" + new Date().getTime() + ":" + session(), true);
}

var waiting = null;

// The watcher writes its answer as the file done/<key>.js, which calls this function
function HWINFO_DONE(key, result) {
  if (!waiting || waiting.key !== key) return;
  var w = waiting;
  waiting = null;
  if (result.indexOf("ok") === 0) w.done(result.replace(/^ok:?\s*/, ""));
  else w.fail(result.replace(/^err:\s*/, ""));
}

// Polling runs on a timer, not on script load events: on this WebKit
// onload and onerror for file:// may not fire, and then the wait would hang
function poll(key, tries) {
  if (!waiting || waiting.key !== key) return;
  if (tries <= 0) {
    var w = waiting;
    waiting = null;
    w.fail("no reply from watcher, see documents/hwinfo/watcher.log");
    return;
  }
  var s = document.createElement("script");
  s.src = "done/" + key + ".js";
  document.body.appendChild(s);
  setTimeout(function () {
    if (s.parentNode) s.parentNode.removeChild(s);
    poll(key, tries - 1);
  }, 2000);
}

function saveDone() {
  $("save").disabled = false;
  label($("save"), "Save to file");
}

onTap($("save"), function () {
  // a save is in flight: extra taps on the slow screen must not send duplicates
  if (waiting) return;
  if (!session()) {
    setStatus("no session tag: open the HW Info book again");
    return;
  }
  // the nonce, the device clock in milliseconds, makes the command run once; a retry gets a new one
  var nonce = "" + new Date().getTime();
  if (!send("save:report:" + nonce + ":" + session())) return;
  $("save").disabled = true;
  label($("save"), "Saving...");
  setStatus("sent, waiting for watcher");
  waiting = {
    key: "report." + nonce,
    done: function (path) { saveDone(); setStatus("saved to " + path); },
    fail: function (reason) { saveDone(); setStatus("not saved: " + reason); }
  };
  poll(waiting.key, 30);
});

// The home screen, as in examples/app-template/app/app.js
onTap($("home"), function () {
  try {
    if (window.kindle && kindle.messaging && kindle.messaging.sendStringMessage) {
      kindle.messaging.sendStringMessage("com.lab126.appmgrd", "start", "app://com.lab126.booklet.home");
      return;
    }
  } catch (e) {}
  setStatus("exit failed: no kindle.messaging");
});

ping();
setInterval(ping, 20000);

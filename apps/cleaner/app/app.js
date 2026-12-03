// The Cleaner page: draws the list from data.js and sends delete commands to the watcher through
// the system log (docs/kindle-bridge.md). ES5 only, as on every page here.

function $(id) { return document.getElementById(id); }

function setStatus(text) {
  $("status").textContent = text;
  fitList();
}

// The fixed bar covers the top of the page: the list starts right below it.
// A long status line wraps and makes the bar taller, so every status change fits the list again
function fitList() { $("list").style.marginTop = ($("bar").offsetHeight + 8) + "px"; }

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

var waiting = {};

// The watcher writes its answer as the file done/<key>.js, which calls this function.
function CLEANER_DONE(key, result) {
  var w = waiting[key];
  if (!w) return;
  delete waiting[key];
  // after "ok:" the watcher may add what was left in place
  if (result.indexOf("ok") === 0) w.done(result.replace(/^ok:?\s*/, ""));
  else w.fail(result.replace(/^err:\s*/, ""));
}

// Polling runs on a timer, not on script load events: on this WebKit
// onload and onerror for file:// may not fire, and then the wait would hang
function poll(key, tries) {
  if (!waiting[key]) return;
  if (tries <= 0) {
    var w = waiting[key];
    delete waiting[key];
    w.fail("no reply from watcher, see documents/cleaner/watcher.log");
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

// The command goes to the system log, the watcher started by the launcher runs it
// quiet: the ping runs on a timer, and in a desktop browser its message would wipe the status line every 20 seconds
function send(command, quiet) {
  if (!window.kindle || !kindle.device || !kindle.device.log) {
    if (!quiet) setStatus("no kindle.device.log: nothing to send the command with");
    return false;
  }
  kindle.device.log("wafjs", "CLEANER:" + command, "info");
  return true;
}

function session() { return typeof SESSION === "undefined" ? "" : SESSION; }

// A sign of life for the watcher, see "From JavaScript to the shell" in docs/kindle-bridge.md
function ping() {
  if (session()) send("ping:app:" + new Date().getTime() + ":" + session(), true);
}

function tag(text) {
  var span = document.createElement("span");
  span.className = "tag";
  span.appendChild(document.createTextNode(text));
  return span;
}

function meta(app) {
  var parts = [app.dir || "no folder", app.kb + " KB", app.files + " files"];
  if (app.date) parts.push(app.date);
  if (app.dataDir) parts.push("data " + app.dataKb + " KB");
  if (app.boxDir) parts.push("localStorage " + app.boxKb + " KB");
  if (app.srcDir) parts.push(app.srcDir.replace("/mnt/us/", "") + " " + app.srcKb + " KB");
  var p = document.createElement("div");
  p.className = "meta listing";
  p.appendChild(document.createTextNode(parts.join(" · ")));
  return p;
}

function label(button, text) {
  button.replaceChild(document.createTextNode(text), button.firstChild);
}

var DONE_TEXT = {
  remove: "removed: app, data and the folder in documents",
  reinstall: "app and data removed, tap its book to install it again",
  rmdir: "folder deleted"
};

// A list row: the buttons of one app work as a single unit.
// While a command is in flight, the other buttons of the row are disabled, and after the app is deleted they are gone
function makeRow(app, li) {
  var row = { app: app, li: li, buttons: [] };
  row.actions = document.createElement("div");
  row.actions.className = "actions";
  row.note = document.createElement("div");
  row.note.className = "meta note";
  return row;
}

function say(row, text) {
  row.note.innerHTML = "";
  row.note.appendChild(document.createTextNode(text));
  setStatus(row.app.id + ": " + text);
}

function lock(row, locked) {
  for (var i = 0; i < row.buttons.length; i++) {
    if (!row.buttons[i].busy) row.buttons[i].el.disabled = locked;
  }
}

// Action button: the first tap arms it, the second sends the command to the watcher.
// action - remove (the app with its data and its folder in documents/), reinstall (the same, but the
// folder in documents/ stays), rmdir (a standalone folder)
function actionButton(row, title, action) {
  var app = row.app;
  var btn = { action: action, armed: false, armedAt: 0, busy: false, timer: null };
  var b = document.createElement("button");
  b.appendChild(document.createTextNode(title));
  btn.el = b;

  btn.disarm = function () {
    btn.armed = false;
    btn.busy = false;
    if (btn.timer) clearTimeout(btn.timer);
    label(b, title);
  };

  onTap(b, function () {
    // the command has already been sent: extra taps on the slow screen must not send duplicates.
    // A disabled button is checked here too, so that its tap cannot reset a neighbour
    if (btn.busy || b.disabled) return;
    // the first tap only arms the button: on e-ink this is more reliable than a modal dialog.
    // Only one button in a row can be armed
    if (!btn.armed) {
      for (var i = 0; i < row.buttons.length; i++) {
        if (row.buttons[i] !== btn && row.buttons[i].armed) row.buttons[i].disarm();
      }
      btn.armed = true;
      btn.armedAt = new Date().getTime();
      label(b, "Sure?");
      btn.timer = setTimeout(btn.disarm, 10000);
      return;
    }
    // the confirmation counts only after the screen has had time to redraw
    if (new Date().getTime() - btn.armedAt < 700) return;
    if (btn.timer) clearTimeout(btn.timer);
    btn.armed = false;

    if (!session()) {
      btn.disarm();
      say(row, "no session tag: open the Cleaner book again");
      return;
    }

    btn.busy = true;
    lock(row, true);
    label(b, "working...");

    // the nonce, the device clock in milliseconds, makes the command run once; a retry gets a new one
    var nonce = "" + new Date().getTime();
    var key = app.id + "." + nonce;
    // the note comes after the send, so a send that failed leaves no row saying it succeeded
    if (!send(action + ":" + app.id + ":" + nonce + ":" + session())) {
      btn.disarm();
      lock(row, false);
      return;
    }
    say(row, "sent, waiting for watcher");
    waiting[key] = {
      done: function (extra) {
        btn.busy = false;
        var text = DONE_TEXT[action];
        // The row keeps no buttons: they would act on files that are gone. After remove the row
        // is struck through. After reinstall it stays as it is, because the book installs the app again
        if (action !== "reinstall") row.li.className = "gone";
        if (row.actions.parentNode) row.actions.parentNode.removeChild(row.actions);
        row.buttons = [];
        // remove with no folder in documents/, or one it had to keep: the full text would be untrue.
        // What was kept is in extra
        if (action === "remove" && (extra || !app.srcDir)) text = "app and data removed";
        say(row, extra ? text + ". " + extra : text);
      },
      fail: function (reason) {
        btn.disarm();
        lock(row, false);
        say(row, reason);
      }
    };
    poll(key, 30);
  });

  row.buttons.push(btn);
  row.actions.appendChild(b);
}

var showSystem = false;
var ownCount = 0;
var systemCount = 0;

// The rows are built once and the list's class hides the system ones, so a row keeps what a
// command left in it when the system rows are shown or hidden
function render(apps) {
  var ul = $("list");
  for (var i = 0; i < apps.length; i++) {
    var app = apps[i];
    if (!app) continue;
    if (app.system) systemCount++;
    else ownCount++;

    var li = document.createElement("li");
    if (app.system) li.className = "sys";
    var head = document.createElement("div");
    head.className = "id";
    head.appendChild(document.createTextNode(app.id));
    if (app.system) head.appendChild(tag("system"));
    if (app.self) head.appendChild(tag("this is Cleaner"));
    if (app.data) head.appendChild(tag("app data"));
    else if (app.orphan) head.appendChild(tag("unregistered"));
    li.appendChild(head);
    li.appendChild(meta(app));

    if (!app.system && !app.self) {
      var row = makeRow(app, li);
      if (app.orphan) {
        // a standalone folder: either a leftover of an app or its data
        actionButton(row, app.data ? "delete data" : "delete folder", "rmdir");
      } else {
        actionButton(row, "remove", "remove");
        // reinstall needs the book: without a folder in documents/ there is nothing to install from
        if (app.srcDir) actionButton(row, "reinstall", "reinstall");
      }
      li.appendChild(row.actions);
      li.appendChild(row.note);
    }
    ul.appendChild(li);
  }
  if (ownCount === 0) {
    var empty = document.createElement("li");
    var scanned = typeof SCAN_OK !== "undefined" && !SCAN_ERROR;
    var text = systemCount > 0
      ? "Only your own apps are shown, and there are none. System apps hidden: " + systemCount + "."
      : scanned
        ? "Nothing found: /var/local/mesquite has no apps."
        : "No list to show, see the status line above.";
    // the note about hidden system apps goes when they are shown
    if (systemCount > 0) empty.className = "empty";
    empty.appendChild(document.createTextNode(text));
    ul.appendChild(empty);
  }
}

function draw() {
  $("list").className = showSystem ? "all" : "own";
  var count = showSystem ? ownCount + systemCount : ownCount;
  label($("system"), showSystem ? "Hide system" : "Show system (" + systemCount + ")");
  if (typeof SCAN_OK === "undefined") {
    setStatus("data.js not loaded: the list is incomplete or corrupted");
  } else if (SCAN_ERROR) {
    setStatus("could not build the list: " + SCAN_ERROR);
  } else {
    setStatus(count + " apps in the list. Only what can be deleted has a delete button.");
  }
}

onTap($("system"), function () {
  showSystem = !showSystem;
  draw();
});

render(typeof APPS === "undefined" ? [] : APPS);
draw();
ping();
setInterval(ping, 20000);

onTap($("reload"), function () { window.location.reload(); });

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

document.addEventListener("mousedown", function (e) {
  press = { x: e.clientX, y: e.clientY };
}, true);

document.addEventListener("mouseup", function (e) {
  if (!press) return;
  var dx = press.x - e.clientX;
  var dy = press.y - e.clientY;
  press = null;
  if (Math.abs(dy) >= SWIPE_MIN && Math.abs(dy) > Math.abs(dx)) {
    page(dy > 0 ? 1 : -1);
  }
}, true);

// With the kindle:gestures block of config.xml a swipe on the Kindle reaches the page only as
// kindle.gestures.onswipe, with no mouse events, so the mouse handlers above page only in a
// desktop browser. "up" is a finger moving up, which shows the next screen
if (window.kindle && kindle.gestures) {
  kindle.gestures.onswipe = function (direction) {
    if (direction === "up") page(1);
    else if (direction === "down") page(-1);
  };
}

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

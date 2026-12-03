// The app template logic. Each block of the page tries one mechanism, and the content itself means nothing.
// ES5 only: Mesquite has no let and const, arrow functions, classes,
// template strings, promises or fetch. Hence var, function and XMLHttpRequest.
// The test server's address comes from config.js, which is loaded before this file.

function $(id) { return document.getElementById(id); }

// Everything the app wants to say goes to the status line: there is no console on the Kindle.
// textContent, not innerHTML: an error text is never parsed as HTML
function setStatus(text) { $("status").textContent = text; }

// Taps. Without the kindle:gestures block the engine sends no click for some taps on the
// Paperwhite 2, 13 of 100 in one test, while mousedown and mouseup always arrive.
// The block fixes that on the Kindle, and this helper keeps buttons working without it and in a
// desktop browser: a tap is the finger going down on an element and coming up on it or less than
// TAP_MOVE px away, within TAP_TIME ms. The engine's own click on such an element is dropped, so
// a handler never runs twice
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

// An API request. There is no fetch, so XMLHttpRequest, always asynchronous (the third argument of open).
// cb(err, data): err is an error string or null, data is the parsed JSON.
// Status 0 means there was no response at all: the server is unreachable, the network is off,
// or a desktop browser rejected the request because of CORS (the server sets the CORS headers)
function xhr(method, path, body, cb) {
  var r = new XMLHttpRequest();
  // A server that accepts the connection and never answers would leave the page waiting with
  // nothing on the status line. After the abort the status is 0, which explain() already covers
  var timer = setTimeout(function () { r.abort(); }, 10000);
  r.onreadystatechange = function () {
    // 4: the request is finished, successfully or not
    if (r.readyState !== 4) return;
    clearTimeout(timer);
    if (r.status >= 200 && r.status < 300) {
      var data = null;
      try { data = r.responseText ? JSON.parse(r.responseText) : null; }
      catch (e) { cb("JSON"); return; }
      cb(null, data);
    } else cb("HTTP " + r.status);
  };
  r.open(method, API + path, true);
  r.setRequestHeader("Accept", "application/json");
  if (body) {
    // Content-Type: application/json makes the request "non-simple", so the browser
    // sends a preflight OPTIONS first. That is why the server answers OPTIONS too
    r.setRequestHeader("Content-Type", "application/json");
    r.send(JSON.stringify(body));
  } else r.send();
}

// Explains an error. On HTTP 0 it asks kindle.net whether Wi-Fi is on, which tells
// whether the Kindle's network or the server is at fault. kindle.net exists only if
// <param name="net"> is enabled in config.xml, and there is none at all in a desktop browser, hence the check first.
// On the Paperwhite 2 getWirelessState returns on or off
function explain(err) {
  if (err !== "HTTP 0") return err;
  try {
    if (window.kindle && kindle.net && kindle.net.getWirelessState) {
      if (kindle.net.getWirelessState() === "off") return "HTTP 0: Wi-Fi is off";
      return "HTTP 0: Wi-Fi is on, server " + API + " is not responding";
    }
  } catch (e) {}
  return "HTTP 0: server " + API + " is not responding";
}

// Server block: GET reads the counter, POST with a JSON body changes it
function showCounter(err, data) {
  if (err) { setStatus(explain(err)); return; }
  $("counter").textContent = data.value;
  setStatus("ok");
}

onTap($("plus"), function () {
  xhr("POST", "/counter", { step: 1 }, showCounter);
});

// Text block: what was typed on the Kindle keyboard goes to the server and comes back
onTap($("send"), function () {
  var text = $("text").value;
  xhr("POST", "/echo", { text: text }, function (err, data) {
    if (err) { setStatus(explain(err)); return; }
    $("echo").textContent = "server got \"" + data.text + "\", " + data.length + " characters";
    setStatus("ok");
  });
});

// localStorage block: a number that has to survive closing the app. Mesquite keeps localStorage
// on the user disk, in /mnt/us/.active_content_sandbox/<code folder>, which the launcher does not
// touch, so the number survives a new deploy too. A full disk or another engine can refuse the
// storage, and then the page says so and carries on
function countOpening() {
  try {
    var n = parseInt(window.localStorage.getItem("opened"), 10) || 0;
    window.localStorage.setItem("opened", String(n + 1));
    $("opened").textContent = n + 1;
  } catch (e) {
    $("opened").textContent = "no localStorage: " + e.message;
  }
}

onTap($("reset"), function () {
  try {
    window.localStorage.removeItem("opened");
    $("opened").textContent = "0";
  } catch (e) {}
});

// A call to a function that does not exist. The error escapes the handler, and window.onerror
// in index.html puts it on the status line
onTap($("throw"), function () {
  noSuchFunction();
});

// A WAF has no exit button of its own, and the Paperwhite 2 has no hardware home button either.
// The button asks the app manager to open the home screen: the same as
// lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home from the shell.
// Works only if config.xml has <param name="messaging"> and the
// com.lab126.appmgrd service is in the <kindle:messaging> whitelist
onTap($("home"), function () {
  try {
    if (window.kindle && kindle.messaging && kindle.messaging.sendStringMessage) {
      kindle.messaging.sendStringMessage("com.lab126.appmgrd", "start", "app://com.lab126.booklet.home");
      return;
    }
  } catch (e) {}
  setStatus("exit failed: no kindle.messaging");
});

// With the kindle:gestures block of config.xml Mesquite recognises a swipe itself and calls
// this handler with the direction and the point. No mouse events come with a swipe
if (window.kindle && kindle.gestures) {
  kindle.gestures.onswipe = function (direction) { setStatus("swipe " + direction); };
}

setStatus(API);
countOpening();
xhr("GET", "/counter", null, showCounter);

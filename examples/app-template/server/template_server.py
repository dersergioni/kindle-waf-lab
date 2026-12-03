"""Test server for the app template: an HTTP API in Python 3 with no dependencies.

Run on the computer: python3 server/template_server.py. Stop: Ctrl+C.
The counter lives in memory and starts from 0 after every restart.

API:
  GET  /counter  -> {"value": 0}
  POST /counter  {"step": 1}      -> {"value": 1}
  POST /echo     {"text": "abc"}  -> {"text": "abc", "length": 3}
"""

import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# 0.0.0.0: listen on all of the computer's network interfaces. With 127.0.0.1 the server
# would be visible only to the computer itself, and the Kindle would get HTTP 0.
# Plain HTTP: HTTPS to public sites works from the Kindle, but a server on the home network
# has no certificate the Kindle trusts
HOST = "0.0.0.0"
PORT = 8000

counter = 0
# each request runs in a thread of its own, and counter += step reads before it writes
counter_lock = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def send_json(self, code, obj=None):
        body = b"" if obj is None else json.dumps(obj).encode()
        self.send_response(code)
        # CORS. The page is opened from file://, and the API is at http://<computer IP>:8000,
        # so this is a cross-origin request. The Kindle runtime lets it through without these
        # headers. A desktop browser does not, and they are here for the page opened in one
        # during development
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Accept")
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_json(self):
        """The request body as a dict. A non-numeric Content-Length, broken JSON or a non-object gives None."""
        try:
            data = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        except ValueError:
            return None
        return data if isinstance(data, dict) else None

    # Preflight: before a POST with Content-Type: application/json the browser
    # asks whether such a request is allowed. The answer is the same CORS headers with no body
    def do_OPTIONS(self):
        self.send_json(204)

    def do_GET(self):
        if self.path == "/counter":
            self.send_json(200, {"value": counter})
        else:
            self.send_json(404, {"error": "not found"})

    def do_POST(self):
        global counter
        data = self.read_json()
        # Errors go out as a 400 response. An exception would drop the connection
        # without headers, and the page would see HTTP 0 instead of a clear error.
        # bool is a subclass of int in Python, so {"step": true} is refused explicitly
        if self.path == "/counter":
            step = data.get("step") if data else None
            if not isinstance(step, int) or isinstance(step, bool):
                return self.send_json(400, {"error": "step must be an integer"})
            with counter_lock:
                counter += step
                value = counter
            return self.send_json(200, {"value": value})
        if self.path == "/echo":
            text = data.get("text") if data else None
            if not isinstance(text, str):
                return self.send_json(400, {"error": "text must be a string"})
            return self.send_json(200, {"text": text, "length": len(text)})
        self.send_json(404, {"error": "not found"})


def main(port=PORT, host=HOST):
    # Threaded, so a stuck client does not block the others. Bind before printing, so that
    # a port already in use fails before the line that says the server is up
    server = ThreadingHTTPServer((host, port), Handler)
    port = server.server_address[1]
    try:
        # inside the try, so that Ctrl+C right after the line still stops without a traceback
        print(f"Template API listening on port {port}: http://<computer IP>:{port}/counter", flush=True)
        server.serve_forever()
    except KeyboardInterrupt:
        # Ctrl+C is the way to stop it, not an error worth a traceback
        pass
    finally:
        server.server_close()
    print("Template API stopped")


if __name__ == "__main__":
    main()

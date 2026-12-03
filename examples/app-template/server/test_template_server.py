"""Tests for the template server, standard library only.

Run from the repository root: python3 -m unittest discover -s examples/app-template/server
"""

import http.client
import json
import os
import signal
import subprocess
import sys
import threading
import unittest
from http.server import ThreadingHTTPServer

import template_server

HERE = os.path.dirname(os.path.abspath(__file__))


class QuietHandler(template_server.Handler):
    """The server's handler without its line per request on stderr."""

    def log_message(self, *args):
        pass


class ApiTest(unittest.TestCase):
    """The API, served from a thread on a free port."""

    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), QuietHandler)
        cls.port = cls.server.server_address[1]
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        template_server.counter = 0

    def call(self, method, path, obj=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        body = None if obj is None else json.dumps(obj)
        conn.request(method, path, body=body, headers={"Content-Type": "application/json"})
        resp = conn.getresponse()
        data = resp.read()
        conn.close()
        return resp.status, json.loads(data) if data else None

    def test_counter(self):
        self.assertEqual(self.call("GET", "/counter"), (200, {"value": 0}))
        self.assertEqual(self.call("POST", "/counter", {"step": 2}), (200, {"value": 2}))
        self.assertEqual(self.call("POST", "/counter", {"step": -5}), (200, {"value": -3}))

    def test_bad_steps(self):
        for step in (True, 1.5, "1", None):
            self.assertEqual(self.call("POST", "/counter", {"step": step})[0], 400, step)
        self.assertEqual(self.call("GET", "/counter"), (200, {"value": 0}))

    def test_echo(self):
        self.assertEqual(self.call("POST", "/echo", {"text": "abc"}), (200, {"text": "abc", "length": 3}))
        self.assertEqual(self.call("POST", "/echo", {"text": 3})[0], 400)

    def test_not_found(self):
        self.assertEqual(self.call("GET", "/nothing")[0], 404)
        self.assertEqual(self.call("POST", "/nothing", {})[0], 404)


class StopTest(unittest.TestCase):
    """The server as it is run by hand, stopped with Ctrl+C."""

    def test_ctrl_c_stops_cleanly(self):
        code = "import template_server; template_server.main(port=0, host='127.0.0.1')"
        proc = subprocess.Popen(
            [sys.executable, "-u", "-c", code],
            cwd=HERE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            line = proc.stdout.readline()
            self.assertIn("listening on port", line)
            proc.send_signal(signal.SIGINT)
            out, err = proc.communicate(timeout=10)
        finally:
            if proc.poll() is None:
                proc.kill()
        self.assertEqual(proc.returncode, 0, err)
        self.assertNotIn("Traceback", err)
        self.assertIn("stopped", out)


if __name__ == "__main__":
    unittest.main()

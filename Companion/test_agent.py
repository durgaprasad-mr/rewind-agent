"""Exercise the local-model and approval integration without downloading a model."""
from contextlib import closing
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread
import unittest

ROOT = Path(__file__).resolve().parent
MODEL = "workbench-test:local"
REWIND_LOCAL = "gruxai.com/grux/grux-local:2b"


class OllamaDouble(BaseHTTPRequestHandler):
    def reply(self, data):
        content = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_GET(self):
        if self.path != "/api/tags":
            self.send_error(404)
            return
        self.reply({"models": [
            {"name": MODEL},
            {"name": REWIND_LOCAL},
            {"name": "test:cloud"},
            {"name": "remote-alias", "remote_host": "https://example.invalid"},
        ]})

    def do_POST(self):
        if self.path != "/api/chat":
            self.send_error(404)
            return
        self.server.requests.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
        self.reply({"message": {"content": self.server.answer}})

    def log_message(self, *_):
        pass


class AgentIntegration(unittest.TestCase):
    def setUp(self):
        self.folder = TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.ollama = ThreadingHTTPServer(("127.0.0.1", 0), OllamaDouble)
        self.ollama.requests = []
        self.ollama.answer = "The draft is ready."
        self.worker = Thread(target=self.ollama.serve_forever, daemon=True)
        self.worker.start()
        self.addCleanup(self.ollama.server_close)
        self.addCleanup(self.ollama.shutdown)
        self.app = subprocess.Popen(
            [sys.executable, str(ROOT / "app.py"), "--port", "0",
             "--ollama-port", str(self.ollama.server_port),
             "--database", str(Path(self.folder.name) / "workspace.sqlite3")],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
        )
        self.addCleanup(self.stop_app)
        self.port = int(self.app.stdout.readline().strip().rsplit(":", 1)[1])
        _, state = self.call("GET", "/api/state")
        self.token = state["token"]

    def stop_app(self):
        self.app.terminate()
        self.app.wait(timeout=5)
        self.app.stdout.close()

    def call(self, method, path, payload=None):
        body = json.dumps(payload).encode() if payload is not None else None
        headers = {"Content-Type": "application/json", "X-Rewind-Token": getattr(self, "token", "")}
        with closing(HTTPConnection("127.0.0.1", self.port, timeout=5)) as connection:
            connection.request(method, path, body=body, headers=headers)
            response = connection.getresponse()
            return response.status, json.loads(response.read())

    def chat(self, **data):
        return self.call("POST", "/api/agent/chat", {"model": MODEL, "prompt": "Make this clearer", **data})

    def test_chat_uses_only_chosen_context_and_local_model(self):
        self.assertEqual(self.call("GET", "/api/agent/models"), (200, {"models": [REWIND_LOCAL, MODEL]}))
        status, answer = self.chat(paths=["notes/launch.md"])
        self.assertEqual((status, answer), (200, {"reply": "The draft is ready.", "changes": []}))
        prompt = self.ollama.requests[0]["messages"][-1]["content"]
        self.assertIn("Confirm the release date.", prompt)
        self.assertNotIn("Studio workspace", prompt)
        self.assertEqual(self.chat(model="test:cloud")[0], 400)
        self.assertEqual(len(self.ollama.requests), 1)

    def test_rewind_local_turn_disables_thinking(self):
        status, _ = self.chat(model=REWIND_LOCAL)
        self.assertEqual(status, 200)
        self.assertIs(self.ollama.requests[0]["think"], False)

    def test_proposal_requires_explicit_review_and_records_snapshot(self):
        self.ollama.answer = json.dumps({"reply": "Drafted an update.", "edits": [
            {"path": "notes/launch.md", "title": "Add deadline", "content": "Publish Tuesday.\n"},
        ]})
        status, result = self.chat(propose=True, paths=["notes/launch.md"])
        self.assertEqual(status, 200)
        self.assertEqual(self.ollama.requests[0]["options"]["temperature"], 0)
        self.assertIn("format", self.ollama.requests[0])
        change_id = result["changes"][0]["id"]
        self.assertNotEqual(self.call("GET", "/api/file/notes/launch.md")[1]["content"], "Publish Tuesday.\n")
        self.assertEqual(self.call("POST", f"/api/changes/{change_id}/apply", {})[0], 200)
        self.assertEqual(self.call("GET", "/api/file/notes/launch.md")[1]["content"], "Publish Tuesday.\n")
        self.assertEqual(len(self.call("GET", "/api/state")[1]["snapshots"]), 1)

    def test_invalid_edit_batch_leaves_no_partial_proposals(self):
        self.ollama.answer = json.dumps({"reply": "Drafted two updates.", "edits": [
            {"path": "notes/launch.md", "title": "Add deadline", "content": "Publish Tuesday."},
            {"path": "README.md", "title": "Replace an unselected file", "content": "Draft"},
        ]})
        self.assertEqual(self.chat(propose=True, paths=["notes/launch.md"])[0], 409)
        self.assertEqual(len(self.call("GET", "/api/state")[1]["changes"]), 1)


if __name__ == "__main__":
    unittest.main()

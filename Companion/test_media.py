"""Exercise Media Studio against a loopback ComfyUI test double."""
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
from uuid import uuid4

from media import VIDEO_NODES

ROOT = Path(__file__).resolve().parent
CHECKPOINT = "local-test.safetensors"


class ComfyDouble(BaseHTTPRequestHandler):
    def reply(self, data, status=200):
        content = data if isinstance(data, bytes) else json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_GET(self):
        if self.path.startswith("/object_info/"):
            node = self.path.rsplit("/", 1)[-1]
            choices = {"CheckpointLoaderSimple": ("ckpt_name", CHECKPOINT), **VIDEO_NODES}
            if node in choices:
                field, name = choices[node]
                self.reply({node: {"input": {"required": {field: [[name]]}}}})
            else:
                self.reply({node: {}} if node not in ("CreateVideo", "SaveVideo") else {node: {"input": {}}})
        elif self.path.startswith("/history/"):
            job_id = self.path.rsplit("/", 1)[-1]
            self.reply({job_id: self.server.history[job_id]} if job_id in self.server.history else {})
        elif self.path == "/queue":
            self.reply({"queue_pending": [[0, key] for key in self.server.graphs], "queue_running": []})
        elif self.path.startswith("/view?"):
            self.reply(b"\x89PNG\r\n\x1a\nmock" if ".png" in self.path else b"\x00\x00\x00\x18ftypmp42mock")
        else:
            self.reply({}, 404)

    def do_POST(self):
        if self.path != "/prompt":
            self.reply({}, 404)
            return
        prompt_id = str(uuid4())
        self.server.graphs[prompt_id] = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["prompt"]
        self.reply({"prompt_id": prompt_id})

    def log_message(self, *_):
        pass


class MediaIntegration(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.comfy = ThreadingHTTPServer(("127.0.0.1", 0), ComfyDouble)
        self.comfy.graphs = {}
        self.comfy.history = {}
        Thread(target=self.comfy.serve_forever, daemon=True).start()
        self.addCleanup(self.comfy.server_close)
        self.addCleanup(self.comfy.shutdown)
        self.app = subprocess.Popen(
            [sys.executable, str(ROOT / "app.py"), "--port", "0", "--comfy-port", str(self.comfy.server_port),
             "--database", str(Path(folder.name) / "workspace.sqlite3")],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
        )
        self.addCleanup(self.stop_app)
        self.port = int(self.app.stdout.readline().strip().rsplit(":", 1)[1])
        self.token = self.call("GET", "/api/state")[1]["token"]

    def stop_app(self):
        self.app.terminate()
        self.app.wait(timeout=5)
        self.app.stdout.close()

    def call(self, method, path, payload=None, byte_range=None):
        body = json.dumps(payload).encode() if payload is not None else None
        headers = {"Content-Type": "application/json", "X-Rewind-Token": getattr(self, "token", "")}
        if byte_range:
            headers["Range"] = byte_range
        with closing(HTTPConnection("127.0.0.1", self.port, timeout=5)) as connection:
            connection.request(method, path, body=body, headers=headers)
            response = connection.getresponse()
            data = response.read()
            if response.getheader("Content-Type", "").startswith("application/json"):
                data = json.loads(data)
            return response.status, data

    def render(self, kind):
        response, job = self.call("POST", "/api/media/jobs", {
            "kind": kind, "model": CHECKPOINT, "prompt": "Studio lighting", "aspect": "wide", "seed": 99,
        })
        self.assertEqual(response, 202)
        backend_id, graph = next(reversed(self.comfy.graphs.items()))
        node = graph["7"]
        self.assertEqual(node["class_type"], "SaveImage" if kind == "image" else "SaveVideo")
        self.assertEqual(graph["5"]["inputs"]["seed"], 99)
        self.assertEqual(self.call("GET", f'/api/media/jobs/{job["id"]}')[1]["status"], "queued")
        suffix = ".png" if kind == "image" else ".mp4"
        filename = job["id"] + "_00001_" + suffix
        self.comfy.history[backend_id] = {
            "status": {"completed": True, "status_str": "success"},
            "outputs": {"7": {"images": [{"filename": filename, "subfolder": "rewind", "type": "output"}]}},
        }
        self.assertEqual(self.call("GET", f'/api/media/jobs/{job["id"]}')[1]["status"], "complete")
        self.assertEqual(self.call("GET", "/api/media/jobs")[1]["jobs"][0]["output"], filename)
        return f'/api/media/jobs/{job["id"]}/output'

    def test_image_generation_queue_and_download(self):
        self.assertEqual(self.call("GET", "/api/media/capabilities")[1],
                         {"checkpoints": [CHECKPOINT], "video_missing": []})
        status, content = self.call("GET", self.render("image"))
        self.assertEqual(status, 200)
        self.assertTrue(content.startswith(b"\x89PNG"))

    def test_video_generation_queue_and_range(self):
        status, content = self.call("GET", self.render("video"), byte_range="bytes=4-7")
        self.assertEqual((status, content), (206, b"ftyp"))

    def test_rejects_unknown_checkpoint_before_submission(self):
        status, _ = self.call("POST", "/api/media/jobs", {
            "kind": "image", "model": "unknown.safetensors", "prompt": "Studio lighting", "aspect": "wide",
        })
        self.assertEqual(status, 400)
        self.assertEqual(self.comfy.graphs, {})


if __name__ == "__main__":
    unittest.main()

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

from media import VIDEO_NODES, VIDEO_REQUIRED_NODES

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
            if node in self.server.missing_nodes:
                self.reply({})
            elif node in choices:
                field, name = choices[node]
                self.reply({node: {"input": {"required": {field: [[name]]}}}})
            elif node in VIDEO_REQUIRED_NODES or node in ("EmptyLatentImage", "SaveImage"):
                self.reply({node: {"input": {}}})
            else:
                self.reply({})
        elif self.path.startswith("/history/"):
            job_id = self.path.rsplit("/", 1)[-1]
            self.reply({job_id: self.server.history[job_id]} if job_id in self.server.history else {})
        elif self.path == "/queue":
            self.reply({
                "queue_pending": [[0, key] for key in self.server.graphs],
                "queue_running": [[0, key] for key in self.server.running],
            })
        elif self.path.startswith("/view?"):
            self.reply(b"\x89PNG\r\n\x1a\nmock" if ".png" in self.path else b"\x00\x00\x00\x18ftypmp42mock")
        else:
            self.reply({}, 404)

    def do_POST(self):
        payload = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/queue":
            for prompt_id in payload.get("delete", []):
                self.server.deleted.append(prompt_id)
                self.server.graphs.pop(prompt_id, None)
            self.reply({})
            return
        if self.path != "/prompt":
            self.reply({}, 404)
            return
        prompt_id = str(uuid4())
        self.server.graphs[prompt_id] = payload["prompt"]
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
        self.comfy.missing_nodes = set()
        self.comfy.running = set()
        self.comfy.deleted = []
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

    def call(self, method, path, payload=None, byte_range=None, token=None):
        body = json.dumps(payload).encode() if payload is not None else None
        headers = {
            "Content-Type": "application/json",
            "X-Rewind-Token": getattr(self, "token", "") if token is None else token,
        }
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

    def queue_job(self, kind="image"):
        status, job = self.call("POST", "/api/media/jobs", {
            "kind": kind, "model": CHECKPOINT, "prompt": "Studio lighting", "aspect": "wide", "seed": 7,
        })
        self.assertEqual(status, 202)
        backend_id = next(reversed(self.comfy.graphs))
        return job, backend_id

    def test_each_missing_video_node_blocks_readiness_and_submission(self):
        for node in VIDEO_REQUIRED_NODES:
            with self.subTest(node=node):
                self.comfy.missing_nodes = {node}
                capabilities = self.call("GET", "/api/media/capabilities")[1]
                self.assertIn(node, capabilities["video_missing"])
                status, error = self.call("POST", "/api/media/jobs", {
                    "kind": "video", "model": CHECKPOINT, "prompt": "Waves", "aspect": "wide",
                })
                self.assertEqual(status, 400)
                self.assertIn(node, error["error"])
                self.assertEqual(self.comfy.graphs, {})
        self.comfy.missing_nodes = set()
        self.assertEqual(self.call("GET", "/api/media/capabilities")[1]["video_missing"], [])

    def test_cancel_queued_job_is_persisted_and_idempotent(self):
        job, backend_id = self.queue_job()
        other, other_backend = self.queue_job()
        status, result = self.call("POST", f'/api/media/jobs/{job["id"]}/cancel', {})
        self.assertEqual((status, result["status"]), (200, "cancelled"))
        self.assertEqual(self.comfy.deleted, [backend_id])
        self.assertNotIn(backend_id, self.comfy.graphs)
        self.assertIn(other_backend, self.comfy.graphs, "cancelling one job must not affect others")
        self.assertEqual(self.call("GET", f'/api/media/jobs/{job["id"]}')[1]["status"], "cancelled")
        listed = {entry["id"]: entry for entry in self.call("GET", "/api/media/jobs")[1]["jobs"]}
        self.assertEqual(listed[job["id"]]["status"], "cancelled")
        # Repeated cancellation is a no-op success, with no second delete.
        status, result = self.call("POST", f'/api/media/jobs/{job["id"]}/cancel', {})
        self.assertEqual((status, result["status"]), (200, "cancelled"))
        self.assertEqual(self.comfy.deleted, [backend_id])
        self.assertEqual(self.call("GET", f'/api/media/jobs/{job["id"]}/output')[0], 409)

    def test_cancel_requires_mutation_token(self):
        job, backend_id = self.queue_job()
        status, _ = self.call("POST", f'/api/media/jobs/{job["id"]}/cancel', {}, token="wrong")
        self.assertEqual(status, 403)
        self.assertIn(backend_id, self.comfy.graphs)
        self.assertEqual(self.comfy.deleted, [])

    def test_cancel_running_or_finished_job_is_rejected(self):
        job, backend_id = self.queue_job()
        del self.comfy.graphs[backend_id]
        self.comfy.running.add(backend_id)
        status, error = self.call("POST", f'/api/media/jobs/{job["id"]}/cancel', {})
        self.assertEqual(status, 409)
        self.assertIn("already started", error["error"])
        self.assertEqual(self.comfy.deleted, [])
        self.assertEqual(self.call("GET", f'/api/media/jobs/{job["id"]}')[1]["status"], "rendering")

        finished, finished_backend = self.queue_job()
        filename = finished["id"] + "_00001_.png"
        self.comfy.history[finished_backend] = {
            "status": {"completed": True, "status_str": "success"},
            "outputs": {"7": {"images": [{"filename": filename, "subfolder": "rewind", "type": "output"}]}},
        }
        self.assertEqual(self.call("GET", f'/api/media/jobs/{finished["id"]}')[1]["status"], "complete")
        status, error = self.call("POST", f'/api/media/jobs/{finished["id"]}/cancel', {})
        self.assertEqual(status, 409)
        self.assertIn("already finished", error["error"])

    def test_rejects_unknown_checkpoint_before_submission(self):
        status, _ = self.call("POST", "/api/media/jobs", {
            "kind": "image", "model": "unknown.safetensors", "prompt": "Studio lighting", "aspect": "wide",
        })
        self.assertEqual(status, 400)
        self.assertEqual(self.comfy.graphs, {})


if __name__ == "__main__":
    unittest.main()

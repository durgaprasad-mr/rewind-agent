"""Rewind Agent local HTTP server."""
import argparse
from contextlib import closing, contextmanager
from datetime import datetime, timezone
import difflib
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
import json
import mimetypes
import os
from pathlib import Path, PurePosixPath
import re
import secrets
import socket
import sqlite3
import unicodedata
from threading import BoundedSemaphore
from urllib.parse import parse_qs, unquote, urlsplit
from zipfile import ZIP_DEFLATED, ZipFile
from zipimport import zipimporter
from uuid import uuid4
import webbrowser

from agent import AgentError, checked_request, installed_models, run_agent
from media import (
    MediaError, build_workflow, cancel_queued, capabilities, job_status,
    options as media_options, result_bytes, submit,
)

STATIC = Path(__file__).resolve().parent / "static"
MAX_TEXT = 128 * 1024
MAX_FILES = 200
MAX_BODY = MAX_TEXT * 6 + 4096
SAMPLE = {
    "README.md": "# Studio workspace\n\nA small project for testing changes before they ship.\n\n## Review checklist\n\n- Preview the diff\n- Apply the approved change\n- Export the workspace when ready\n",
    "notes/launch.md": "# Launch notes\n\n- Confirm the release date.\n- Prepare the release notes.\n",
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS files (path TEXT PRIMARY KEY, content TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS changes (
    id INTEGER PRIMARY KEY, path TEXT NOT NULL, title TEXT NOT NULL,
    before TEXT, after TEXT, status TEXT NOT NULL DEFAULT 'pending', created TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS snapshots (
    id INTEGER PRIMARY KEY, path TEXT NOT NULL, content TEXT, change_id INTEGER NOT NULL,
    created TEXT NOT NULL, FOREIGN KEY (change_id) REFERENCES changes(id)
);
CREATE TABLE IF NOT EXISTS activity (
    id INTEGER PRIMARY KEY, action TEXT NOT NULL, detail TEXT NOT NULL, created TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS metadata (key TEXT PRIMARY KEY);
CREATE TABLE IF NOT EXISTS media_jobs (
    id TEXT PRIMARY KEY, backend_id TEXT NOT NULL, kind TEXT NOT NULL, prompt TEXT NOT NULL,
    seed INTEGER NOT NULL, created TEXT NOT NULL, output TEXT, status TEXT
);
"""


class RequestError(Exception):
    def __init__(self, message, status=HTTPStatus.BAD_REQUEST):
        super().__init__(message)
        self.status = status


def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def record(db, action, detail):
    db.execute("INSERT INTO activity(action, detail, created) VALUES (?, ?, ?)", (action, detail, now()))


@contextmanager
def connect(database, write=False):
    with closing(sqlite3.connect(database, timeout=5)) as db:
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA foreign_keys = ON")
        with db:
            db.execute("BEGIN IMMEDIATE" if write else "BEGIN")
            yield db


def initialize(database, demo):
    database.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with closing(sqlite3.connect(database)) as db:
        db.executescript(SCHEMA)
        # Databases created before job cancellation have no status column.
        columns = {row[1] for row in db.execute("PRAGMA table_info(media_jobs)")}
        if "status" not in columns:
            db.execute("ALTER TABLE media_jobs ADD COLUMN status TEXT")
    with connect(database, write=True) as db:
        if not db.execute("INSERT OR IGNORE INTO metadata VALUES ('initialized')").rowcount:
            return
        if demo:
            db.executemany("INSERT INTO files VALUES (?, ?)", SAMPLE.items())
            record(db, "Workspace created", "Studio workspace")
            original = SAMPLE["notes/launch.md"]
            updated = original + "- Export the final project archive.\n"
            stage(db, "notes/launch.md", "Add an archive step", updated)


def checked_path(path):
    if not isinstance(path, str) or not path or len(path) > 240:
        raise RequestError("Enter a relative file path of up to 240 characters.")
    parts = path.split("/")
    if any(p in ("", ".", "..") or p.endswith((".", " ")) for p in parts):
        raise RequestError("Use a relative path with a filename, such as notes/launch.md.")
    if any(ord(c) < 32 or c in '\\:*?"<>|' for c in path):
        raise RequestError("The path contains an unsupported character.")
    return str(PurePosixPath(path))


def paths_conflict(left, right):
    """Reject collisions on case-insensitive, Unicode-normalizing Mac volumes."""
    left, right = (unicodedata.normalize("NFC", name).casefold() for name in (left, right))
    return left == right or left.startswith(right + "/") or right.startswith(left + "/")


def current(db, path):
    row = db.execute("SELECT content FROM files WHERE path = ?", (path,)).fetchone()
    return row["content"] if row else None


def stage(db, path, title, content):
    path = checked_path(path)
    if not isinstance(title, str) or not title.strip() or len(title) > 120:
        raise RequestError("Enter a change title of up to 120 characters.")
    if content is not None and (
        not isinstance(content, str) or "\x00" in content or len(content.encode("utf-8")) > MAX_TEXT
    ):
        raise RequestError("Use a UTF-8 text file of up to 128 KiB.")
    before = current(db, path)
    if before == content:
        raise RequestError("The proposed content matches the current file.")
    cursor = db.execute(
        "INSERT INTO changes(path, title, before, after, created) VALUES (?, ?, ?, ?, ?)",
        (path, title.strip(), before, content, now()),
    )
    record(db, "Change staged", f"{title.strip()} · {path}")
    return {"id": cursor.lastrowid}


def get_row(db, table, item_id):
    # Callers select the table from a fixed set of internal names.
    row = db.execute(f"SELECT * FROM {table} WHERE id = ?", (item_id,)).fetchone()
    if row is None:
        raise RequestError("That item no longer exists.", HTTPStatus.NOT_FOUND)
    return row


def review(db, change_id, decision):
    item = get_row(db, "changes", change_id)
    if item["status"] != "pending":
        raise RequestError("This change has already been reviewed.", HTTPStatus.CONFLICT)
    if decision == "apply":
        if current(db, item["path"]) != item["before"]:
            raise RequestError("This file changed since staging. Reject this proposal and stage a fresh edit.", HTTPStatus.CONFLICT)
        if item["after"] is not None:
            path = item["path"]
            files = [row[0] for row in db.execute("SELECT path FROM files WHERE path != ?", (path,))]
            if len(files) >= MAX_FILES:
                raise RequestError("The workspace is limited to 200 files.", HTTPStatus.CONFLICT)
            if any(paths_conflict(other, path) for other in files):
                raise RequestError("A file already uses this path or a parent path, ignoring case and Unicode spelling.", HTTPStatus.CONFLICT)
            db.execute(
                "INSERT INTO files VALUES (?, ?) ON CONFLICT(path) DO UPDATE SET content=excluded.content",
                (path, item["after"]),
            )
        else:
            db.execute("DELETE FROM files WHERE path = ?", (item["path"],))
        db.execute(
            "INSERT INTO snapshots(path, content, change_id, created) VALUES (?, ?, ?, ?)",
            (item["path"], item["before"], change_id, now()),
        )
    status = "applied" if decision == "apply" else "rejected"
    db.execute("UPDATE changes SET status = ? WHERE id = ?", (status, change_id))
    record(db, f"Change {status}", f'{item["title"]} · {item["path"]}')
    return {"status": status}


def state(db):
    queries = {
        "files": "SELECT path FROM files ORDER BY path",
        "changes": "SELECT id, path, title, status, created FROM changes ORDER BY id DESC",
        "snapshots": "SELECT id, path, created, change_id, content IS NULL AS missing FROM snapshots ORDER BY id DESC",
        "activity": "SELECT * FROM activity ORDER BY id DESC LIMIT 250",
        "activity_days": (
            "SELECT date(created) AS day, COUNT(*) AS events FROM activity "
            "WHERE created >= datetime('now', 'start of day', '-29 days') GROUP BY date(created)"
        ),
    }
    return {name: [dict(row) for row in db.execute(query)] for name, query in queries.items()}


def diff(item):
    lines = list(difflib.unified_diff(
        (item["before"] or "").splitlines(keepends=True),
        (item["after"] or "").splitlines(keepends=True),
        fromfile=item["path"] if item["before"] is not None else "/dev/null",
        tofile=item["path"] if item["after"] is not None else "/dev/null", n=3,
    ))
    if not lines and (item["before"] is None or item["after"] is None):
        lines = ["Empty file created." if item["before"] is None else "Empty file removed."]
    rendered = []
    for line in lines:
        rendered.append(line.rstrip("\r\n"))
        if not line.endswith(("\n", "\r")) and line.startswith(("+", "-", " ")):
            rendered.append("\\ No newline at end of file")
    return rendered


def service_reachable(port):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=0.25):
            return True
    except OSError:
        return False


def search_workspace(db, query):
    if not isinstance(query, str) or not query.strip() or len(query) > 100:
        raise RequestError("Enter a search of up to 100 characters.")
    needle = query.strip().casefold()
    matches = []
    for row in db.execute("SELECT path, content FROM files ORDER BY path"):
        if needle in row["path"].casefold():
            matches.append({"path": row["path"], "line": 0, "snippet": row["path"]})
        for number, line in enumerate(row["content"].splitlines(), 1):
            if needle in line.casefold():
                matches.append({
                    "path": row["path"], "line": number,
                    "snippet": line.strip()[:200],
                })
            if len(matches) >= 50:
                return {"query": query.strip(), "matches": matches, "truncated": True}
    return {"query": query.strip(), "matches": matches, "truncated": False}


class Handler(BaseHTTPRequestHandler):
    def send_payload(self, content, kind, status=200, filename=None, headers=None):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "same-origin")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Security-Policy", "default-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'self'")
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        if filename:
            self.send_header("Content-Disposition", f'attachment; filename="{filename}"')
        self.end_headers()
        self.wfile.write(content)

    def json(self, value, status=200, filename=None):
        self.send_payload(json.dumps(value).encode(), "application/json; charset=utf-8", status, filename)

    def do_GET(self):
        self.dispatch(False)

    def do_POST(self):
        self.dispatch(True)

    def dispatch(self, write):
        try:
            host = urlsplit("//" + self.headers.get("Host", "")).hostname
            if host not in self.server.allowed_hosts:
                raise RequestError("This hostname is not allowed.", HTTPStatus.FORBIDDEN)
            route = urlsplit(self.path).path
            if not route.startswith("/api/"):
                if write:
                    raise RequestError("Unknown route.", HTTPStatus.NOT_FOUND)
                self.static(route)
                return
            payload = self.read_json() if write else {}
            if route == "/api/health" and not write:
                self.json({
                    "status": "ok",
                    "services": {
                        "ollama": service_reachable(self.server.ollama_port),
                        "comfyui": service_reachable(self.server.comfy_port),
                    },
                })
                return
            if route == "/api/search" and not write:
                query = parse_qs(urlsplit(self.path).query).get("q", [""])[0]
                with connect(self.server.database) as db:
                    self.json(search_workspace(db, query))
                return
            if route.startswith("/api/media/"):
                self.dispatch_media(route.removeprefix("/api/media/").split("/"), payload, write)
                return
            if route == "/api/agent/chat" and write:
                result = self.agent_chat(payload)
            elif route == "/api/agent/models" and not write:
                result = {"models": installed_models(self.server.ollama_port)}
            else:
                with connect(self.server.database, write) as db:
                    result = self.api(db, route.split("/")[2:], payload, write)
            if isinstance(result, bytes):
                self.send_payload(result, "application/zip", filename="rewind-workspace.zip")
            else:
                filename = "rewind-activity.json" if route == "/api/export/activity" else None
                self.json(result, filename=filename)
        except (RequestError, AgentError, MediaError) as error:
            self.json({"error": str(error)}, error.status)
        except (ValueError, UnicodeError):
            self.json({"error": "The request contains invalid data."}, HTTPStatus.BAD_REQUEST)
        except sqlite3.Error:
            self.log_error("Database operation failed")
            self.json({"error": "The workspace could not be saved. Try again."}, HTTPStatus.INTERNAL_SERVER_ERROR)

    def dispatch_media(self, route, payload, write):
        port = self.server.comfy_port
        match (write, route):
            case (False, ["capabilities"]):
                self.json(capabilities(port))
            case (False, ["jobs"]):
                with connect(self.server.database) as db:
                    rows = db.execute("SELECT id, kind, prompt, seed, created, output, status FROM media_jobs ORDER BY created DESC, rowid DESC LIMIT 24")
                    jobs = [dict(row) for row in rows]
                self.json({"jobs": jobs})
            case (True, ["jobs"]):
                kind = payload.get("kind")
                model = payload.get("model")
                seed = payload.get("seed")
                if seed is not None and (type(seed) is not int or not 0 <= seed < 2 ** 32):
                    raise RequestError("Use a whole-number seed between 0 and 4,294,967,295.")
                if seed is None:
                    seed = secrets.randbits(32)
                run_id = uuid4().hex
                prompt = payload.get("prompt")
                graph = build_workflow(kind, prompt, model, seed, payload.get("aspect"), run_id)
                if kind == "image" and (
                    not isinstance(model, str) or model not in media_options(port, "CheckpointLoaderSimple", "ckpt_name")
                ):
                    raise RequestError("Choose a checkpoint installed in ComfyUI.")
                if kind == "video":
                    missing = capabilities(port)["video_missing"]
                    if missing:
                        raise RequestError(
                            "Install the missing Wan video dependencies in ComfyUI before rendering: "
                            + ", ".join(missing) + "."
                        )
                backend_id = submit(port, graph)
                with connect(self.server.database, write=True) as db:
                    db.execute(
                        "INSERT INTO media_jobs(id, backend_id, kind, prompt, seed, created)"
                        " VALUES (?, ?, ?, ?, ?, ?)",
                        (run_id, backend_id, kind, prompt.strip(), seed, now()),
                    )
                    record(db, "Media queued", f"{kind.capitalize()} · {run_id[:8]}")
                self.json({"id": run_id, "seed": seed}, HTTPStatus.ACCEPTED)
            case (True, ["jobs", item_id, "cancel"]):
                self.cancel_media_job(port, item_id)
            case (False, ["jobs", item_id] | ["jobs", item_id, "output"]):
                with connect(self.server.database) as db:
                    row = get_row(db, "media_jobs", item_id)
                if len(route) == 3:
                    if not row["output"]:
                        message = (
                            "This render was cancelled." if row["status"] == "cancelled"
                            else "This render is still in progress."
                        )
                        raise RequestError(message, HTTPStatus.CONFLICT)
                    media = result_bytes(port, row["output"], row["kind"])
                    if row["kind"] == "video":
                        self.send_video(media, "video/mp4")
                    else:
                        self.send_payload(media, "image/png")
                    return
                # A cancelled job stays cancelled even if ComfyUI is gone.
                report = (
                    {"status": "cancelled"} if row["status"] == "cancelled"
                    else job_status(port, row)
                )
                if "output" in report and not row["output"]:
                    with connect(self.server.database, write=True) as db:
                        if db.execute("UPDATE media_jobs SET output = ? WHERE id = ? AND output IS NULL",
                                      (report["output"], item_id)).rowcount:
                            record(db, "Media rendered", f'{row["kind"].capitalize()} · {item_id[:8]}')
                self.json({"id": item_id, "kind": row["kind"], "seed": row["seed"], **report})
            case _:
                raise RequestError("Unknown media endpoint.", HTTPStatus.NOT_FOUND)

    def cancel_media_job(self, port, item_id):
        """Cancel one queued render; safe to repeat, never interrupts others."""
        with connect(self.server.database) as db:
            row = get_row(db, "media_jobs", item_id)
        if row["status"] == "cancelled":
            self.json({"id": item_id, "status": "cancelled"})
            return
        if row["output"]:
            raise RequestError("This render already finished and cannot be cancelled.", HTTPStatus.CONFLICT)
        outcome = cancel_queued(port, row["backend_id"])
        if outcome == "running":
            raise RequestError(
                "This render already started, so it can no longer be cancelled from the queue.",
                HTTPStatus.CONFLICT,
            )
        if outcome == "finished":
            raise RequestError("This render already finished and cannot be cancelled.", HTTPStatus.CONFLICT)
        with connect(self.server.database, write=True) as db:
            changed = db.execute(
                "UPDATE media_jobs SET status = 'cancelled'"
                " WHERE id = ? AND output IS NULL AND (status IS NULL OR status != 'cancelled')",
                (item_id,),
            ).rowcount
            if changed:
                record(db, "Media cancelled", f'{row["kind"].capitalize()} · {item_id[:8]}')
        self.json({"id": item_id, "status": "cancelled"})

    def agent_chat(self, payload):
        model, prompt, history, paths, propose = checked_request(payload)
        files = {}
        with connect(self.server.database) as db:
            for path in paths:
                name = checked_path(path)
                contents = current(db, name)
                if contents is None:
                    raise RequestError("A selected file no longer exists. Refresh your file selection.", HTTPStatus.CONFLICT)
                files[name] = contents
        if not self.server.inference.acquire(blocking=False):
            raise RequestError("The local model is already working. Wait for the current reply.", HTTPStatus.CONFLICT)
        try:
            reply, edits = run_agent(self.server.ollama_port, model, prompt, history, files, propose)
        finally:
            self.server.inference.release()
        staged = []
        if edits:
            with connect(self.server.database, write=True) as db:
                if any(current(db, name) != contents for name, contents in files.items()):
                    raise RequestError(
                        "A selected file changed while the model was working. Review your selection and retry.",
                        HTTPStatus.CONFLICT,
                    )
                seen = set()
                for edit in edits:
                    if not isinstance(edit, dict) or not isinstance(edit.get("content"), str):
                        raise AgentError("The local model returned an invalid edit proposal.", HTTPStatus.BAD_GATEWAY)
                    path = checked_path(edit.get("path"))
                    if path in seen:
                        raise AgentError("The local model proposed multiple edits for the same file.", HTTPStatus.BAD_GATEWAY)
                    seen.add(path)
                    if path not in files and current(db, path) is not None:
                        raise RequestError(
                            "The model proposed editing a file outside the selected context. Select it and retry.",
                            HTTPStatus.CONFLICT,
                        )
                    change = stage(db, path, edit.get("title"), edit["content"])
                    staged.append({"id": change["id"], "path": path})
        return {"reply": reply, "changes": staged}

    def static(self, route):
        if route == "/":
            path = STATIC / "index.html"
        elif route.startswith("/static/"):
            path = (STATIC / route.removeprefix("/static/")).resolve()
        else:
            raise RequestError("Page not found.", HTTPStatus.NOT_FOUND)
        if not path.is_relative_to(STATIC):
            raise RequestError("Page not found.", HTTPStatus.NOT_FOUND)
        try:
            if isinstance(__loader__, zipimporter):
                content = __loader__.get_data(str(path))
            else:
                content = path.read_bytes()
        except (FileNotFoundError, IsADirectoryError):
            raise RequestError("Page not found.", HTTPStatus.NOT_FOUND) from None
        except OSError as error:
            if isinstance(__loader__, zipimporter):
                raise RequestError("Page not found.", HTTPStatus.NOT_FOUND) from None
            raise error
        kind = mimetypes.guess_type(path)[0] or "application/octet-stream"
        if kind == "video/mp4":
            self.send_video(content, kind)
        else:
            self.send_payload(content, kind)

    def send_video(self, content, kind):
        headers = {"Accept-Ranges": "bytes"}
        requested = self.headers.get("Range")
        if requested is None:
            self.send_payload(content, kind, headers=headers)
            return
        size = len(content)
        match = re.fullmatch(r"bytes=(\d{0,18})-(\d{0,18})", requested)
        if match and (match[1] or match[2]):
            if match[1]:
                start = int(match[1])
                end = min(int(match[2]), size - 1) if match[2] else size - 1
            else:
                start = max(0, size - int(match[2]))
                end = size - 1
            if start <= end:
                headers["Content-Range"] = f"bytes {start}-{end}/{size}"
                self.send_payload(content[start:end + 1], kind, HTTPStatus.PARTIAL_CONTENT, headers=headers)
                return
        headers["Content-Range"] = f"bytes */{size}"
        self.send_payload(b"", kind, HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE, headers=headers)

    def read_json(self):
        if not secrets.compare_digest(self.headers.get("X-Rewind-Token", ""), self.server.token):
            raise RequestError("Refresh the page before making changes.", HTTPStatus.FORBIDDEN)
        if self.headers.get_content_type() != "application/json":
            raise RequestError("Expected a JSON request.")
        length = int(self.headers.get("Content-Length", "0"))
        if not 0 < length <= MAX_BODY:
            raise RequestError("The request is too large or empty.", HTTPStatus.REQUEST_ENTITY_TOO_LARGE)
        payload = json.loads(self.rfile.read(length))
        if not isinstance(payload, dict):
            raise RequestError("Expected a JSON object.")
        return payload

    def api(self, db, route, payload, write):
        match (write, route):
            case (False, ["state"]):
                return {"token": self.server.token, **state(db)}
            case (False, ["file", *path]):
                name = checked_path(unquote("/".join(path)))
                contents = current(db, name)
                if contents is None:
                    raise RequestError("File not found.", HTTPStatus.NOT_FOUND)
                return {"path": name, "content": contents}
            case (False, ["changes", item_id]):
                item = get_row(db, "changes", item_id)
                result = {key: item[key] for key in ("id", "path", "title", "status", "created")}
                return {**result, "diff": diff(item)}
            case (True, ["changes"]):
                if "content" not in payload:
                    raise RequestError("Provide the proposed file content.")
                return stage(db, payload.get("path"), payload.get("title"), payload["content"])
            case (True, ["changes", item_id, decision]) if decision in ("apply", "reject"):
                return review(db, item_id, decision)
            case (True, ["snapshots", item_id, "restore"]):
                snapshot = get_row(db, "snapshots", item_id)
                return stage(db, snapshot["path"], f"Restore snapshot #{item_id}", snapshot["content"])
            case (False, ["export", "workspace"]):
                rows = list(db.execute("SELECT * FROM files ORDER BY path"))
                for index, row in enumerate(rows):
                    if any(paths_conflict(row["path"], previous["path"]) for previous in rows[:index]):
                        raise RequestError("Some workspace paths collide on a Mac. Rename or remove the conflicting files before exporting.", HTTPStatus.CONFLICT)
                archive = BytesIO()
                with ZipFile(archive, "w", ZIP_DEFLATED) as output:
                    for row in rows:
                        output.writestr(row["path"], row["content"])
                return archive.getvalue()
            case (False, ["export", "activity"]):
                return [dict(row) for row in db.execute("SELECT * FROM activity ORDER BY id")]
            case _:
                raise RequestError("Unknown endpoint.", HTTPStatus.NOT_FOUND)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=3000)
    parser.add_argument("--comfy-port", type=int, default=8188, metavar="PORT")
    parser.add_argument("--ollama-port", type=int, default=11434, metavar="PORT")
    parser.add_argument("--open", action="store_true", help="Open the workbench in your default browser.")
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--allow-host", action="append", default=[], metavar="HOSTNAME")
    parser.add_argument("--database", type=Path, default=Path.home() / ".rewind-workbench" / "workspace.sqlite3")
    parser.add_argument("--empty", action="store_true", help="Skip the sample project when creating a database.")
    options = parser.parse_args()
    for service, port in (("ollama", options.ollama_port), ("comfy", options.comfy_port)):
        if not 1 <= port <= 65535:
            parser.error(f"--{service}-port must be between 1 and 65535")
    initialize(options.database, demo=not options.empty)
    with ThreadingHTTPServer((options.bind, options.port), Handler) as server:
        server.allowed_hosts = {"localhost", "127.0.0.1", *options.allow_host}
        preview_host = os.environ.get("CODEX_PREVIEW_HOST")
        if preview_host:
            server.allowed_hosts.add(preview_host)
        server.database = options.database
        server.token = secrets.token_urlsafe(32)
        server.ollama_port = options.ollama_port
        server.comfy_port = options.comfy_port
        server.inference = BoundedSemaphore(1)
        url = f"http://127.0.0.1:{server.server_port}"
        print(f"Rewind Agent: {url}", flush=True)
        if options.open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()

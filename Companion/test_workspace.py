"""HTTP workspace lifecycle and Mac export collision regression tests."""
from contextlib import closing
from http.client import HTTPConnection
from io import BytesIO
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parent

class WorkspaceIntegration(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.database = Path(folder.name) / "workspace.sqlite3"
        self.app = subprocess.Popen([sys.executable, str(ROOT / 'app.py'), '--port', '0', '--empty',
            '--database', str(self.database), '--ollama-port', '9', '--comfy-port', '9'],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        self.addCleanup(self.stop)
        self.port = int(self.app.stdout.readline().strip().rsplit(':', 1)[1])
        self.token = self.call('GET', '/api/state')[1]['token']

    def stop(self):
        self.app.terminate()
        self.app.wait(timeout=5)
        self.app.stdout.close()

    def call(self, method, path, payload=None, headers=None):
        body = json.dumps(payload).encode() if payload is not None else None
        h = {'Content-Type': 'application/json', 'X-Rewind-Token': getattr(self, 'token', '')}
        h.update(headers or {})
        with closing(HTTPConnection('127.0.0.1', self.port, timeout=5)) as c:
            c.request(method, path, body=body, headers=h)
            r = c.getresponse(); data = r.read()
            if r.getheader('Content-Type', '').startswith('application/json'):
                data = json.loads(data)
            return r.status, data

    def stage(self, path, content):
        code, data = self.call('POST', '/api/changes', {'path': path, 'content': content, 'title': 'Test edit'})
        self.assertEqual(code, 200, data)
        return data['id']

    def apply(self, change):
        return self.call('POST', f'/api/changes/{change}/apply', {})[0]

    def test_edit_restore_and_export_exact_unicode_bytes(self):
        original = '# Notes\r\nCafé ☕\r\n'
        first = self.stage('notes/readme.md', original)
        self.assertEqual(self.call('GET', '/api/file/notes/readme.md')[0], 404)
        self.assertEqual(self.apply(first), 200)
        self.assertEqual(self.apply(self.stage('notes/readme.md', 'Changed')), 200)
        snap = self.call('GET', '/api/state')[1]['snapshots'][0]['id']
        restore = self.call('POST', f'/api/snapshots/{snap}/restore', {})[1]['id']
        self.assertEqual(self.call('GET', '/api/file/notes/readme.md')[1]['content'], 'Changed')
        self.assertEqual(self.apply(restore), 200)
        with ZipFile(BytesIO(self.call('GET', '/api/export/workspace')[1])) as z:
            self.assertEqual(z.read('notes/readme.md'), original.encode())
        actions = [x['action'] for x in self.call('GET', '/api/export/activity')[1]]
        self.assertEqual(actions.count('Change applied'), 3)

    def test_stale_and_repeated_approvals_do_not_overwrite(self):
        self.apply(self.stage('a.txt', 'original'))
        a, b = self.stage('a.txt', 'first'), self.stage('a.txt', 'stale')
        self.assertEqual(self.apply(a), 200)
        self.assertEqual(self.apply(a), 409)
        self.assertEqual(self.apply(b), 409)
        self.assertEqual(self.call('GET', '/api/file/a.txt')[1]['content'], 'first')

    def test_rejection_does_not_write(self):
        change = self.stage('rejected.txt', 'never apply')
        self.assertEqual(self.call('POST', f'/api/changes/{change}/reject', {})[0], 200)
        self.assertEqual(self.apply(change), 409)
        state = self.call('GET', '/api/state')[1]
        self.assertEqual(state['files'], [])
        self.assertEqual(state['snapshots'], [])

    def test_delete_restore_and_undo_creation(self):
        self.apply(self.stage('a.txt', 'keep'))
        self.assertEqual(self.apply(self.stage('a.txt', None)), 200)
        state = self.call('GET', '/api/state')[1]
        self.assertEqual(state['files'], [])
        for snap in state['snapshots']:
            change = self.call('POST', f'/api/snapshots/{snap["id"]}/restore', {})[1]['id']
            self.assertEqual(self.apply(change), 200)
        self.assertEqual(self.call('GET', '/api/state')[1]['files'], [])

    def test_token_host_and_path_boundaries(self):
        payload = {'path': 'a.txt', 'content': 'bad', 'title': 'Bad'}
        self.assertEqual(self.call('POST', '/api/changes', payload, {'X-Rewind-Token': ''})[0], 403)
        self.assertEqual(self.call('POST', '/api/changes', payload, {'Host': 'foreign.example'})[0], 403)
        for path in ['../escape', '/absolute', 'a/../escape', 'a//b', 'a\\b', 'a/']:
            self.assertEqual(self.call('POST', '/api/changes', {**payload, 'path': path})[0], 400)
        self.assertEqual(self.call('GET', '/api/state')[1]['changes'], [])

    def test_mac_case_and_unicode_collisions_are_rejected(self):
        self.apply(self.stage('Notes/Café.md', 'keep'))
        for path in ['notes/café.md', 'Notes/Cafe\u0301.md', 'NOTES', 'notes/CAFÉ.md/child']:
            self.assertEqual(self.apply(self.stage(path, 'collision')), 409, path)
        self.assertEqual(len(self.call('GET', '/api/state')[1]['files']), 1)

    def test_legacy_collision_blocks_export_without_deleting_data(self):
        with sqlite3.connect(self.database) as db:
            db.executemany('INSERT INTO files VALUES (?, ?)', [('README.md', 'first'), ('readme.md', 'second')])
        status, result = self.call('GET', '/api/export/workspace')
        self.assertEqual(status, 409)
        self.assertIn('collide', result['error'])
        self.assertEqual(len(self.call('GET', '/api/state')[1]['files']), 2)


    def test_health_reports_status_without_token(self):
        status, data = self.call('GET', '/api/health')
        self.assertEqual(status, 200)
        self.assertEqual(data['status'], 'ok')
        self.assertEqual(data['services'], {'ollama': False, 'comfyui': False})
        self.assertNotIn('token', data)

    def test_search_finds_paths_and_content_case_insensitively(self):
        self.apply(self.stage('notes/launch.md', '# Launch\nConfirm the RELEASE date.\n'))
        self.apply(self.stage('notes/other.md', 'Nothing relevant.\n'))
        status, data = self.call('GET', '/api/search?q=release')
        self.assertEqual(status, 200)
        self.assertEqual(
            [(m['path'], m['line']) for m in data['matches']],
            [('notes/launch.md', 2)],
        )
        self.assertIn('RELEASE', data['matches'][0]['snippet'])
        status, data = self.call('GET', '/api/search?q=LAUNCH')
        self.assertIn(('notes/launch.md', 0), [(m['path'], m['line']) for m in data['matches']])
        self.assertEqual(self.call('GET', '/api/search?q=')[0], 400)
        self.assertEqual(self.call('GET', '/api/search?q=' + 'x' * 101)[0], 400)


if __name__ == '__main__':
    unittest.main()

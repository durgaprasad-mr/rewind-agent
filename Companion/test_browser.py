"""Real Chromium UI checks; install playwright and Chromium to run."""
import os
import unittest
from zipfile import ZipFile
import test_workspace as workspace
try:
    from playwright.sync_api import sync_playwright, expect
except ImportError:
    sync_playwright = None

@unittest.skipIf(sync_playwright is None, 'Playwright is required for browser checks')
class BrowserIntegration(unittest.TestCase):
    stop = workspace.WorkspaceIntegration.stop
    call = workspace.WorkspaceIntegration.call

    def setUp(self):
        workspace.WorkspaceIntegration.setUp(self)
        self.playwright = sync_playwright().start()
        self.addCleanup(self.playwright.stop)
        options = {'headless': True}
        if os.environ.get('REWIND_TEST_CHROMIUM'):
            options['executable_path'] = os.environ['REWIND_TEST_CHROMIUM']
        self.browser = self.playwright.chromium.launch(**options)
        self.addCleanup(self.browser.close)
        self.page = self.browser.new_page(viewport={'width': 1440, 'height': 1000})
        self.errors = []
        self.page.on('pageerror', lambda error: self.errors.append(str(error)))
        self.page.goto(f'http://127.0.0.1:{self.port}')
        expect(self.page.locator('#file-count')).to_have_text('0')

    def test_import_review_edit_restore_and_download(self):
        p = self.page
        original = b'# Release\n\nVerify backups.\n'
        p.locator('#new-change').click()
        p.locator('#import-file').set_input_files({'name': 'release.md', 'mimeType': 'text/plain', 'buffer': original})
        expect(p.get_by_label('Proposed content')).to_have_value(original.decode())
        p.get_by_role('button', name='Stage for review').click()
        expect(p.get_by_label('Unified line diff')).to_contain_text('Verify backups.')
        self.assertEqual(self.call('GET', '/api/file/release.md')[0], 404)
        p.get_by_role('button', name='Apply change', exact=True).click()
        expect(p.locator('#file-count')).to_have_text('1')
        p.get_by_role('button', name='Files', exact=True).click()
        p.get_by_role('button', name='Edit', exact=True).click()
        p.get_by_label('Proposed content').fill('# Release\n\nChanged.\n')
        p.get_by_role('button', name='Stage for review').click()
        p.get_by_role('button', name='Apply change', exact=True).click()
        expect(p.locator('#snapshot-count')).to_have_text('2')
        p.get_by_role('button', name='Snapshots', exact=True).click()
        p.get_by_role('button', name='Stage restore').first.click()
        expect(p.get_by_label('Unified line diff')).to_contain_text('+Verify backups.')
        p.get_by_role('button', name='Apply change', exact=True).click()
        expect(p.locator('#snapshot-count')).to_have_text('3')
        with p.expect_download() as download:
            p.get_by_role('link', name='Export ZIP').click()
        with ZipFile(download.value.path()) as archive:
            self.assertEqual(archive.read('release.md'), original)
        self.assertEqual(self.errors, [])

    def test_desktop_and_phone_navigation_without_overflow(self):
        p = self.page
        for width in [1440, 390]:
            p.set_viewport_size({'width': width, 'height': 900})
            for name in ['Review queue', 'Files', 'Snapshots', 'Activity', 'Local agent', 'Media Studio', 'Media gallery']:
                p.get_by_role('button', name=name, exact=True).click()
                expect(p.locator('#heading')).not_to_be_empty()
                self.assertLessEqual(p.evaluate('document.documentElement.scrollWidth'), width)
        self.assertEqual(self.errors, [])

    def test_unavailable_services_are_explained_and_render_is_disabled(self):
        p = self.page
        p.get_by_role('button', name='Local agent', exact=True).click()
        expect(p.get_by_text('Could not reach Ollama.', exact=False)).to_be_visible()
        p.get_by_role('button', name='Media Studio', exact=True).click()
        expect(p.get_by_text('Start ComfyUI on this computer', exact=False)).to_be_visible()
        expect(p.get_by_role('button', name='Queue render')).to_be_disabled()
        self.assertEqual(self.errors, [])

    def test_media_studio_draft_survives_navigation_and_model_refresh(self):
        p = self.page
        caps = {'checkpoints': ['a.safetensors', 'b.safetensors'], 'video_missing': []}
        p.route('**/api/media/capabilities', lambda route: route.fulfill(json=caps))
        p.route('**/api/media/jobs', lambda route: route.fulfill(json={'jobs': []}))
        p.get_by_role('button', name='Media Studio', exact=True).click()
        p.get_by_label('Image checkpoint').select_option('b.safetensors')
        p.get_by_label('Prompt').fill('A lighthouse at dawn')
        p.get_by_label('Media type').select_option('video')
        p.get_by_label('Aspect ratio').select_option('portrait')
        p.get_by_label('Seed (optional)').fill('42')
        p.get_by_role('button', name='Files', exact=True).click()
        p.get_by_role('button', name='Media Studio', exact=True).click()
        expect(p.get_by_label('Prompt')).to_have_value('A lighthouse at dawn')
        expect(p.get_by_label('Media type')).to_have_value('video')
        expect(p.get_by_label('Aspect ratio')).to_have_value('portrait')
        expect(p.get_by_label('Seed (optional)')).to_have_value('42')
        p.get_by_label('Media type').select_option('image')
        expect(p.get_by_label('Image checkpoint')).to_have_value('b.safetensors')
        # Refreshing models revalidates the checkpoint without losing the draft.
        caps['checkpoints'] = ['c.safetensors']
        p.get_by_role('button', name='Refresh models', exact=True).click()
        expect(p.get_by_label('Image checkpoint')).to_have_value('c.safetensors')
        expect(p.get_by_label('Prompt')).to_have_value('A lighthouse at dawn')
        expect(p.get_by_text('your draft prompt was kept', exact=False)).to_be_visible()
        p.get_by_role('button', name='Clear draft', exact=True).click()
        expect(p.get_by_label('Prompt')).to_have_value('')
        expect(p.get_by_label('Media type')).to_have_value('image')
        expect(p.get_by_label('Aspect ratio')).to_have_value('wide')
        expect(p.get_by_label('Seed (optional)')).to_have_value('')
        self.assertEqual(self.errors, [])

    def test_cancel_queued_render_from_card(self):
        p = self.page
        job = {'id': 'a' * 32, 'kind': 'image', 'prompt': 'A cat', 'seed': 1,
               'created': '2026-12-18T00:00:00+00:00', 'output': None, 'status': None}
        p.route('**/api/media/capabilities',
                lambda route: route.fulfill(json={'checkpoints': ['a.safetensors'], 'video_missing': []}))

        def job_route(route):
            if route.request.url.endswith('/cancel'):
                route.fulfill(json={'id': job['id'], 'status': 'cancelled'})
            else:
                route.fulfill(json={'id': job['id'], 'kind': 'image', 'seed': 1, 'status': 'queued'})

        p.route('**/api/media/jobs/**', job_route)
        p.route('**/api/media/jobs', lambda route: route.fulfill(json={'jobs': [job]}))
        p.get_by_role('button', name='Media Studio', exact=True).click()
        expect(p.get_by_role('button', name='Cancel render', exact=True)).to_be_visible()
        p.get_by_role('button', name='Cancel render', exact=True).click()
        expect(p.locator('.render-card .tag')).to_have_text('cancelled')
        expect(p.get_by_role('button', name='Cancel render', exact=True)).to_have_count(0)
        self.assertEqual(self.errors, [])

    def test_model_wording_cannot_hide_the_actual_proposal_outcome(self):
        p = self.page
        p.route('**/api/agent/models', lambda route: route.fulfill(json={'models': ['test:local']}))
        p.route('**/api/agent/chat', lambda route: route.fulfill(json={'reply': 'Added the requested line.', 'changes': []}))
        p.get_by_role('button', name='Local agent', exact=True).click()
        p.get_by_label('Ollama model').select_option('test:local')
        p.get_by_label('Message to local agent').fill('Add a line to a file')
        p.get_by_role('button', name='Propose edits', exact=True).click()
        expect(p.locator('.proposal-outcome')).to_contain_text('No file edits were staged.')
        self.assertEqual(self.call('GET', '/api/state')[1]['files'], [])
        p.unroute('**/api/agent/chat')
        p.route('**/api/agent/chat', lambda route: route.fulfill(json={'reply': 'Added the requested line.', 'changes': [{'id': 1, 'path': 'a.txt'}]}))
        p.get_by_label('Message to local agent').fill('Try again')
        p.get_by_role('button', name='Propose edits', exact=True).click()
        expect(p.locator('.proposal-outcome').last).to_contain_text('A proposal changes no files until approved.')

if __name__ == '__main__':
    unittest.main()

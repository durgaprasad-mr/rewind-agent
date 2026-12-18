"""Launch the packaged app on a disposable Mac runner and read its live setup state.

Does not grant permissions, configure accounts, or claim interactive UI coverage.
"""
import argparse
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('--output', type=Path, default=Path('dist/native-smoke'))
    args = parser.parse_args()
    if sys.platform != 'darwin':
        raise SystemExit('This smoke check requires macOS.')
    args.output.mkdir(parents=True, exist_ok=True)
    subprocess.run(['ditto', '-x', '-k', str(args.archive.resolve()), str(args.output.resolve())], check=True)
    app = args.output.resolve() / 'Rewind Agent.app'
    with (app / 'Contents/Info.plist').open('rb') as source:
        info = plistlib.load(source)
    assert info['CFBundleIdentifier'] == 'io.github.durgaprasadmr.rewind'
    binary = app / 'Contents/MacOS' / info['CFBundleExecutable']
    cli = app / 'Contents/MacOS/rewind-cli'
    subprocess.run([str(cli), '--help'], check=True, capture_output=True, text=True, timeout=15)
    with (args.output / 'app.log').open('w') as log:
        process = subprocess.Popen([str(binary)], stdout=log, stderr=log)
        try:
            deadline = time.monotonic() + 60
            status = None
            while time.monotonic() < deadline:
                if process.poll() is not None:
                    raise RuntimeError(f'App exited during startup: {process.returncode}. See app.log.')
                result = subprocess.run([str(cli), 'status', '--json', '--no-refresh'],
                                        capture_output=True, text=True, timeout=10)
                if result.returncode in (0, 2):
                    try:
                        candidate = json.loads(result.stdout)
                    except ValueError:
                        candidate = None
                    if isinstance(candidate, dict) and candidate.get('capabilities'):
                        status = candidate
                        break
                time.sleep(1)
            if status is None:
                raise RuntimeError('The running app did not publish a readable setup status within 60 seconds.')
            time.sleep(5)
            if process.poll() is not None:
                raise RuntimeError('App exited after publishing setup status.')
            (args.output / 'setup-status.json').write_text(json.dumps(status, indent=2) + '\n')
            report = {'bundle_id': info['CFBundleIdentifier'], 'app_version': info['CFBundleShortVersionString'],
                      'launched': True, 'cli_status_readable': True,
                      'capabilities': len(status['capabilities']),
                      'interactive_permissions_tested': False, 'media_render_tested': False}
            (args.output / 'result.json').write_text(json.dumps(report, indent=2) + '\n')
            print(json.dumps(report))
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Native QA: loopback model download, cancellation, verification and removal."""
import json
import re
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import engine_settings_checks as engine
import session_checks as qa

OUT = qa.QA / 'model-downloads'
FILE = qa.FILES / 'Models/Whisper/qa-fixture.bin'
SIZE = 8_388_608
WHISPER = {'connectionID': '718EA428-8F3C-4A06-A00A-000000000002', 'model': 'small'}
DETAILS = 'Details for Whisper · Small (multilingual)'


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != '/model':
            self.send_error(404)
            return
        self.server.transfers.append('started')
        n = len(self.server.transfers)
        self.send_response(200)
        self.send_header('Content-Length', SIZE)
        self.end_headers()
        block = bytes(131_072) if n <= 2 else b'x' * 131_072
        try:
            for _ in range(SIZE // len(block)):
                self.wfile.write(block)
                time.sleep(.09 if n <= 2 else .015)
        except (BrokenPipeError, ConnectionResetError):
            self.server.cancelled.set()

    def log_message(self, *args):
        pass


def open_engines():
    engine.press('settings.section.engines')
    engine.see('Built-in', 'Whisper · Small')


def progress_text():
    page = engine.tree()
    return next((line.strip() for line in page.splitlines() if re.search(r' of .* · .* left', line)), '')


def main():
    assert not FILE.exists(), 'Do not overwrite an existing fixture'
    OUT.mkdir(parents=True, exist_ok=True)
    before_folder = set(FILE.parent.iterdir())
    qa.stop()
    settings = engine.fixture()
    settings['shortcuts'][1]['primary'] = WHISPER
    engine.write_settings(settings)
    with ThreadingHTTPServer(('127.0.0.1', 0), Fixture) as server:
        server.transfers = []
        server.cancelled = threading.Event()
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            subprocess.run(['open', '--env', f'SYLLAROUTE_QA_MODEL_PORT={server.server_port}', str(qa.APP)], check=True)
            engine.wait_for_launch()
            open_engines()
            engine.see('Download required')
            assert not server.transfers
            # Check Apple presentation without making or releasing a system reservation.
            engine.press('Details for Apple Speech · Standard')
            apple = engine.see('Start here for English or French.', 'Ready offline')
            (OUT / 'apple-details.ax.txt').write_text(apple)
            qa.activate(qa.ID)
            qa.tool('key', 53, 0, 90)
            qa.wait(lambda: 'Start here for English or French.' not in engine.tree(), 'Apple details did not close')
            engine.press('model.download.small')
            engine.see('Cancel Download')
            first = qa.wait(progress_text, 'No measured transfer counts')
            measured = qa.wait(lambda: (p := progress_text()) and p != first and p, 'Bytes did not advance')
            print('Measured progress:', first, '→', measured, flush=True)

            engine.press('settings.section.workflows')
            engine.press('Edit Fixed QA')
            engine.choose('workflow.language', 'Turkish')
            engine.see('Cancel Download', 'Turkish', 'About')
            assert len(server.transfers) == 1, 'A second language started a second transfer'
            (OUT / 'transfer-editor.ax.txt').write_text(engine.tree())
            engine.press('model.cancel.small')
            engine.see('Download required')
            assert server.cancelled.wait(4), 'Cancel did not stop the network transfer'
            assert not FILE.exists() and set(FILE.parent.iterdir()) == before_folder
            assert 'Download failed' not in engine.tree()
            engine.press('Cancel')
            print('Cancelled the same transfer from the Turkish workflow editor; no failed status or model file.', flush=True)

            open_engines()
            engine.press('model.download.small')
            qaverify = engine.see('Verifying model…')
            (OUT / 'verifying.ax.txt').write_text(qaverify)
            assert not FILE.exists(), 'Model was installed before verification finished'
            qa.wait(lambda: FILE.is_file() and 'Download required' not in engine.tree() and 'Verifying model…' not in engine.tree(),
                    'Download did not install', 7)
            assert FILE.stat().st_size == SIZE and len(server.transfers) == 2
            engine.press(DETAILS)
            engine.see('Remove Download…', 'Ready offline')
            engine.press('model.remove.small')
            engine.see('Remove Whisper Small download?', 'Workflows keep their model choice')
            confirmation = engine.tree()
            (OUT / 'remove-confirmation.ax.txt').write_text(confirmation)
            qa.activate(qa.ID)
            engine.press('model.confirmRemove')
            qa.wait(lambda: not FILE.exists(), 'Confirmed removal left the file')
            engine.see('Download required')
            engine.press('settings.section.workflows')
            engine.see('Primary: Download required')
            assert engine.settings()['shortcuts'][1]['primary'] == WHISPER
            assert set(FILE.parent.iterdir()) == before_folder
            print('Retry verified and installed the fixture; confirmed removal refreshed its workflow warning without changing the saved route.', flush=True)

            open_engines()
            engine.press('model.download.small')
            engine.see('Verifying model…')
            engine.see('Download failed', 'Retry Download')
            assert not FILE.exists() and set(FILE.parent.iterdir()) == before_folder
            print('A same-size corrupt response failed SHA-256 and was not installed.', flush=True)
        finally:
            qa.stop()
            server.shutdown()
            FILE.unlink(missing_ok=True)


if __name__ == '__main__':
    main()

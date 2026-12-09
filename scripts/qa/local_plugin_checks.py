#!/usr/bin/env python3
"""Exercise signed local releases and real reviewed weights in the isolated QA app.

Usage: clean QA profile (including Models); supply --plugin PACKAGE_DIR=MODEL_DIRECTORY
for each release. The HTTP fixture only serves the exact pinned model data from disk.
"""
import argparse
import json
import re
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import engine_settings_checks as engine
import session_checks as qa

OUT = qa.QA / 'official-catalog'
WHISPER = {'connectionID': '718EA428-8F3C-4A06-A00A-000000000002', 'model': 'small'}
DEFINITIONS = {
    'aa5b5f2d-069d-4517-b4e9-51379af85bf7': 'parakeet/model-files.json',
    '61d6bab4-98bc-406a-b0fe-698df6d58419': 'cohere-local/cohere-model-files.json',
}


def take(code=18):
    qa.activate(qa.TEXT)
    start = qa.key(code, hold=110)
    qa.event('recording', start)
    qa.key(code, hold=110)
    return qa.wait(lambda: next((event for event in qa.events(start) if event['event'] == 'result'), None),
                   'No dictation result', timeout=65)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--plugin', action='append', required=True)
    parser.add_argument('--wav', type=Path, required=True)
    parser.add_argument('--app', type=Path, default=qa.APP)
    parser.add_argument('--transcript', required=True, help='Case-insensitive regexp expected in each real take')
    args = parser.parse_args()
    qa.APP = args.app.resolve()
    entries = []
    payloads = {}
    assets = {}
    for spec in args.plugin:
        package, weights = map(Path, spec.split('=', 1))
        entry, = json.loads((package / 'qa-catalog.json').read_bytes())['plugins']
        entries.append(entry)
        identifier, version = entry['id'], entry['version']
        name = f'{identifier}-{version}-arm64'
        payloads[f'/releases/download/plugin-{identifier}-v{version}/{name}'] = package / name
        for asset in json.loads((qa.ROOT / 'PluginRegistry/plugins' / DEFINITIONS[identifier]).read_bytes()):
            path = weights / asset['path']
            assert path.stat().st_size == asset['bytes'], path
            assets[f'/models/{identifier}/{asset["path"]}'] = path

    flags = {'model': 'slow', 'catalog': True}
    transfers = []
    downloads = []

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *unused):
            pass

        def do_GET(self):
            if self.path == '/catalog.json' and flags['catalog']:
                data = json.dumps({'schemaVersion': 1, 'plugins': entries}).encode()
                self.send_response(200)
                self.send_header('Content-Length', len(data))
                self.end_headers()
                self.wfile.write(data)
                return
            source = payloads.get(self.path) or assets.get(self.path)
            if source is None:
                self.send_error(503)
                return
            is_model = self.path in assets
            state = flags['model'] if is_model else 'valid'
            (transfers if is_model else downloads).append(self.path)
            self.send_response(200)
            self.send_header('Content-Length', source.stat().st_size)
            self.end_headers()
            try:
                with source.open('rb') as handle:
                    first = True
                    while chunk := handle.read(524288):
                        if first and state == 'corrupt':
                            chunk = bytes([chunk[0] ^ 1]) + chunk[1:]
                        first = False
                        self.wfile.write(chunk)
                        if state == 'slow':
                            time.sleep(.3)
            except (BrokenPipeError, ConnectionResetError):
                pass

    saved = engine.fixture()
    saved['connections'] = []
    saved['shortcuts'] = [saved['shortcuts'][0], dict(saved['shortcuts'][1], primary=WHISPER, enabled=True)]
    saved['shortcuts'][1].pop('primaryPermission', None)
    engine.write_settings(saved)
    qa.EVIDENCE = OUT / 'local-model-events'
    qa.EVIDENCE.mkdir(parents=True, exist_ok=True)
    document = qa.open_disposable_document()
    managed = qa.FILES / 'Models/Plugins'
    with ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            subprocess.run(['open', '--env', f'SYLLAROUTE_QA_CATALOG_PORT={server.server_port}',
                            '--env', f'SYLLAROUTE_QA_MODEL_ASSET_PORT={server.server_port}',
                            '--env', f'SYLLAROUTE_QA_EVIDENCE={qa.EVIDENCE}',
                            '--env', f'SYLLAROUTE_QA_WAV={args.wav.resolve()}', str(qa.APP)], check=True)
            engine.wait_for_launch()
            result = take(19)
            assert 'Whisper' in result['route'] and result['text'], result
            print('A saved legacy route still transcribed with the cached Whisper file.', flush=True)
            qa.activate(qa.ID)
            engine.press('settings.section.engines')
            engine.see('Legacy model storage', 'Ready offline')
            engine.press('settings.section.plugins')
            for index, entry in enumerate(entries):
                identifier = entry['id']
                model, = entry['models']
                name = entry['name']
                engine.press('plugins.tab.discover')
                if index and 'catalog.retry' in engine.tree():
                    engine.press('catalog.retry')
                store = engine.see(name, 'Official', 'On-device')
                (OUT / 'local-discover.ax.txt').write_text(store)
                review = f'catalog.review.{identifier.upper()}'
                before = len(downloads), len(transfers)
                engine.press(review)
                engine.see('Audio destination', 'On this Mac')
                assert before == (len(downloads), len(transfers))
                engine.press('catalog.confirmInstall')
                action = f'model.download.{model}'
                engine.see('Installed Plugins', action)
                assert len(downloads) == before[0] + 1 and len(transfers) == before[1]
                if index == 0:
                    engine.press(action)
                    engine.see(f'model.cancel.{model}')
                    engine.press(f'model.cancel.{model}')
                    engine.see(action)
                    assert not (managed / identifier).exists()
                    flags['model'] = 'corrupt'
                    engine.press(action)
                    qa.wait(lambda: 'integrity check' in engine.tree(), 'Corrupt model was not rejected', timeout=70)
                    assert not (managed / identifier).exists()
                    print('Install did not download models. Cancel and same-size model corruption left nothing ready.', flush=True)
                flags['model'] = 'valid'
                engine.press(action)
                qa.wait(lambda: 'Ready offline' in engine.tree(), 'Verified model did not become ready', timeout=120)
                installed = next(c for c in engine.settings()['connections'] if c['manifest']['id'] == identifier)
                assert (managed / identifier).is_dir()
                engine.press('settings.section.workflows')
                engine.press('Edit Apple QA')
                engine.choose('workflow.primary', f'{name} · {model}')
                engine.see('Ready offline', 'Save Workflow')
                qa.activate(qa.ID)
                try:
                    engine.press('Save Workflow')
                except subprocess.CalledProcessError:
                    qa.tool('click', qa.ID, 'Save Workflow')
                engine.see(f'Primary: {name} · {model}')
                count = len(transfers), len(downloads)
                flags['catalog'] = False
                result = take()
                assert name in result['route'] and re.search(args.transcript, result['text'], re.I), result
                assert (len(transfers), len(downloads)) == count
                if result['inserted']:
                    assert re.search(args.transcript, qa.text(), re.I), qa.text()
                else:
                    # A focus change during inference can intentionally prevent insertion.
                    # The controller's exact result and route still prove local transcription.
                    print('The app retained the result because the insertion target was no longer safe.', flush=True)
                print(f'{name} transcribed real speech without any catalog or model requests: {result["text"]}', flush=True)
                qa.activate(qa.ID)
                engine.press('settings.section.plugins')
                engine.press('plugins.tab.installed')
                engine.see(f'officialModel.remove.{model}')
                engine.press(f'officialModel.remove.{model}')
                engine.see('Workflows keep their model choice')
                engine.press('officialModel.confirmRemove')
                engine.see(action)
                assert not (managed / identifier).exists()
                assert engine.settings()['shortcuts'][0]['primary']['connectionID'] == installed['id']
                assert not list(managed.glob('.staging-*'))
                flags['catalog'] = True
            assert engine.settings()['shortcuts'][1]['primary'] == WHISPER
            assert len(downloads) == len(entries)
            print('Removed both model downloads without changing workflow assignments.', flush=True)
        except BaseException:
            (OUT / 'local-failure.ax.txt').write_text(engine.tree())
            raise
        finally:
            qa.stop()
            qa.tool('close', qa.TEXT, document.name, check=False)
            document.unlink(missing_ok=True)


if __name__ == '__main__':
    main()

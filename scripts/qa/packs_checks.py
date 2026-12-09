#!/usr/bin/env python3
"""Check built-in pack UI, offline Apple dictation, and non-Apple request isolation."""
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

import session_checks as qa

DATA_AI = 'F3454CA0-F64A-425C-87AA-E9C7F68228F8'
DESIGN = 'C31D1753-7CDE-4F11-8858-2A7F20370959'
BUNDLED = ['C8157C17-4075-4539-9157-6CAA4C1F4C44', '7BD1EA18-E225-4987-884C-CA877B5E50A1',
           '3F90A2C9-085A-43A8-9E5E-C752AB8F9D77', DATA_AI, DESIGN]
IMPORTED = '2F137F0D-34B7-4A35-96FA-033878540C45'
POLICY = '(version 1) (allow default) (deny network*)'
SETTINGS = qa.FILES / 'Settings.json'


def seed(*arguments, configure):
    qa.stop()
    subprocess.run([sys.executable, qa.ROOT / 'scripts/qa/seed_settings.py',
                    '--recording-mode', 'holdToTalk', *map(str, arguments)], check=True)
    document = json.loads(SETTINGS.read_text())
    configure(document)
    SETTINGS.write_text(json.dumps(document))


def settings(*, offline=False):
    if offline:
        process = subprocess.Popen(['/usr/bin/sandbox-exec', '-p', POLICY, qa.APP / 'Contents/MacOS' / qa.APP.stem],
                                   env={**os.environ, 'SYLLAROUTE_QA_WAV': str(qa.VOICE),
                                        'SYLLAROUTE_QA_EVIDENCE': str(qa.EVIDENCE)})
    else:
        qa.reopen(environment=True)
        process = None
    qa.wait(lambda: 'Settings' in qa.tool('windows', qa.ID, check=False), 'Settings did not appear')
    return process


def dump():
    return qa.tool('dump', qa.ID, 17).split('AXMenuBar')[0]


def section(name):
    qa.activate(qa.ID)
    qa.tool('perform', qa.ID, f'settings.section.{name}')


def preview_and_enable():
    section('dictionary')
    toggle = lambda pack: f'dictionary.pack.{pack}.enable'
    qa.wait(lambda: all(qa.tool('state', qa.ID, toggle(pack), check=False) == '0' for pack in BUNDLED), 'Five disabled starter packs not shown')
    qa.tool('perform', qa.ID, f'dictionary.pack.{DATA_AI}.preview')
    qa.wait(lambda: 'LanceDB' in dump(), 'Pack preview did not show actual entries')
    qa.tool('perform', qa.ID, 'Done')
    qa.tool('perform', qa.ID, toggle(DATA_AI))
    qa.wait(lambda: DATA_AI in (json.loads(SETTINGS.read_text())['dictionary'].get('enabledBuiltInPackIDs') or []), 'Pack state was not saved')
    qa.stop()
    settings()
    section('dictionary')
    qa.wait(lambda: qa.tool('state', qa.ID, toggle(DATA_AI), check=False) == '1', 'Pack did not stay enabled across relaunch')
    print('Built-in pack names, all-off initial state, real preview, and persisted enable verified.', flush=True)

    qa.tool('perform', qa.ID, toggle(DESIGN))
    qa.wait(lambda: qa.tool('state', qa.ID, toggle(DESIGN), check=False) == '1', 'Design pack did not enable')
    shortcut = json.loads(SETTINGS.read_text())['shortcuts'][0]['id'].upper()
    section('workflows')
    qa.tool('perform', qa.ID, f'shortcut.edit.{shortcut}')
    qa.wait(lambda: 'shortcut.useAllPacks' in dump(), 'Per-shortcut pack control not shown')
    qa.tool('perform', qa.ID, 'shortcut.useAllPacks')
    qa.tool('perform', qa.ID, f'shortcut.pack.{DESIGN}')
    qa.tool('perform', qa.ID, 'Save Workflow')
    qa.wait(lambda: json.loads(SETTINGS.read_text())['shortcuts'][0].get('packIDs') == [DATA_AI], 'Shortcut pack subset was not saved')
    print('Per-shortcut subset chosen and saved using the actual Settings editor.', flush=True)


def setup(document, *, use_dictionary=True, subset=None, personal=(), imported=False):
    first, second = document['shortcuts']
    first.update(primary={**first['primary'], 'model': 'dictation'}, useDictionary=use_dictionary, packIDs=subset)
    if second['primary']['model'] == 'fixed-reply':
        second['primary'] = dict(first['primary'])
        second.update(useDictionary=use_dictionary, packIDs=[DESIGN])
    dictionary = document['dictionary']
    dictionary.update(words=list(personal), enabledBuiltInPackIDs=[DATA_AI, DESIGN])
    if imported:
        dictionary['packs'] = [dict(id=IMPORTED, name='QA Imported', words=['Example term'], corrections=[], enabled=True)]


def run_take(code, *, count, offline=True):
    process = settings(offline=offline)
    try:
        qa.tool('close', qa.ID)
        qa.wait(lambda: qa.running().endswith(' 1'), 'Settings did not close')
        qa.activate(qa.TEXT)
        original = qa.text()
        start = qa.key(code)
        result = qa.event('result', start)
        assert result['inserted'] and qa.text() == original + result['text'], result
        if count is not None:
            assert qa.event('appleHints', start)['count'] == count
        else:
            assert not any(e['event'] == 'appleHints' for e in qa.events(start))
        qa.no_working_wav()
        return result['text']
    finally:
        qa.stop()
        if process is not None:
            process.wait(timeout=6)


def contextual():
    if subprocess.run(['/usr/bin/sandbox-exec', '-p', POLICY, '/usr/bin/curl', '-fsSI', '--max-time', '4', 'https://developer.apple.com'],
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
        raise AssertionError('QA profile did not block network access')
    seed(configure=lambda doc: setup(doc, use_dictionary=False))
    off = run_take(18, count=0)
    seed(configure=lambda doc: setup(doc, subset=[DATA_AI]))
    on = run_take(18, count=18)
    design = run_take(19, count=18)
    assert on != off or design != off, (off, on, design)
    assert 'lancedb' in on.lower() and 'penpot' in design.lower(), (on, design)
    seed(configure=lambda doc: setup(doc, personal=(f'Artificial QA term {i}' for i in range(120)), imported=True))
    run_take(18, count=100)
    print(f'Offline Apple raw text with dictionary off: {off}\nData & AI only: {on}\nDesign only: {design}\nThe native route also capped 120+ candidates at 100.', flush=True)


def no_leak():
    directory = qa.QA / 'packs-api'
    directory.mkdir(exist_ok=True)
    (directory / 'port').unlink(missing_ok=True)
    server = subprocess.Popen([sys.executable, qa.ROOT / 'scripts/qa/api_fixture.py', directory])
    path = directory / 'requests.jsonl'
    try:
        def configure(document):
            setup(document, personal=['QA_PRIVATE_TERM'])
        port = qa.wait(lambda: (directory / 'port').read_text() if (directory / 'port').exists() else None, 'Loopback API did not start')
        seed('--primary-endpoint', f'http://127.0.0.1:{port}/v1/test', configure=configure)
        start = time.time()
        run_take(19, count=None, offline=False)
        calls = [record for row in path.read_text().splitlines() if (record := json.loads(row))['at'] >= start]
        assert len(calls) == 1 and calls[0]['wav'] and calls[0]['model'] and not calls[0]['hasVocabulary'], calls
    finally:
        server.terminate()
        server.wait(timeout=6)

    verifier = qa.EVIDENCE / 'verify-plugin.py'
    verifier.write_text('''#!/usr/bin/python3
import json, sys
request = json.loads(sys.stdin.readline())
assert set(request) == {'version', 'audioPath', 'language', 'model', 'settings'}, request.keys()
assert 'QA_PRIVATE_TERM' not in json.dumps(request)
assert request['settings'] == {}
print(json.dumps({'version': 1, 'text': 'Plugin input verified.'}))
''')
    verifier.chmod(0o700)
    try:
        def configure_plugin(document):
            setup(document, personal=['QA_PRIVATE_TERM'])
            document['shortcuts'][1]['primary'] = dict(connectionID=document['connections'][0]['id'], model='fixed-reply')
        seed('--plugin', verifier, configure=configure_plugin)
        assert run_take(19, count=None, offline=True) == 'Plugin input verified.'
    finally:
        verifier.unlink(missing_ok=True)
    print('Live loopback API body and executable plugin JSON both exclude vocabulary.', flush=True)


def main():
    qa.EVIDENCE = qa.QA / 'packs-evidence'
    qa.EVIDENCE.mkdir(exist_ok=True)
    qa.VOICE = qa.EVIDENCE / 'technical.wav'
    subprocess.run(['say', '-v', 'Eddy (English (US))', '-r', '145', '--file-format=WAVE',
                    '--data-format=LEI16@16000', '-o', qa.VOICE,
                    'I deployed Svelte Kit with Vite and tested Lance D B. The design uses Penpot and design tokens.'], check=True)
    document = qa.open_disposable_document()
    try:
        seed(configure=lambda _: None)
        settings()
        preview_and_enable()
        contextual()
        no_leak()
    finally:
        qa.stop()
        qa.tool('close', qa.TEXT, document.name, check=False)
        document.unlink(missing_ok=True)
        qa.VOICE.unlink(missing_ok=True)


if __name__ == '__main__':
    main()

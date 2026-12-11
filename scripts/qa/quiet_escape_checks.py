#!/usr/bin/env python3
"""One native smoke session for the Engines split and quiet cancellation."""
import json
import subprocess
import sys
import time
import uuid

import engine_settings_checks as engine
import session_checks as qa

WORK = qa.QA / 'quiet-escape'
ESC = 53
INDICATOR = 'ExactWhisper Dictation'


def quiet(start):
    qa.wait(lambda: INDICATOR not in qa.tool('windows', qa.ID), 'Cancellation left the indicator visible', 2)
    qa.event('cancelled', start)
    qa.no_working_wav()
    unexpected = [e for e in qa.events(start) if e['event'] in ('result', 'saved', 'notSaved') or
                  e.get('title', '').lower().startswith(('cancel', 'retry cancel'))]
    assert not unexpected, unexpected


def start_toggle(code=19):
    start = qa.key(code, hold=100)
    qa.event('recording', start)
    qa.wait(lambda: INDICATOR in qa.tool('windows', qa.ID), 'Recording indicator missing')
    return start


def cancellation(port):
    endpoint = f'http://127.0.0.1:{port}/v1'
    saved = engine.fixture(('--primary-endpoint', endpoint + '/primary', '--backup', 'api', '--backup-endpoint', endpoint + '/backup'))
    saved['shortcuts'][0]['recordingMode'] = 'holdToTalk'
    engine.write_settings(saved)
    engine.launch()
    qa.wait(lambda: 'Current dictation' not in engine.tree(), 'Live status stayed visible')
    engine.press('settings.section.general')
    engine.see('Escape cancels dictation')
    engine.press('settings.section.workflows')
    assert 'escapeCancelsDictation' not in saved
    clip = qa.tool('clip')

    # Idle Escape works normally in Settings. Reuse this sheet to check pass-through later.
    engine.press('Edit Apple QA')
    engine.see('Save Workflow')
    qa.activate(qa.ID)
    qa.tool('key', ESC, 0, 100)
    qa.wait(lambda: 'Save Workflow' not in engine.tree(), 'Idle Escape did not close the editor')

    # An existing Recovery take must survive the cancellation of other dictations and its own retry.
    take_id = str(uuid.uuid4())
    take = qa.FILES / 'Recovery' / take_id
    take.mkdir(parents=True)
    (take / 'Recording.wav').write_bytes(qa.VOICE.read_bytes())
    now = time.time() - 978307200  # Swift Date reference epoch
    (take / 'Take.json').write_text(json.dumps({'id': take_id, 'createdAt': now, 'expiresAt': now + 600,
                                             'routeName': 'Primary QA API', 'shortcut': saved['shortcuts'][1]}))
    recovery_before = (take / 'Take.json').read_bytes()

    # Keep an existing result, then cancel push-to-talk with its modifiers still held in another app.
    qa.activate(qa.TEXT)
    original = qa.event('result', qa.key(18))['text']
    pasted = qa.text()
    assert original and original in pasted
    start = time.time()
    qa.tool('down', 18, qa.FLAGS)
    try:
        qa.event('recording', start)
        qa.wait(lambda: INDICATOR in qa.tool('windows', qa.ID), 'Hold indicator missing')
        qa.tool('down', ESC, qa.FLAGS)
        qa.tool('repeatKey', ESC, qa.FLAGS)
        qa.tool('up', ESC, qa.FLAGS)
    finally:
        qa.tool('up', 18, qa.FLAGS)
    quiet(start)
    assert qa.tool('front') == qa.TEXT and qa.text() == pasted and qa.tool('clip') == clip
    print('Default Escape cancelled a held chord in the foreground TextEdit flow, including repeat and release.')

    # Start/stop capture, then cancel during fallback. The fixture still tries its delayed response.
    qa.configuration(primary={'status': 503, 'delay': 0.6}, backup={'text': 'Must not paste', 'delay': 2.0})
    start = start_toggle()
    qa.key(19)
    qa.event('fallback', start)
    qa.wait(lambda: [r for r in qa.requests(start) if r['route'] == 'backup'], 'Backup request did not start')
    qa.tool('key', ESC, 0, 100)
    quiet(start)
    # Paste Last uses the previous successful result, not the late backup result.
    repeat = qa.key(20)
    qa.event('repeat', repeat)
    assert qa.text() == pasted + original and qa.tool('clip') == clip

    qa.configuration(primary={'status': 503, 'delay': 1.0})
    qa.activate(qa.ID)
    engine.press('settings.section.recovery')
    engine.see('Retry')
    start = time.time()
    engine.press('Retry')
    qa.wait(lambda: qa.requests(start), 'Recovery retry did not reach the fixture')
    qa.tool('key', ESC, 0, 100)
    quiet(start)
    assert qa.takes() == [take / 'Take.json'] and (take / 'Take.json').read_bytes() == recovery_before
    print('Escape hid processing/fallback quietly, preserved Paste Last and existing Recovery, and ignored the cancelled reply.')

    engine.press('settings.section.general')
    qa.tool('click', qa.ID, 'general.escapeCancelsDictation')
    qa.wait(lambda: engine.settings().get('escapeCancelsDictation') is False, 'Escape switch did not persist')
    engine.press('settings.section.workflows')
    engine.press('Edit Apple QA')
    start = start_toggle()
    qa.tool('key', ESC, 0, 100)
    qa.wait(lambda: 'Save Workflow' not in engine.tree(), 'Disabled Escape failed to reach the editor')
    assert INDICATOR in qa.tool('windows', qa.ID), 'Disabled Escape cancelled the take'
    qa.tool('click', qa.ID, 'Cancel')
    quiet(start)
    assert qa.takes() == [take / 'Take.json'] and qa.tool('clip') == clip
    print('Disabled Escape passed through during recording; clicking the indicator cancelled without a message.')


if __name__ == '__main__':
    qa.EVIDENCE = WORK / 'events'
    qa.API_DIR = WORK / 'loopback'
    qa.LOG = qa.API_DIR / 'requests.jsonl'
    qa.CONFIG = qa.API_DIR / 'config.json'
    qa.EVIDENCE.mkdir(parents=True, exist_ok=True)
    qa.API_DIR.mkdir(parents=True, exist_ok=True)
    port_file = qa.API_DIR / 'port'
    port_file.unlink(missing_ok=True)
    qa.LOG.unlink(missing_ok=True)
    document = qa.open_disposable_document()
    with subprocess.Popen([sys.executable, str(qa.ROOT / 'scripts/qa/api_fixture.py'), str(qa.API_DIR)]) as server:
        try:
            port = qa.wait(lambda: port_file.read_text() if port_file.exists() else None, 'API fixture did not start')
            engine.assignments_and_current()
            engine.missing_model()
            cancellation(port)
        finally:
            qa.stop()
            server.terminate()
            server.wait(timeout=5)
            qa.tool('close', qa.TEXT, document.name, check=False)
            document.unlink(missing_ok=True)

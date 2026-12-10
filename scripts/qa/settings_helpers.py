"""Shared native QA helpers for isolated Settings scenarios."""
import json
import os
import subprocess
import sys

import session_checks as qa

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
    qa.require_desktop()
    if offline:
        process = subprocess.Popen(['/usr/bin/sandbox-exec', '-p', POLICY, qa.APP / 'Contents/MacOS' / qa.APP.stem],
                                   env={**os.environ, 'EXACTWHISPER_QA_WAV': str(qa.VOICE),
                                        'EXACTWHISPER_QA_EVIDENCE': str(qa.EVIDENCE)})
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


def run_take(code, *, offline=True):
    process = settings(offline=offline)
    try:
        qa.tool('close', qa.ID)
        qa.wait(lambda: qa.running().endswith(' 1'), 'Settings did not close')
        qa.activate(qa.TEXT)
        original = qa.text()
        start = qa.key(code)
        result = qa.event('result', start)
        assert result['inserted'] and qa.text() == original + result['text'], result
        qa.no_working_wav()
        return result['text']
    finally:
        qa.stop()
        if process is not None:
            process.wait(timeout=6)

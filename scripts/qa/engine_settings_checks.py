#!/usr/bin/env python3
"""Real Settings flow with signed QA app, fictional routes, and a disposable profile snapshot."""
import hashlib
import json
import subprocess
import sys
import time

import seed_settings as seed
import session_checks as qa

PATH = qa.FILES / 'Settings.json'
QA_ENV = qa.QA / 'engines'


def tree():
    return qa.tool('dump', qa.ID, 20, check=False).split('AXMenuBar')[0]


def see(*needles):
    def match():
        current = tree()
        return current if all(s in current for s in needles) else None
    return qa.wait(match, f'Expected {needles}, got {tree()}')


def press(name):
    # Programmatic NSRunningApplication activation can become stale if another
    # app takes focus. AXPress does not depend on pointer position.
    qa.tool('perform', qa.ID, name)


def choose(picker, option):
    try:
        qa.tool('choose', qa.ID, picker, option)
    except subprocess.CalledProcessError as error:
        raise AssertionError((error.stderr, error.stdout, tree())) from error


def settings():
    return json.loads(PATH.read_text())


def write_settings(value):
    PATH.write_text(json.dumps(value))


def fixture(extra=()):
    qa.stop()
    subprocess.run([sys.executable, str(qa.ROOT / 'scripts/qa/seed_settings.py'), '--recording-mode', 'pressStartStop', *extra], check=True)
    return settings()


def wait_for_launch():
    qa.wait(lambda: 'Syllaroute Settings' in qa.tool('windows', qa.ID, check=False), 'QA Settings missing')
    see('settings.section.engines')


def launch():
    qa.reopen(environment=True)
    wait_for_launch()


def record_toggle(code=18):
    return qa.key(code, hold=100)


def assignments_and_current():
    saved = fixture()
    saved['shortcuts'][1]['enabled'] = False
    write_settings(saved)
    launch()
    press('settings.section.engines')
    current = see('Built-in', 'Apple Speech', 'Standard', 'Extended Languages', 'Whisper', 'Fixed Reply Sample · fixed-reply')
    assert current.count('Ready offline') >= 2
    for removed in ('Apple QA', 'Fixed QA', 'Edit Workflow', 'Primary for', 'Backup for', 'Not assigned', 'Current dictation', 'Custom connections'):
        assert removed not in current, current
    press('settings.section.workflows')
    see('Primary: Apple Speech · Standard', 'Current dictation', 'Idle', 'English (United States)')
    now = record_toggle()
    qa.event('recording', now)
    see('Current dictation', 'Recording', 'Apple Speech · Standard · English (United States)')
    record_toggle()
    qa.event('result', now)
    see('Idle')
    press('Edit Apple QA')
    see('workflow.primary', 'Ready offline', 'Save Workflow')
    choose('workflow.language', 'Turkish')
    see('Turkish', 'Unavailable', 'Choose a different model or language.', 'Save Disabled')
    assert 'Save Workflow' not in tree() and settings() == saved
    choose('workflow.language', 'English')
    see('English (United States)', 'Ready offline', 'Save Workflow')
    choose('workflow.backup', 'Apple Speech · Extended Languages')
    see('Backup setup', 'Save Workflow')
    press('Save Workflow')
    see('Backup: Apple Speech · Extended Languages')
    changed = settings()
    assert changed['shortcuts'][0]['id'].lower() == saved['shortcuts'][0]['id'].lower()
    assert changed['shortcuts'][0]['key'] == saved['shortcuts'][0]['key']
    assert changed['shortcuts'][0]['backup'] == seed.choice(seed.APPLE, 'dictation')
    press('settings.section.workflows')
    see('AXCheckBox | Apple QA')
    qa.activate(qa.ID)
    qa.tool('click', qa.ID, 'Apple QA')
    qa.wait(lambda: not settings()['shortcuts'][0]['enabled'], 'The enabled workflow did not turn off')
    print('Engines is limited to engines and setup. Workflows retains assignments, language, live/idle, backup, readiness and stable IDs.')


def active_backup():
    work = QA_ENV / 'loopback'
    work.mkdir(exist_ok=True)
    (work / 'port').unlink(missing_ok=True)
    (work / 'config.json').write_text(json.dumps({'primary': {'status': 503, 'delay': 1.6},
                                                   'backup': {'text': 'QA backup text', 'delay': 1.6}}))
    with subprocess.Popen([sys.executable, str(qa.ROOT / 'scripts/qa/api_fixture.py'), str(work)]) as server:
        try:
            port = qa.wait(lambda: (work / 'port').read_text() if (work / 'port').exists() else None, 'API fixture did not start')
            endpoint = f'http://127.0.0.1:{port}/v1'
            fixture(('--primary-endpoint', endpoint + '/primary', '--backup', 'api', '--backup-endpoint', endpoint + '/backup'))
            launch()
            press('settings.section.workflows')
            see('Primary: Primary QA API · qa-api', 'Backup: Backup QA API · qa-api', 'Idle')
            now = record_toggle(19)
            qa.event('recording', now)
            see('Current dictation', 'Recording', 'Primary QA API · qa-api · English (United States)')
            record_toggle(19)
            see('Transcribing…', 'Primary QA API · qa-api · English (United States)')
            see('Trying Backup QA API', 'Backup QA API · qa-api · English (United States)')
            result = qa.event('result', now)
            assert result['route'] == 'Backup QA API · qa-api (backup)' and result['text'] == 'QA backup text'
            see('Idle')
            print('Current dictation switched from recording/primary processing to the actual backup with language, then returned to Idle.')
        finally:
            qa.stop()
            server.terminate()
            server.wait(timeout=5)


def enable_downloaded(model):
    assert model.stat().st_size == 487601967
    see('Ready offline', 'Enable workflow')
    # SwiftUI exposes this toggle as a checkbox without a title; use its stable AX identifier.
    press('workflow.enable')
    see('Save Workflow')
    press('Save Workflow')
    qa.wait(lambda: settings()['shortcuts'][0]['enabled'], 'The downloaded model could not be enabled')


def missing_model():
    qa.stop()
    model = qa.FILES / 'Models/Whisper/ggml-small.bin'
    held = model.with_suffix('.engines-qa-backup')
    assert model.is_file() and not held.exists(), 'Expected an intact QA Whisper model to restore'
    model.rename(held)
    try:
        saved = fixture()
        whisper = seed.choice('718EA428-8F3C-4A06-A00A-000000000002', 'small')
        saved['shortcuts'][1]['primary'] = whisper  # Existing installed settings whose model later vanished.
        write_settings(saved)
        launch()
        see('Primary: Download required')
        press('Edit Apple QA')
        see('Save Workflow')
        choose('workflow.backup', 'Whisper · Small (multilingual)')
        see('Backup setup', 'Download required', 'Save Workflow')
        choose('workflow.primary', 'Whisper · Small (multilingual)')
        see('Download required', 'Save Disabled')
        assert not model.exists() and 'Save Workflow' not in tree()
        press('Save Disabled')
        qa.wait(lambda: not settings()['shortcuts'][0]['enabled'], 'The workflow was not saved disabled')
        assert settings()['shortcuts'][0]['primary'] == whisper
        press('Edit Apple QA')
        see('Download required', 'Enable workflow')
        assert not model.exists()  # Selection and editing must never start a download.
        print('Saved workflow warnings, missing primary and backup, explicit download action, and Save Disabled passed.')
        if '--failure' in sys.argv:
            qa.stop()
            with subprocess.Popen(['/usr/bin/sandbox-exec', '-p', '(version 1)(allow default)(deny network*)',
                                   str(qa.APP / 'Contents/MacOS' / qa.APP.stem)]) as isolated:
                try:
                    wait_for_launch()
                    press('Edit Apple QA')
                    see('Download required')
                    press('Download')
                    see('Download failed', 'Retry Download', 'Couldn’t download or save Whisper Small')
                    time.sleep(3.2)
                    see('Retry Download')
                    press('Retry Download')
                    see('Download failed', 'Retry Download')
                    assert not model.exists()
                    print('A network-denied download showed a persistent reason and a working retry action.')
                finally:
                    qa.stop()
        if '--download' in sys.argv:
            if '--failure' in sys.argv:
                launch()
                press('Edit Apple QA')
                see('Download required')
            press('Download')
            see('Downloading')
            qa.wait(lambda: model.is_file() and 'Ready offline' in tree(), 'Whisper download did not reach Ready offline', 935)
            with model.open('rb') as stream:
                assert hashlib.file_digest(stream, 'sha256').hexdigest() == '1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b'
            print('Explicit Whisper download reached Ready offline with a verified checksum.')
            enable_downloaded(model)
            print('Enabled the saved workflow from the same editor after download.')
    finally:
        qa.stop()
        model.unlink(missing_ok=True)
        held.rename(model)


if __name__ == '__main__':
    qa.EVIDENCE = QA_ENV / 'events'
    qa.EVIDENCE.mkdir(parents=True, exist_ok=True)
    qa.stop()
    previous = PATH.read_bytes() if PATH.exists() else None
    try:
        if '--backup-only' in sys.argv:
            active_backup()
        elif '--assignments-only' in sys.argv:
            assignments_and_current()
        elif '--enable-ready-only' in sys.argv:
            saved = fixture()
            saved['shortcuts'][0]['enabled'] = False
            saved['shortcuts'][0]['primary'] = seed.choice('718EA428-8F3C-4A06-A00A-000000000002', 'small')
            write_settings(saved)
            launch()
            press('Edit Apple QA')
            enable_downloaded(qa.FILES / 'Models/Whisper/ggml-small.bin')
            print('The verified Whisper model can be enabled from a saved disabled workflow.')
        else:
            assignments_and_current()
            missing_model()
    finally:
        qa.stop()
        if previous is None:
            PATH.unlink(missing_ok=True)
        else:
            PATH.write_bytes(previous)

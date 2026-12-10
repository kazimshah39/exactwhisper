#!/usr/bin/env python3
"""Operator-at-the-Mac final check. Type only in the disposable QA TextEdit window."""
import subprocess
import tempfile
import time
from pathlib import Path

import session_checks as qa
from single_key_checks import binding, setup


def instructions(message):
    print(message, flush=True)
    qa.activate(qa.TEXT)


def verify():
    setup('pressStartStop', (binding(61, 'Right Option'), binding(7, 'X')), binding(54, 'Right Command'))
    started = time.time()
    instructions('In TextEdit: tap and release Right Option twice (pause briefly after the first tap).')
    first = qa.wait(lambda: next((e for e in qa.events(started) if e['event'] == 'result'), None),
                    'No physical Right Option result', 45)
    assert first['inserted'] and 'Apple Speech' in first['route'], first
    before = qa.text()
    started = time.time()
    instructions('Tap and release Right Command once to paste that result again.')
    pasted = qa.wait(lambda: next((e for e in qa.events(started) if e['event'] == 'repeat'), None),
                     'No physical Right Command paste', 45)
    assert pasted['inserted'] and qa.text() == before + first['text']

    setup('holdToTalk', (binding(58, 'Left Option'), binding(7, 'X')), binding(54, 'Right Command'))
    started = time.time()
    instructions('Hold Left Option alone for about one second, then release it.')
    held = qa.wait(lambda: next((e for e in qa.events(started) if e['event'] == 'result'), None),
                   'No physical Left Option hold result', 45)
    assert held['inserted'] and 'Apple Speech' in held['route'], held
    before = qa.text()
    started = time.time()
    instructions('Type abc in the TextEdit document (no Enter). Then hold both Option keys together for a second and release both.')
    qa.wait(lambda: qa.text() == before + 'abc', 'Normal physical typing did not get through', 45)
    input('After releasing both Option keys, switch back to this terminal and press Return. ')
    assert not qa.events(started), qa.events(started)

    setup('pressStartStop', (binding(63, 'Fn / Globe'), binding(7, 'X')), binding(54, 'Right Command'))
    started = time.time()
    instructions('Tap and release Fn / Globe twice. macOS may handle it itself, such as invoking Emoji or changing input source.')
    try:
        fn = qa.wait(lambda: next((e for e in qa.events(started) if e['event'] == 'result'), None),
                     'Fn / Globe did not start and stop a take', 20)
    except AssertionError:
        input('If macOS handled the key (or nothing happened), switch to this terminal, describe what happened and press Return. ')
        print('Fn / Globe did not deliver a complete standalone gesture in the current keyboard settings.')
    else:
        assert fn['inserted'] and 'Apple Speech' in fn['route'], fn
        print('Fn / Globe started and stopped a take.')
    print('Physical toggle, Hold to Talk, paste, normal typing, and overlapping Option keys passed.')


if __name__ == '__main__':
    assert qa.APP.is_dir(), 'Build the signed ExactWhisper QA app first.'
    assert qa.tool('trusted') == 'true', 'The terminal needs Accessibility access.'
    qa.stop()
    settings = qa.FILES / 'Settings.json'
    previous = settings.read_bytes() if settings.exists() else None
    qa.EVIDENCE = Path(tempfile.mkdtemp(prefix='physical-', dir=qa.QA / 'workflows'))
    print('Evidence:', qa.EVIDENCE)
    document = qa.open_disposable_document()
    clipboard = qa.tool('clip')
    try:
        verify()
    finally:
        qa.stop()
        if previous is None:
            settings.unlink(missing_ok=True)
        else:
            settings.write_bytes(previous)
        qa.tool('close', qa.TEXT, document.name, check=False)
        document.unlink(missing_ok=True)
        if qa.tool('clip') != clipboard:
            subprocess.run([str(qa.QA / 'native'), 'clipRestore'], input=clipboard, text=True, check=True)

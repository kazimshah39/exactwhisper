#!/usr/bin/env python3
"""One native smoke session for compact Engines, Plugins and General."""
import json
import subprocess
import time

import engine_settings_checks as engine
import session_checks as qa

WORK = qa.QA / 'compact-engines'
SAMPLE = 'Fixed Reply Sample'


def main():
    qa.EVIDENCE = WORK / 'events'
    qa.EVIDENCE.mkdir(parents=True, exist_ok=True)
    settings = engine.fixture(('--primary-endpoint', 'http://127.0.0.1:1/v1/qa'))
    settings['connections'] = [entry for entry in settings['connections'] if entry['kind'] == 'api']
    engine.write_settings(settings)
    manifest = WORK / 'compact-sample.json'
    sample = json.loads((qa.ROOT / 'Examples/fixed-reply.manifest.json').read_text())
    sample['executable'] = str((qa.ROOT / 'Examples/fixed-reply.sh').resolve())
    sample['models'].append('second-qa-model')
    manifest.write_text(json.dumps(sample))
    try:
        start = time.time()
        engine.launch()
        page = engine.see('Current dictation', 'Edit Apple QA', 'Idle')
        assert all(name not in page for name in ('Escape cancels dictation', 'Review Permissions', 'Copy Last Dictation'))
        engine.press('settings.section.general')
        engine.see('Escape cancels dictation', 'Paste Last Dictation', 'Copy Last Dictation', 'Review Permissions', '⌃⌥3')
        qa.activate(qa.ID)
        qa.tool('click', qa.ID, 'general.escapeCancelsDictation')
        qa.wait(lambda: engine.settings().get('escapeCancelsDictation') is False, 'Escape preference did not save')
        qa.tool('click', qa.ID, 'general.escapeCancelsDictation')
        qa.wait(lambda: engine.settings().get('escapeCancelsDictation') is True, 'Escape preference did not restore')
        engine.press('Review Permissions…')
        engine.see('Get Started', 'Microphone', 'Accessibility')
        page = engine.tree()
        engine.press('Not Now' if 'Not Now' in page else 'Done')
        qa.wait(lambda: 'Get Started' not in engine.tree(), 'Permission sheet did not close')
        assert engine.settings()['pasteLastKey'] == settings['pasteLastKey']
        print('General holds Escape, the unchanged Paste Last shortcut, Copy, and the working permission sheet; Workflows stays focused.')

        engine.press('settings.section.plugins')
        engine.see('Custom connections', 'No speech plugins installed.', 'Primary QA API')
        engine.press('plugins.addCustomConnection')
        engine.see('Add Custom Connection', 'Transcription URL', 'Save Connection')
        engine.press('Cancel')
        engine.press('Edit Primary QA API')
        engine.see('Edit Custom Connection', 'http://127.0.0.1:1/v1/qa')
        engine.press('Cancel')
        engine.press('Remove Primary QA API')
        engine.see('Remove Connection', 'saved API key', 'Affected workflows')
        engine.press('Cancel')
        assert engine.settings()['connections'] == settings['connections']

        engine.press('plugins.installFromFile')
        qa.wait(lambda: 'AXSheet' in engine.tree() or 'Open' in qa.tool('windows', qa.ID), 'Manifest picker did not open')
        qa.activate(qa.ID)
        qa.tool('key', 5, 1179648)
        engine.see('PathTextField')
        qa.tool('set', qa.ID, 'PathTextField', manifest)
        qa.tool('key', 36, 0, 220)
        qa.wait(lambda: 'PathTextField' not in engine.tree(), 'Go to Folder did not close')
        qa.tool('key', 36, 0, 170)
        engine.see('Only install a program you trust', 'Audio destination')
        engine.press('plugins.confirmInstall')
        engine.see(f'Settings for {SAMPLE}')
        engine.press('settings.section.engines')
        page = engine.see('Built-in', 'Added engines', 'Apple Speech · Standard', 'Apple Speech · Extended Languages',
                          'Whisper · Small (multilingual)', f'{SAMPLE} · fixed-reply', f'{SAMPLE} · second-qa-model',
                          'Primary QA API · qa-api', 'Network', 'Local (declared)', 'Ready offline')
        assert all(name not in page for name in ('Current dictation', 'Edit Workflow', 'Custom connections',
                                                  'Add Custom Connection', 'Start here for English or French.'))
        qa.wait(lambda: engine.tree().count('Ready offline') >= 3, 'Built-in model checks did not finish')
        (WORK / 'engines.ax.txt').write_text(engine.tree())
        pid = qa.running().split()[0]
        windows = subprocess.check_output([str(qa.QA / 'indicator-evidence/windows'), pid], text=True)
        window = next(line.split()[0] for line in windows.splitlines() if float(line.split()[3]) >= 700)
        subprocess.run(['screencapture', '-x', '-o', '-l', window, str(WORK / 'engines.png')], check=True)
        engine.choose('engines.language.speech', 'Turkish')
        engine.see('Unavailable')
        engine.press('Details for Apple Speech · Standard')
        engine.see('Start here for English or French.', 'Turkish', 'Choose a different model or language.')
        qa.tool('key', 53, 0, 100)
        qa.wait(lambda: 'Start here for English or French.' not in engine.tree(), 'Details did not dismiss')
        engine.choose('engines.language.speech', 'English')
        qa.wait(lambda: engine.tree().count('Ready offline') >= 2, 'English readiness did not restore')
        engine.press('settings.section.workflows')
        unchanged = engine.settings()
        engine.press('Edit Apple QA')
        engine.choose('workflow.primary', f'{SAMPLE} · second-qa-model')
        engine.see('Configured', 'Save Workflow')
        engine.press('Cancel')
        assert engine.settings() == unchanged
        assert not [e for e in qa.events(start) if e['event'] in ('recording', 'result', 'fallback')]
        print('Plugins owns API setup and trusted install; both declared models appeared in Engines and Workflows.')
        print('Compact catalog kept language readiness visible and put recommendations and errors in Details. No audio or downloads.')
    finally:
        qa.stop()
        manifest.unlink(missing_ok=True)


if __name__ == '__main__':
    main()

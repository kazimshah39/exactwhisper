#!/usr/bin/env python3
"""Write settings for the isolated com.kazim.exactwhisper.qa build only."""
import argparse
import json
import uuid
from pathlib import Path

APPLE = '718EA428-8F3C-4A06-A00A-000000000001'
FIXED = 'D9F8E6BA-2726-43DD-8DAC-84A4A6C43B10'
API = 'D9F8E6BA-2726-43DD-8DAC-84A4A6C43B11'
BACKUP = 'D9F8E6BA-2726-43DD-8DAC-84A4A6C43B12'


def choice(connection, model):
    return {'connectionID': connection, 'model': model}


def key(code, label):
    return {'keyCode': code, 'modifiers': 6144, 'keyLabel': label}


def shortcut(name, binding, route, *, backup=None, endpoint=None, backup_endpoint=None, auto=True):
    return {'id': str(uuid.uuid5(uuid.NAMESPACE_DNS, f'exactwhisper.qa.{name}')), 'name': name,
            'enabled': True, 'key': binding, 'primary': route, 'backup': backup,
            'primaryPermission': {'route': route, 'destination': endpoint} if endpoint else None,
            'backupPermission': {'route': backup, 'destination': backup_endpoint} if backup_endpoint else None,
            'language': 'en-US', 'format': 'raw', 'autoPaste': auto, 'useDictionary': True}


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument('--plugin', type=Path, default=Path('Examples/fixed-reply.sh'))
    cli.add_argument('--primary-endpoint')
    cli.add_argument('--backup', choices=['apple', 'api', 'unapproved'])
    cli.add_argument('--backup-endpoint')
    cli.add_argument('--wrong-destination', action='store_true')
    cli.add_argument('--no-auto-paste', action='store_true')
    cli.add_argument('--recording-mode', choices=['holdToTalk', 'pressStartStop'])
    cli.add_argument('--no-paste-shortcut', action='store_true')
    cli.add_argument('--preserve-dictionary', action='store_true')
    args = cli.parse_args()
    root = Path.home() / 'Library/Application Support/com.kazim.exactwhisper.qa'
    path = root / 'Settings.json'
    dictionary = {'words': [], 'corrections': [], 'packs': []}
    if args.preserve_dictionary and path.is_file():
        dictionary = json.loads(path.read_text()).get('dictionary', dictionary)
    engines = [{'id': FIXED, 'name': 'Fixed Reply Sample', 'kind': 'plugin', 'manifest': {
        'id': '427ff526-acde-4f5b-ae5c-af76aef661ba', 'version': 1, 'name': 'Fixed Reply Sample',
        'executable': str(args.plugin.resolve()), 'models': ['fixed-reply'], 'destination': None}}]
    apple = choice(APPLE, 'speech')
    primary, backup = choice(FIXED, 'fixed-reply'), None
    if args.primary_endpoint:
        primary = choice(API, 'qa-api')
        engines.append({'id': API, 'name': 'Primary QA API', 'kind': 'api', 'endpoint': args.primary_endpoint, 'configuredModel': 'qa-api'})
    if args.backup == 'apple':
        backup = apple
    elif args.backup in ('api', 'unapproved'):
        if not args.backup_endpoint:
            cli.error('--backup-endpoint is required for API backup')
        backup = choice(BACKUP, 'qa-api')
        engines.append({'id': BACKUP, 'name': 'Backup QA API', 'kind': 'api', 'endpoint': args.backup_endpoint, 'configuredModel': 'qa-api'})
    destination = args.backup_endpoint if args.backup == 'api' else None
    if destination and args.wrong_destination:
        destination += '-old'
    document = {'shortcuts': [shortcut('Apple QA', key(18, '1'), apple),
                              shortcut('Fixed QA', key(19, '2'), primary, backup=backup, endpoint=args.primary_endpoint,
                                       backup_endpoint=destination, auto=not args.no_auto_paste)],
                'connections': engines, 'pasteLastKey': None if args.no_paste_shortcut else key(20, '3'), 'dictionary': dictionary}
    if args.recording_mode:
        for item in document['shortcuts']:
            item['recordingMode'] = args.recording_mode
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    path.write_text(json.dumps(document, indent=2) + '\n')


if __name__ == '__main__':
    main()

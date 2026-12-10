#!/usr/bin/env python3
"""Validate source submissions, package a reviewed executable, or audit staged releases. Never publishes."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from urllib.parse import urlsplit
from uuid import UUID

TEAM = 'FF33RHF3AX'
MAX_BINARY = 16 * 1024 * 1024
MAX_FEED = 256 * 1024
SOURCE_KEYS = {'id', 'name', 'author', 'summary', 'models', 'destination', 'requirements',
               'minimumMacOS', 'architecture', 'sourceDirectory'}
RESERVED = {'718ea428-8f3c-4a06-a00a-000000000001', '718ea428-8f3c-4a06-a00a-000000000002'}
DEVELOPER_EXAMPLES = {'4a4f28f0-680c-4248-9238-a8a9aaad941d'}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def text(value, maximum):
    return isinstance(value, str) and 1 <= len(value.encode()) <= maximum and all(
        ord(ch) >= 32 and not 127 <= ord(ch) <= 159 for ch in value)


def version(value):
    require(isinstance(value, str) and re.fullmatch(r'(0|[1-9][0-9]{0,3})(\.(0|[1-9][0-9]{0,3})){2}', value),
            'Expected a numeric major.minor.patch version')
    return tuple(map(int, value.split('.')))


def source(path, root):
    require(path.is_file() and not path.is_symlink() and path.stat().st_size <= 16_384, f'{path}: invalid entry file')
    entry = json.loads(path.read_bytes())
    require(isinstance(entry, dict) and entry.keys() == SOURCE_KEYS, f'{path}: expected only the source entry fields')
    identifier = entry['id']
    require(isinstance(identifier, str) and str(UUID(identifier)) == identifier and identifier not in RESERVED and
            path.stem == identifier, f'{path}: filename must match the canonical, non-reserved UUID')
    for name, limit in [('name', 200), ('author', 160), ('summary', 500), ('requirements', 600)]:
        require(text(entry[name], limit), f'{path}: invalid {name}')
    models = entry['models']
    require(isinstance(models, list) and 1 <= len(models) <= 32 and all(text(m, 200) for m in models) and
            len(set(models)) == len(models), f'{path}: invalid model list')
    major, minor, patch = version(entry['minimumMacOS'])
    require(major >= 26 and minor <= 99 and patch <= 99 and entry['architecture'] == 'arm64', f'{path}: incompatible target')
    destination = entry['destination']
    if destination is not None:
        require(text(destination, 2048) and destination.isascii() and not any(c.isspace() for c in destination),
                f'{path}: invalid destination')
        url = urlsplit(destination)
        require(destination.startswith('https://') and url.hostname and url.path.startswith('/') and
                not any(c in destination for c in ('?', '#', '\\')) and url.username is None and url.password is None and
                (url.port is None or 1 <= url.port <= 65535), f'{path}: use a full HTTPS destination without credentials, query or fragment')
    directory = entry['sourceDirectory']
    require(isinstance(directory, str) and re.fullmatch(r'[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*', directory) and
            all(p not in ('.', '..') for p in directory.split('/')), f'{path}: invalid source directory')
    repo_dir = root / directory
    require(repo_dir.is_dir() and repo_dir.resolve() == repo_dir and all(
        (repo_dir / name).is_file() and not (repo_dir / name).is_symlink() for name in ('README.md', 'LICENSE')),
        f'{path}: source needs regular README.md and LICENSE files under the project')
    return entry


def validate(root):
    directory = root / 'PluginRegistry/community-v1'
    require(directory.is_dir() and directory.resolve() == directory, 'Missing or redirected source registry folder')
    entries = [source(path, root) for path in sorted(directory.glob('*.json'))]
    require(len(entries) <= 100 and len({e['id'] for e in entries}) == len(entries), 'Too many or duplicate entries')
    print(f'Validated {len(entries)} source-only submissions; no contributor code was run.')


def run(*args):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout.strip()


def package(args, root):
    entry = source(args.entry, root)
    require(args.qa or entry['id'] not in DEVELOPER_EXAMPLES, 'Developer examples are local QA fixtures, not public releases')
    version(args.version)
    require(args.binary.is_file() and not args.binary.is_symlink() and args.binary.stat().st_size <= MAX_BINARY,
            'Expected a regular reviewed executable within the size limit')
    require(run('/usr/bin/lipo', '-archs', str(args.binary)) == 'arm64', 'Expected a standalone Apple Silicon executable')
    details = run('/usr/bin/file', '-b', str(args.binary))
    require('Mach-O 64-bit executable arm64' in details, 'Not a standalone arm64 Mach-O executable')
    identifier = f'com.kazim.exactwhisper.plugin.{entry["id"]}'
    asset = f'{entry["id"]}-{args.version}-arm64'
    tag = f'plugin-{entry["id"]}-v{args.version}'
    args.out.mkdir(parents=True, exist_ok=True)
    require(not (args.out / asset).exists(), 'Use a clean output directory or a new version; asset already exists')
    with tempfile.TemporaryDirectory(dir=args.out) as workspace:
        binary = Path(workspace) / asset
        shutil.copyfile(args.binary, binary)
        binary.chmod(0o755)
        # A local QA run is allowed to sign but cannot produce public release metadata.
        run('/usr/bin/codesign', '--force', '--options', 'runtime', '--identifier', identifier,
            '--timestamp=none' if args.qa else '--timestamp', '--sign', args.identity, str(binary))
        signer = run('/usr/bin/codesign', '-dvv', str(binary))
        require(f'TeamIdentifier={TEAM}' in signer and 'Authority=Developer ID Application:' in signer,
                'Must use ExactWhisper’s Developer ID Application certificate')
        run('/usr/bin/codesign', '--verify', '--strict', str(binary))
        if not args.qa:
            require(args.notary_profile, 'Public artifacts require --notary-profile')
            archive = Path(workspace) / (asset + '.zip')
            run('/usr/bin/ditto', '-c', '-k', '--keepParent', str(binary), str(archive))
            result = json.loads(run('/usr/bin/xcrun', 'notarytool', 'submit', str(archive), '--wait',
                                    '--keychain-profile', args.notary_profile, '--output-format', 'json'))
            require(result.get('status') == 'Accepted', f'Notarization was not accepted: {result.get("id", "unknown submission")}')
            (args.out / (asset + '.notary.json')).write_text(json.dumps(result, indent=2) + '\n')
        data = binary.read_bytes()
        require(0 < len(data) <= MAX_BINARY, 'Signed binary exceeds the size limit')
        release = {k: v for k, v in entry.items() if k != 'sourceDirectory'}
        release.update(version=args.version, bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
        entries = []
        if args.previous_feed:
            require(not args.qa and args.previous_feed.stat().st_size <= MAX_FEED, 'Invalid previous feed')
            previous = json.loads(args.previous_feed.read_bytes())
            require(previous.get('schemaVersion') == 1 and isinstance(previous.get('plugins'), list), 'Invalid previous feed')
            entries = [old for old in previous['plugins'] if old['id'] != entry['id'] and old['id'] not in DEVELOPER_EXAMPLES]
            for old in previous['plugins']:
                if old['id'] == entry['id']:
                    require(version(args.version) > version(old['version']), 'Publish a new version, not replacement bytes')
        entries.append(release)
        require(len(entries) <= 100 and len({item['id'] for item in entries}) == len(entries), 'Invalid feed size or duplicate IDs')
        output = json.dumps({'schemaVersion': 1, 'plugins': sorted(entries, key=lambda item: item['id'])}, ensure_ascii=False, indent=2) + '\n'
        require(len(output.encode()) <= MAX_FEED, 'Catalog exceeds maximum encoded size')
        shutil.move(binary, args.out / asset)
        (args.out / ('qa-catalog.json' if args.qa else 'catalog-v1.json')).write_text(output, encoding='utf-8')
    print(f'{"QA only" if args.qa else "Ready for maintainer review"}: {tag}, asset {asset}. Nothing published.')


def audit_release(feed, packages, root):
    require(feed.is_file() and feed.stat().st_size <= MAX_FEED, 'Missing or oversized release feed')
    contents = json.loads(feed.read_bytes())
    require(isinstance(contents, dict) and contents.keys() == {'schemaVersion', 'plugins'} and
            type(contents['schemaVersion']) is int and contents['schemaVersion'] == 1 and
            isinstance(contents['plugins'], list), 'Invalid release feed')
    entries = contents['plugins']
    require(1 <= len(entries) <= 100, 'Invalid release entry count')
    seen = set()
    for entry in entries:
        require(isinstance(entry, dict) and isinstance(entry.get('id'), str), 'Invalid release entry')
        identifier = entry['id']
        require(str(UUID(identifier)) == identifier and identifier not in seen | DEVELOPER_EXAMPLES,
                'Unexpected, duplicate or developer-only release ID')
        seen.add(identifier)
        reviewed = source(root / 'PluginRegistry/community-v1' / f'{identifier}.json', root)
        metadata = {key: value for key, value in reviewed.items() if key != 'sourceDirectory'}
        require(entry.keys() == metadata.keys() | {'bytes', 'sha256', 'version'} and
                all(entry[key] == value for key, value in metadata.items()), f'{identifier}: feed differs from reviewed source')
        version(entry['version'])
        filename = f"{identifier}-{entry['version']}-arm64"
        matches = [path / filename for path in packages if (path / filename).is_file()]
        require(len(matches) == 1 and not matches[0].is_symlink(), f'{filename}: expected one regular artifact')
        binary = matches[0]
        size = binary.stat().st_size
        require(type(entry['bytes']) is int and 0 < size <= MAX_BINARY and size == entry['bytes'] and
                hashlib.sha256(binary.read_bytes()).hexdigest() == entry['sha256'], f'{filename}: size or SHA-256 mismatch')
        require(run('/usr/bin/lipo', '-archs', str(binary)) == 'arm64' and
                'Mach-O 64-bit executable arm64' in run('/usr/bin/file', '-b', str(binary)), f'{filename}: not an arm64 executable')
        details = run('/usr/bin/codesign', '-dv', '--verbose=4', str(binary))
        require(re.search(r'flags=0x[0-9a-f]+\([^)]*\bruntime\b', details), f'{filename}: missing hardened runtime')
        requirement = (f'identifier "com.kazim.exactwhisper.plugin.{identifier}" and anchor apple generic and '
                       f'certificate leaf[subject.OU] = "{TEAM}" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and '
                       'certificate leaf[field.1.2.840.113635.100.6.1.13] exists and notarized')
        run('/usr/bin/codesign', '--verify', '--strict', '--check-notarization', '-R=' + requirement, str(binary))
        print(f"Verified {entry['name']} {entry['version']}: {size} bytes, SHA-256, publisher and notarization.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    check = commands.add_parser('validate')
    check.add_argument('--root', type=Path, help='Check another checkout without running its code')
    pack = commands.add_parser('package')
    pack.add_argument('entry', type=Path)
    pack.add_argument('binary', type=Path)
    pack.add_argument('version')
    pack.add_argument('--identity', required=True)
    pack.add_argument('--notary-profile')
    pack.add_argument('--previous-feed', type=Path)
    pack.add_argument('--out', type=Path, required=True)
    pack.add_argument('--qa', action='store_true', help='Local signed fixture only, no public release metadata')
    audit = commands.add_parser('audit-release', help='Check the feed against the exact signed, notarized plugin files')
    audit.add_argument('feed', type=Path)
    audit.add_argument('packages', type=Path, nargs='+', help='Directories holding staged or downloaded executables')
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent
    try:
        if args.command == 'validate':
            validate(args.root.resolve() if args.root else root)
        elif args.command == 'audit-release':
            audit_release(args.feed, args.packages, root)
        else:
            package(args, root)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        parser.exit(1, f'{getattr(error, "output", "") or error}\n')


if __name__ == '__main__':
    main()

'''Extract named XCTest attachments. Works without App Store metadata.'''
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess

STORE = re.compile(r'^(store-(?:ja|en|zh-Hans|zh-Hant)-\d{2}-[a-z-]+)(?=[_.]|$)')
PAID = re.compile(r'^(paid-\d{2}-[a-z-]+)(?=[_.]|$)')


def collect(folder):
    manifest = json.loads((folder / 'manifest.json').read_text(encoding='utf-8'))
    found = set()
    for test in manifest:
        for attachment in test['attachments']:
            name = attachment.get('suggestedHumanReadableName', '')
            match = STORE.match(name) or PAID.match(name)
            source = folder / attachment['exportedFileName']
            if not match or source.suffix.lower() != '.png':
                continue
            if folder.resolve() not in source.resolve().parents:
                raise ValueError('Unexpected attachment path')
            target = folder / (match[1] + '.png')
            if source.resolve() != target.resolve():
                shutil.copy2(source, target)
            found.add(match[1])
    return found


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('xcresult')
    parser.add_argument('output', type=Path)
    parser.add_argument('--review', type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', args.xcresult,
                    '--output-path', str(args.output)], check=True)
    found = collect(args.output)
    expected = {'paid-01-paywall'}
    expected |= {f'paid-{i:02d}-state-{s}' for i, s in enumerate(
        ('empty', 'draft', 'ready', 'overflow', 'paper', 'done', 'photos', 'size'), start=2)}
    expected |= {f'store-{lang}-{page}' for lang in ('ja', 'en', 'zh-Hans', 'zh-Hant') for page in
                 ('01-home', '02-editor', '03-print', '04-distance', '05-share',
                  '06-color-proof', '07-library-apply', '08-layout-fit')}
    missing = sorted(expected - found)
    if missing:
        parser.exit(1, 'Missing screenshots: ' + ', '.join(missing) + '\n')
    if args.review:
        args.review.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(args.output / 'paid-01-paywall.png', args.review)
    print(f'Exported {len(found)} screenshots')


if __name__ == '__main__':
    main()

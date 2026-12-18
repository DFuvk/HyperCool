#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
"""WebUI checks for the new/updated apps optimizer: translations and wiring."""
import json
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANG = os.path.join(ROOT, 'webroot', 'lang')
JS = os.path.join(ROOT, 'webroot', 'js')
LANGS = ['ar', 'es', 'fr', 'id', 'pl', 'ru', 'tr', 'vi', 'zh']

NEW_KEYS = [
    'Optimize new and updated apps (dex2oat)',
    'Newly installed or updated apps are compiled while the screen is off, one at a time, without force.',
    'After you turn it on, only apps installed or updated from then on are compiled. Runs 10 min after screen-off, one app at a time, using Compile mode; skips while another optimizer or F2FS GC runs. Same start limits as Auto optimize apps: under 40\u00b0C with the charger or 40% battery; stops at 45\u00b0C, 15%, screen-on or under 1 GB free storage. Failed apps are not retried. Uses the result notification setting of Auto optimize apps.',
    'Automatic dex2oat for new and updated apps',
    'Off by default. After you turn it on, apps installed or updated from then on are compiled while the screen is off, one at a time, without force. It uses the same start limits as Auto optimize apps, and failed apps are not retried.',
    'Recent activity for automatic runs',
    "The result of the new/updated apps optimization now shows in Recent activity, separate from the weekly App optimization (auto). Android's own optimizer (Optimize apps, Run now) also logs its result there when it finishes, fails or is stopped.",
]

# keys that must be reused, not duplicated with a new wording
REUSED = ['Compile mode', 'Speed-profile (recommended, light)', 'Speed (more storage and time)',
          'Everything (heaviest, most storage)', 'New']
# the new card's own first mode label: speed is the default now, so speed-profile is only "light"
EXTRA = ['Speed-profile (light)']

fails = []


def check(name, ok, detail=''):
    if ok:
        print('PASS: %s' % name)
    else:
        print('FAIL: %s%s' % (name, (' :: ' + detail) if detail else ''))
        fails.append(name)


def load(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def main():
    # every language file is valid JSON
    data = {}
    for code in LANGS:
        p = os.path.join(LANG, code + '.json')
        try:
            data[code] = load(p)
            check('valid JSON: %s.json' % code, True)
        except Exception as e:  # noqa: BLE001
            check('valid JSON: %s.json' % code, False, str(e))
    tpl = load(os.path.join(LANG, 'template.json'))

    # template has every new key
    for k in NEW_KEYS + EXTRA:
        check('template has key: %s' % k[:50], k in tpl.get('strings', {}))

    # every language translates every new key, and reuses the existing labels
    for code, d in data.items():
        strings = d.get('strings', {})
        for k in NEW_KEYS + EXTRA:
            v = strings.get(k, '')
            check('%s nonempty: %s' % (code, k[:44]), bool(v and v.strip()))
        for k in REUSED:
            check('%s reuses: %s' % (code, k[:40]), bool(str(strings.get(k, '')).strip()))

    # JS wiring
    app = open(os.path.join(JS, 'app.js'), encoding='utf-8').read()
    feat = open(os.path.join(JS, 'data', 'features.js'), encoding='utf-8').read()
    chg = open(os.path.join(JS, 'data', 'changes.js'), encoding='utf-8').read()
    news = open(os.path.join(JS, 'data', 'news.js'), encoding='utf-8').read()

    live = app[app.index('var LIVE_KEYS'):app.index('/* state */')]
    check('LIVE_KEYS has x_dexopt_new', "'x_dexopt_new '" in live or "'x_dexopt_new " in live.replace('\n', ' '))
    check('LIVE_KEYS has x_dexopt_new_mode', 'x_dexopt_new_mode' in live)

    nk = app[app.index('var NEW_KEYS'):app.index('var NEW_LANGS')]
    check('NEW_KEYS has x_dexopt_new', "'x_dexopt_new'" in nk)
    check('NEW_VER_OF has x_dexopt_new 2.6.1', "x_dexopt_new: '2.6.1'" in nk)

    check('features.js has the card', "k: 'x_dexopt_new'" in feat)
    check('features.js has the mode field', "k: 'x_dexopt_new_mode'" in feat)
    check('new optimizer mode defaults to speed', "k: 'x_dexopt_new_mode', label: 'Compile mode', def: '2'" in feat)
    check('new card does not call speed-profile recommended', "['1', 'Speed-profile (light)']" in feat)
    check('features.js reuses Compile mode', "label: 'Compile mode'" in feat)
    check('changes.js documents x_dexopt_new', '"x_dexopt_new":' in chg)
    check('news.js has the feature entry', 'Automatic dex2oat for new and updated apps' in news)
    check('news.js has the activity entry', 'Recent activity for automatic runs' in news)

    # JS syntax
    node = shutil.which('node')
    if node:
        for rel in ['app.js', 'data/features.js', 'data/changes.js', 'data/news.js']:
            p = os.path.join(JS, rel)
            r = subprocess.run([node, '--check', p], capture_output=True, text=True)
            check('node --check %s' % rel, r.returncode == 0, r.stderr.strip()[:200])
    else:
        print('SKIP: node not found, JS syntax not checked')

    print('\n=== RESULTS ===')
    print('FAIL: %d' % len(fails))
    return 0 if not fails else 1


if __name__ == '__main__':
    sys.exit(main())

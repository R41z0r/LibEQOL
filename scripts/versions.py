"""Source-controlled LibStub revisions. Releases never modify these values."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

SETTINGS = ['Mode', 'MultiDropdown', 'ScrollDropdown', 'Input', 'ColorOverrides',
            'SoundDropdown', 'SortableList']
GROUPS = {
    'settings': ['LibEQOLSettings' + name + '.lua' for name in SETTINGS],
    'editmode': ['LibEQOLEditMode.lua'],
    'native': ['LibEQOLNativeEditMode.lua'],
    'debug': ['LibEQOLDebugMode.lua'],
}
# Release 29 incremented both revisions only in the build workspace.
PUBLISHED = {'settings': 25001001, 'editmode': 26002001}
EXTRA = {'settings': ['LibEQOLSettingsTemplates.xml'],
         'editmode': ['LibEQOLEditModePrivate.lua', 'LibEQOLEditModePrivate.xml']}
KEYS = ('major', 'minor', 'patch')


def checked(value):
    # Lua 5.1 tostring switches to scientific notation beyond 14 digits.
    # LibStub extracts only the first run of digits from that representation.
    if not 0 <= value < 10**14:
        raise ValueError('Revision outside the LibStub decimal range')
    return value


def number(data):
    if set(data) != set(KEYS) or any(type(n) is not int or n < 0 for n in data.values()):
        raise ValueError('Expected nonnegative integer major, minor and patch')
    if data['minor'] >= 1000 or data['patch'] >= 1000:
        raise ValueError('Minor and patch must be below 1000')
    return checked(data['major'] * 1000000 + data['minor'] * 1000 + data['patch'])


def marker(path, text):
    major = 'LibEQOLSettingsMode' if path.startswith('LibEQOLSettings') else Path(path).stem
    alias = ', "LibEQOL-1.0"' if major == 'LibEQOLEditMode' else ''
    key = 'EXPECTED_MINOR' if major == 'LibEQOLSettingsMode' and path != 'LibEQOLSettingsMode.lua' else 'MINOR'
    header = f'local MODULE_MAJOR, {"BASE_MAJOR, " if alias else ""}{key} = "{major}-1.0"{alias}, '
    match = re.match(re.escape(header) + r'([0-9]+)(?=\r?\n)', text)
    if not match:
        raise ValueError(f'Invalid version declaration in {path}')
    return match


def version_path(group):
    return Path(f'scripts/{group}-version.json')


def current(group):
    files = GROUPS[group]
    values = {int(marker(name, Path(name).read_text())[1]) for name in files}
    if group in PUBLISHED:
        values.add(number(json.loads(version_path(group).read_text())))
    if len(values) != 1:
        raise ValueError(f'{group}: inconsistent Lua and JSON versions {values}')
    return checked(values.pop())


def bump(group, level=None):
    if level is None:
        parser = argparse.ArgumentParser()
        parser.add_argument('level', nargs='?', choices=KEYS, default='patch')
        args = sys.argv[1:]
        if args and args[0].lstrip('-').lower() in KEYS:
            args[0] = args[0].lstrip('-').lower()
        level = parser.parse_args(args).level
    old = max(current(group), PUBLISHED.get(group, 0))
    data = dict(zip(KEYS, (old // 1000000, old // 1000 % 1000, old % 1000)))
    data[level] += 1
    for key in KEYS[KEYS.index(level) + 1:]:
        data[key] = 0
    value = number(data)
    for name in GROUPS[group]:
        file = Path(name)
        text = file.read_text()
        start, end = marker(name, text).span(1)
        file.write_text(text[:start] + str(value) + text[end:])
    if group in PUBLISHED:
        version_path(group).write_text(json.dumps(data, indent=2) + '\n')
    print(f'{group}: {old} -> {value}')


def validate(base=None, repo='.'):
    for group, files in GROUPS.items():
        value = current(group)
        floor = PUBLISHED.get(group, 0)
        changed = False
        if base:
            for name in files + EXTRA.get(group, []):
                old = subprocess.check_output(['git', '-C', str(repo), 'show', f'{base}:{name}']).decode()
                new = Path(name).read_text()
                if name in files:
                    previous = marker(name, old)
                    floor = max(floor, int(previous[1]))
                    old, new = old[previous.end():], new[marker(name, new).end():]
                changed |= old != new
        if value < floor or (changed and value == floor):
            raise ValueError(f'{group}: {value} must be at least {floor + int(changed)}. '
                             f'Run python3 scripts/versions.py {group}')
        print(f'{group}: {value}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('group', choices=GROUPS)
    parser.add_argument('level', nargs='?', choices=KEYS, default='patch')
    args = parser.parse_args()
    bump(args.group, args.level)

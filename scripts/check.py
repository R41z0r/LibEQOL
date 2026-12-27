"""Run from the root of a LibEQOL checkout."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


def git(*args):
    return subprocess.check_output(['git', *args])


def docs_only(paths):
    return bool(paths) and all(name in ('README.md', 'README-curse.md', 'CONTRIBUTING.md', 'docs') for name in paths)


def scope(base, staged=False):
    diff = ['diff', '--cached'] if staged else ['diff', base, 'HEAD']
    subprocess.run(['git', *diff, '--check'], stdout=sys.stderr, check=True)
    names = git(*diff, '--no-renames', '--name-only', '-z').decode().split('\0')[:-1]
    return not docs_only(names)


def audit(compiler, names):
    maximum = 0
    for name in names:
        listing = subprocess.check_output([compiler, '-p', '-l', '-l', name], text=True)
        sections = re.findall(r'^upvalues \((\d+)\).*?\n((?:\t[^\n]*\n)*)', listing, re.M)
        if not sections:
            raise ValueError(f'Cannot parse luac listing for {name}')
        for count, body in sections:
            n = int(count) - len(re.findall(r'^\s*\d+\s+_ENV\s+\d', body, re.M))
            if n > 60:
                raise ValueError(f'{name}: {n} upvalues (maximum 60)')
            maximum = max(maximum, n)
    print(f'Lua syntax and upvalues: {len(names)} files, maximum {maximum}')


def snapshot(root):
    # checkout-index applies local smudge filters, which can hide syntax errors.
    for entry in git('ls-files', '--stage', '-z').split(b'\0')[:-1]:
        info, path = entry.split(b'\t', 1)
        mode, oid, stage = info.split()
        if stage != b'0':
            raise ValueError(f'Unmerged file: {path!r}')
        if mode == b'160000' and path == b'docs':
            continue
        if mode not in (b'100644', b'100755'):
            raise ValueError(f'Expected regular file: {path!r}')
        target = root / os.fsdecode(path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(git('cat-file', 'blob', oid))


TAG = re.compile(r'([1-9][0-9]*)(?:-(alpha|beta)([0-9]+))?')


def release_key(tag):
    major, channel, serial = TAG.fullmatch(tag).groups()
    return int(major), ('alpha', 'beta', None).index(channel), int(serial or 0)


def previous_release(tag):
    refs = git('tag', '--list', '[0-9]*').decode().splitlines()
    previous = max((t for t in refs if TAG.fullmatch(t) and t != tag), key=release_key, default=None)
    if not previous or release_key(previous) >= release_key(tag):
        raise ValueError('Expected a new release after the latest numeric tag')
    # A release on a different branch can still supply an embed loaded first.
    return 'refs/tags/' + previous


def check_notes(tag, text):
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    headings = list(re.finditer(r'^##[ \t]+([^\n]*)', text, re.M))
    pattern = re.compile(r'\[' + re.escape(tag) + r'\](?: - \d{4}-\d{2}-\d{2})?\s*')
    matches = [h for h in headings if h[1].startswith('[' + tag + ']')]
    if len(matches) != 1 or matches[0] != headings[0] or not pattern.fullmatch(matches[0][1]):
        raise ValueError('Expected a single leading changelog section for ' + tag)
    end = headings[1].start() if len(headings) > 1 else len(text)
    if not re.search(r'^[-*][ \t]+\S', text[headings[0].end():end], re.M):
        raise ValueError('Empty changelog section for ' + tag)
    return text[headings[0].start():end].rstrip() + '\n'


def validate(repo, base, names):
    for path in Path('scripts').glob('*.py'):
        compile(path.read_bytes(), str(path), 'exec')
    sys.path.insert(0, str(Path.cwd() / 'scripts'))
    import package
    import versions

    versions.validate(base, repo)
    package.expected('dev')
    if not names or any(Path(name).is_symlink() or not Path(name).is_file() for name in names):
        raise ValueError('Expected regular tracked Lua files')
    audit(os.environ.get('LUAC') or shutil.which('luac5.1') or 'luac', names)
    subprocess.run(['luacheck', '--no-color', '-q', '--', *names], check=True)
    lua = os.environ.get('LUA') or shutil.which('lua5.1') or 'lua'
    for case in ('embed', 'sortable'):
        subprocess.run([lua, f'scripts/test_editmode_{case}.lua'], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--staged', action='store_true')
    mode.add_argument('--scope', metavar='SHA')
    mode.add_argument('--base')
    mode.add_argument('--release', metavar='TAG')
    args = parser.parse_args()
    base = args.base or 'HEAD'
    if args.scope is not None:
        base = args.scope
        if not re.fullmatch('[a-f0-9]{40}', base) or base == '0' * 40 or subprocess.run(
                ['git', 'cat-file', '-e', base + '^{commit}'], stderr=subprocess.DEVNULL).returncode:
            base = git('merge-base', 'HEAD', 'origin/main').decode().strip()
        full = scope(base)
        print('base=' + base)
        print('full=' + str(full).lower())
        return
    if args.release:
        if not TAG.fullmatch(args.release):
            raise ValueError('Expected numeric tag or numbered prerelease')
        if git('rev-parse', 'refs/tags/' + args.release + '^{commit}') != git('rev-parse', 'HEAD'):
            raise ValueError('Tag does not match HEAD')
        check_notes(args.release, Path('CHANGELOG.md').read_text())
        base = previous_release(args.release)
    repo = Path.cwd()
    if args.staged and not scope(base, staged=True):
        print('Documentation only. Whitespace checked.')
        return
    names = ['./' + n for n in git('ls-files', '-z', '--', '*.lua').decode().split('\0') if n]
    if not args.staged:
        validate(repo, base, names)
        return
    with tempfile.TemporaryDirectory() as tmp:
        snapshot(Path(tmp))
        try:
            os.chdir(tmp)
            validate(repo, base, names)
        finally:
            os.chdir(repo)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f'Validation failed: {error}')

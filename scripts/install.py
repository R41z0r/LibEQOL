"""Install a single GitHub release asset into the caller's checkout."""
import hashlib
import io
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import zipfile


# The composite action uses isolated Python, so import only from its own scripts.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from package import FILES


def resolve(repo, release):
    tag = release['tag_name']
    if not re.fullmatch('[0-9]+', tag):
        raise ValueError('Expected a stable numeric tag')
    name = f'LibEQOL-{tag}.zip'
    asset, = [a for a in release['assets'] if a['name'] == name]
    url = asset['browser_download_url']
    if url.lower() != f'https://github.com/{repo}/releases/download/{tag}/{name}'.lower():
        raise ValueError('Unexpected release asset URL')
    return tag, url, asset.get('digest')


def extract(root, destination, blob, digest, tag):
    if digest and digest != 'sha256:' + hashlib.sha256(blob).hexdigest():
        raise ValueError('Release asset checksum mismatch')
    target = root / destination / 'LibEQOL'
    if not destination or '..' in target.parts or not target.is_relative_to(root) or target.resolve() != target:
        raise ValueError('Use a destination inside the checkout without symlinks')
    files = {}
    with zipfile.ZipFile(io.BytesIO(blob)) as archive:
        if sum(item.file_size for item in archive.infolist()) > 32 * 1024 * 1024:
            raise ValueError('Unexpected package size')
        for item in archive.infolist():
            if item.is_dir():
                continue
            if (not re.fullmatch(r'LibEQOL/(?:LICENSE|LibEQOL\w*\.(?:lua|xml|toc)|libs/\w+/\w+\.lua)', item.filename)
                    or stat.S_IFMT(item.external_attr >> 16) not in (0, stat.S_IFREG)):
                raise ValueError(f'Unexpected file: {item.filename}')
            path = target / item.filename.split('/', 1)[1]
            if path in files or path.resolve() != path or path.is_symlink():
                raise ValueError(f'Duplicate or redirected entry: {item.filename}')
            files[path] = archive.read(item)
    manifests = ('LibEQOL.toc', 'LibEQOL_Camelot.toc')
    for name in (*FILES, *manifests):
        if not files.get(target / name, b'').strip():
            raise ValueError(f'Missing or empty {name}')
    for name in manifests:
        headers = (files[target / name]).decode('utf-8-sig').splitlines()
        values = [line.split(':', 1)[1].strip() for line in headers
                  if re.match(r'^##\s*Version\s*:', line, re.I)]
        if values != [tag]:
            raise ValueError(f'Unexpected version in {name}')
    for path in files:
        if path.exists() and not path.is_file():
            raise ValueError(f'Not a regular file: {path}')
        for parent in path.parents:
            if parent == root:
                break
            if parent.exists() and not parent.is_dir():
                raise ValueError(f'Not a directory: {parent}')
    for path, data in files.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    return [str(path.relative_to(root)) for path in files if target / 'libs/LibStub' not in path.parents]


def main():
    repo = os.environ['REPO']
    if not re.fullmatch(r'[\w.-]+/[\w.-]+', repo) or '..' in repo:
        raise ValueError('Invalid owner/repo')
    release = json.loads(subprocess.check_output(['gh', 'api', f'repos/{repo}/releases/latest']))
    tag, url, digest = resolve(repo, release)
    blob = subprocess.check_output(['curl', '--proto', '=https', '--proto-redir', '=https',
                                    '-fsSL', '--max-filesize', '16777216', url])
    root = Path(os.environ['GITHUB_WORKSPACE']).resolve()
    files = extract(root, os.environ['DESTINATION'], blob, digest, tag)
    subprocess.run(['git', '--literal-pathspecs', 'add', '-f', '--', *files], cwd=root, check=True)
    with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
        print(f'tag={tag}\nasset_url={url}', file=output)


if __name__ == '__main__':
    main()

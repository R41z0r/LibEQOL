"""Check the source load order and both manifests in the packager's ZIP."""
from pathlib import Path
import re
import stat
import sys
import xml.etree.ElementTree as ET
import zipfile

from versions import SETTINGS

SETTINGS_FILES = ['LibEQOLSettings' + name + '.lua' for name in SETTINGS]
LOADS = {
    'LibEQOL.xml': SETTINGS_FILES + ['LibEQOLSettingsTemplates.xml', 'LibEQOLEditMode.lua', 'LibEQOL.lua'],
    'LibEQOLEditModePrivate.xml': ['LibEQOLEditModePrivate.lua', 'LibEQOLEditMode.lua'],
    'LibEQOLNativeEditMode.xml': ['LibEQOLNativeEditMode.lua'],
    'LibEQOLDebugMode.xml': ['LibEQOLDebugMode.lua'],
    'LibEQOLSettingsTemplates.xml': [],
}
STUB = 'libs/LibStub/LibStub.lua'
FILES = {'LICENSE', STUB, 'libs/LibNicknameShare/LibNicknameShare.lua', *LOADS}
for dependencies in LOADS.values():
    FILES.update(dependencies)


def expected(tag):
    for name, deps in LOADS.items():
        root = ET.parse(name).getroot()
        ns = '{http://www.blizzard.com/wow/ui/}'
        refs = [(node.tag, node.get('file')) for node in root.iter()
                if node.tag.endswith(('}Script', '}Include')) or 'file' in node.attrib]
        if root.tag != ns + 'Ui' or refs != [(ns + ('Include' if f.endswith('.xml') else 'Script'), f) for f in deps]:
            raise ValueError(f'Unexpected references or load order in {name}: {refs}')
    toc = Path('LibEQOL.toc').read_text()
    if [line.strip() for line in toc.splitlines() if line.strip() and not line.startswith('#')] != [STUB, 'LibEQOL.xml']:
        raise ValueError('Load LibStub before LibEQOL.xml')
    for key, value in [('Version', '@project-version@'), ('X-Curse-Project-ID', '1395337')]:
        found = re.findall(r'^##[ \t]*' + key + r'[ \t]*:[ \t]*(.*)$', toc, re.M | re.I)
        if found != [value]:
            raise ValueError(f'Expected exactly one {key}: {value}')
    toc = toc.replace('@project-version@', tag)
    retail, forever, body = toc.split('\n', 2)
    for header, prefix in [(retail, 'Interface'), (forever, 'Interface-Forever')]:
        if not re.fullmatch('## ' + prefix + r': [0-9]+(, [0-9]+)*', header):
            raise ValueError(f'Invalid interface: {header}')
    members = {name: Path(name).read_bytes() for name in FILES}
    if not all(data.strip() for data in members.values()):
        raise ValueError('Empty runtime file')
    members['LibEQOL.toc'] = (retail + '\n' + body).encode()
    members['LibEQOL_Camelot.toc'] = (forever.replace('-Forever', '') + '\n' + body).encode()
    return {'LibEQOL/' + name: data.replace(b'\r\n', b'\n') for name, data in members.items()}


def verify(path, tag=None):
    if tag is None:
        tag = Path(path).stem.removeprefix('LibEQOL-')
    if not tag or Path(path).name != f'LibEQOL-{tag}.zip':
        raise ValueError('Unexpected archive name')
    pending = expected(tag)
    directories = {str(p) + '/' for name in pending for p in Path(name).parents if str(p) != '.'}
    with zipfile.ZipFile(path) as archive:
        for item in archive.infolist():
            name = item.filename
            kind = stat.S_IFMT(item.external_attr >> 16)
            if item.is_dir() and name in directories and kind in (0, stat.S_IFDIR):
                directories.remove(name)
                continue
            if name not in pending or kind not in (0, stat.S_IFREG):
                raise ValueError(f'Unexpected or duplicate entry: {name}')
            data = pending.pop(name)
            if item.file_size > 2 * len(data) or archive.read(item).replace(b'\r\n', b'\n') != data:
                raise ValueError(f'Content mismatch: {name}')
    if pending:
        raise ValueError(f'Missing files: {sorted(pending)}')
    print(f'Validated {path} against source and both TOCs')


if __name__ == '__main__':
    verify(*sys.argv[1:])

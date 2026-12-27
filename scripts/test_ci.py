"""Offline regression tests for selection, revisions, packaging and installation."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import check
import install
import package
import versions
import prepare_upload


class Checks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()

    def test_docs(self):
        self.assertTrue(check.docs_only(['docs', 'README.md', 'README-curse.md']))
        for file in ('CHANGELOG.md', 'LibEQOL.lua', '.pkgmeta', 'action.yml', 'scripts/check.py'):
            self.assertFalse(check.docs_only(['README.md', file]))
        self.assertFalse(check.docs_only([]))

    def test_revision(self):
        for bad in (1000, -1, True):
            with self.assertRaises(ValueError):
                versions.number(dict(major=1, minor=0, patch=bad))

    def test_collision(self):
        previous = Path('LibEQOLEditMode.lua').read_bytes() + b'-- older behavior\n'
        with patch.dict(versions.GROUPS, {'editmode': ['LibEQOLEditMode.lua']}, clear=True), \
                patch('versions.subprocess.check_output', return_value=previous):
            with self.assertRaisesRegex(ValueError, 'must be at least'):
                versions.validate('base')

    def test_libstub_decimal_limit(self):
        self.assertEqual(versions.checked(10**14 - 1), 10**14 - 1)
        with self.assertRaises(ValueError):
            versions.number(dict(major=100000000, minor=0, patch=1))

    def test_notes(self):
        valid = '## [30] - 2026-12-27\n\n- Update\n'
        check.check_notes('30', valid)
        for notes in ('## [30]\n', valid + valid, '## [31]\n' + valid,
                      '## [30]xyz\n- Update', '## [30]\n<!-- - Example -->'):
            with self.subTest(notes=notes), self.assertRaises(ValueError):
                check.check_notes('30', notes)

    def test_tag_order(self):
        tags = ['29', '30-alpha1', '30-beta2', '30-beta10', '30', '31']
        self.assertEqual(sorted(reversed(tags), key=check.release_key), tags)
        with patch('check.git', return_value=b'29\n30-beta10\n30\nv1.0.0\n'):
            self.assertEqual(check.previous_release('30'), 'refs/tags/30-beta10')
            with self.assertRaises(ValueError):
                check.previous_release('29')

    def test_toc_metadata(self):
        source = Path('LibEQOL.toc').read_text()
        for bad in (source.replace('1395337', '1'), source.replace('## Version:', '## Notes2: ## Version:'),
                    source + '\n## version: 123\n'):
            with patch.object(Path, 'read_text', return_value=bad), self.assertRaises(ValueError):
                package.expected('29')

    def test_install_preflight(self):
        members = package.expected('29')
        dest = self.root / 'vendor/LibEQOL'
        dest.mkdir(parents=True)
        old = dest / 'LibEQOL.lua'
        old.write_bytes(b'old')
        cases = [
            {name: data for name, data in members.items() if name != 'LibEQOL/LibEQOL.lua'},
            {**members, 'LibEQOL/LibEQOLSettingsTemplates.xml': b''},
            package.expected('28'),
            members,
        ]
        for data in cases:
            if data is members:
                (dest / 'LibEQOL_Camelot.toc').mkdir()
            path = self.root / 'release.zip'
            with zipfile.ZipFile(path, 'w') as archive:
                for name, content in data.items():
                    archive.writestr(name, content)
            with self.assertRaises(ValueError):
                install.extract(self.root, 'vendor', path.read_bytes(), None, '29')
            self.assertEqual(old.read_bytes(), b'old')
            self.assertFalse((dest / 'LICENSE').exists())

    def test_staged_bytes(self):
        with patch('check.git', side_effect=[b'100644 123 0\tpart.lua\0', b'bad )\n']) as git:
            check.snapshot(self.root)
        git.assert_called_with('cat-file', 'blob', b'123')
        self.assertEqual((self.root / 'part.lua').read_bytes(), b'bad )\n')

    def test_upload_failure(self):
        script = self.root / 'release.sh'
        script.write_text('''if false; then
( cd "$releasedir" && zip -X -r "$archive" "${zip_root_dirs[@]}" )
fi
return_code=0
upload_github_asset() { test "$2" != "$fail"; }
archive_name=LibEQOL-29.zip
upload_github_asset "$release_id" "$archive_name" "$archive"
upload_github_asset "$release_id" "release.json" "$versionfile"
exit "$return_code"
''')
        prepare_upload.prepare(script)
        for failed, expected in [('none', 0), ('LibEQOL-29.zip', 1), ('release.json', 1)]:
            run = subprocess.run(['bash', str(script)], env={'fail': failed})
            self.assertEqual(run.returncode, expected)
        with self.assertRaises(ValueError):
            prepare_upload.prepare(script)

    def test_asset(self):
        url = 'https://github.com/R41z0r/LibEQOL/releases/download/29/LibEQOL-29.zip'
        asset = dict(name='LibEQOL-29.zip', browser_download_url=url)
        release = dict(tag_name='29', assets=[dict(name='release.json'), asset])
        self.assertEqual(install.resolve('R41z0r/LibEQOL', release)[:2], ('29', url))
        release['assets'].append(asset)
        with self.assertRaises(ValueError):
            install.resolve('R41z0r/LibEQOL', release)

    def test_package(self):
        path = self.root / 'LibEQOL-29.zip'
        members = package.expected('29')
        with zipfile.ZipFile(path, 'w') as archive:
            for name, data in members.items():
                archive.writestr(name, data)
        package.verify(path, '29')
        files = install.extract(self.root, 'vendor', path.read_bytes(), None, '29')
        self.assertIn('vendor/LibEQOL/LibEQOL.xml', files)
        self.assertNotIn('vendor/LibEQOL/libs/LibStub/LibStub.lua', files)
        with self.assertRaises(ValueError):
            install.extract(self.root, 'other', path.read_bytes(), 'sha256:bad', '29')
        with zipfile.ZipFile(path, 'a') as archive:
            archive.writestr('../outside', 'unexpected')
        with self.assertRaises(ValueError):
            package.verify(path)
        with self.assertRaises(ValueError):
            install.extract(self.root, 'other', path.read_bytes(), None, '29')
        self.assertFalse((self.root / 'other').exists())


if __name__ == '__main__':
    unittest.main()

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
import pr_coverage
import release_coverage as coverage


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

    def test_publisher_notes(self):
        (self.root / '.packager').mkdir()
        meta = 'manual-changelog:\n  filename: CHANGELOG.md\n'
        (self.root / '.pkgmeta').write_text(meta)
        for tag in ('30', '30-beta1', '30-alpha1'):
            heading = f'## [{tag}] - 2026-12-27\n'
            section = heading + '\n### Fixed\n\n- Current change\n'
            history = '# Changelog\n\n' + section + '<!-- private -->\n\n## [29]\n- Old change\n'
            (self.root / 'CHANGELOG.md').write_text(history)
            prepare_upload.prepare_notes(self.root, tag)
            self.assertEqual((self.root / '.packager/release-notes.md').read_text(), section)
            self.assertIn('filename: .packager/release-notes.md',
                          (self.root / '.packager/release.pkgmeta').read_text())
            self.assertEqual((self.root / 'CHANGELOG.md').read_text(), history)
            self.assertEqual((self.root / '.pkgmeta').read_text(), meta)
        with self.assertRaises(ValueError):
            prepare_upload.prepare_notes(self.root, '30')
        (self.root / '.pkgmeta').write_text('manual-changelog: other.md')
        with self.assertRaises(ValueError):
            prepare_upload.prepare_notes(self.root, tag)

    def test_release_coverage(self):
        run = dict(event='push', head_sha='abc', head_branch='30-beta1', id=12,
                   run_attempt=2, status='in_progress')
        built = dict(name='build', head_sha='abc', status='completed', conclusion='success')
        with patch.object(coverage, 'fetch') as fetch, patch.object(coverage.time, 'sleep'):
            self.assertFalse(coverage.covered('abc', set()))
            fetch.assert_not_called()
            for different in (dict(head_sha='other'), dict(event='pull_request'), dict(head_branch='30')):
                fetch.return_value = {'workflow_runs': [{**run, **different}]}
                self.assertFalse(coverage.covered('abc', {'30-beta1'}))
            fetch.side_effect = [{'workflow_runs': []}, {'workflow_runs': [run]},
                                 {'jobs': []}, {'jobs': [dict(built, status='in_progress')]},
                                 {'jobs': [built]}]
            self.assertTrue(coverage.covered('abc', {'30-beta1'}))
            fetch.assert_called_with('runs/12/attempts/2/jobs')

    def test_incomplete_release_falls_back(self):
        run = dict(event='push', head_sha='abc', head_branch='30', id=11, run_attempt=1, status='completed')
        built = dict(name='build', head_sha='abc', status='completed', conclusion='success')
        with patch.object(coverage, 'fetch') as fetch, patch.object(coverage.time, 'sleep'):
            for change in (dict(conclusion='cancelled'), dict(conclusion='failure'),
                           dict(conclusion='skipped'), dict(name='publish'), dict(head_sha='other')):
                fetch.side_effect = [{'workflow_runs': [run]}, {'jobs': [{**built, **change}]}]
                self.assertFalse(coverage.covered('abc', {'30'}))
            fetch.side_effect = [{'workflow_runs': [dict(run, status='queued')]}] + [{'jobs': []}] * 13
            self.assertFalse(coverage.covered('abc', {'30'}))

    @patch('release_coverage.print')
    def test_branch_revision_check_is_required(self, log):
        output = self.root / 'outputs'
        with patch.dict('os.environ', GITHUB_OUTPUT=str(output)), \
                patch.object(coverage, 'git', side_effect=[b'abc', b'30'] * 3), \
                patch.object(coverage, 'covered', side_effect=[OSError(), True, True]), \
                patch.object(versions, 'validate', side_effect=[ValueError('stale version'), None]) as validate:
            coverage.main('base')
            log.assert_called_once()
            self.assertFalse(output.exists())
            with self.assertRaises(ValueError):
                coverage.main('base')
            self.assertFalse(output.exists())
            coverage.main('base')
            validate.assert_called_with('base')
            self.assertEqual(output.read_text(), 'covered=true\n')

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


class PullRequestCoverage(unittest.TestCase):
    def setUp(self):
        self.pull = dict(number=18, head=dict(sha='abc'), base=dict(sha='base'))
        self.run = dict(id=10, run_attempt=2, event='pull_request', status='in_progress',
                        head_sha='abc', head_branch='feature/test', head_repository=dict(full_name='owner/repo'),
                        pull_requests=[self.pull])
        self.step = dict(name='Run full validation', status='in_progress', conclusion=None)
        self.job = dict(name='validate', head_sha='abc', status='in_progress',
                        conclusion=None, steps=[self.step])
        sleep = patch.object(pr_coverage.time, 'sleep')
        self.sleep = sleep.start()
        self.addCleanup(sleep.stop)

    def match(self, *responses):
        with patch.object(pr_coverage, 'fetch', side_effect=responses) as api:
            result = pr_coverage.matching_run('owner/repo', 'feature/test', 'abc')
            self.assertEqual(api.call_count, len(responses))
            if result:
                self.assertEqual(api.call_args.args[1], 'actions/runs/10/attempts/2/jobs')
            return result

    def test_wait_for_full_validation(self):
        pulls = [self.pull]
        runs = dict(workflow_runs=[self.run])
        self.assertEqual(self.match(
            pulls, dict(workflow_runs=[]),
            pulls, dict(workflow_runs=[dict(self.run, status='queued')]),
            pulls, runs, dict(jobs=[dict(self.job, steps=[])]),
            pulls, runs, dict(jobs=[self.job])), 10)
        self.assertEqual(self.sleep.call_count, 3)

    def test_completed_validation_and_skipped_steps(self):
        done = dict(status='completed', conclusion='success')
        runs = dict(workflow_runs=[dict(self.run, **done)])
        for outcome in ('success', 'skipped', 'failure', 'cancelled'):
            step = dict(self.step, status='completed', conclusion=outcome)
            job = dict(self.job, steps=[step], **done)
            self.assertEqual(self.match([self.pull], runs, dict(jobs=[job])),
                             10 if outcome == 'success' else None)

    def test_same_commit_is_not_enough(self):
        self.assertIsNone(self.match([]))
        self.assertIsNone(self.match(*[[dict(self.pull, head=dict(sha='old'))]] * 3))
        for change in (dict(head_branch='other'), dict(head_repository=dict(full_name='fork/repo')),
                       dict(head_sha='old'), dict(event='push'), dict(pull_requests=[]),
                       dict(pull_requests=[dict(self.pull, number=19)]),
                       dict(pull_requests=[dict(self.pull, base=dict(sha='old'))])):
            runs = dict(workflow_runs=[dict(self.run, **change)])
            self.assertIsNone(self.match(*([self.pull], runs) * 3))

    def test_missing_cancelled_or_stalled_check_falls_back(self):
        self.assertIsNone(self.match(*([self.pull], dict(workflow_runs=[])) * 3))
        for conclusion in ('failure', 'cancelled', 'skipped'):
            newer = dict(self.run, id=11, status='completed', conclusion=conclusion)
            self.assertIsNone(self.match([self.pull], dict(workflow_runs=[newer, self.run])))
        queued = dict(workflow_runs=[dict(self.run, status='queued')])
        self.assertIsNone(self.match(*([self.pull], queued) * 11))

    def test_wrong_job_or_step_cannot_cover_a_push(self):
        done = dict(status='completed', conclusion='success')
        runs = dict(workflow_runs=[dict(self.run, **done)])
        for change in (dict(head_sha='other'), dict(name='Branch checks'), dict(steps=[]),
                       dict(steps=[dict(self.step, name='Check whitespace and select tests')])):
            job = {**self.job, **done, **change}
            self.assertIsNone(self.match([self.pull], runs, dict(jobs=[job])))

    def test_api_error_cannot_skip_branch_checks(self):
        env = dict(GITHUB_REPOSITORY='owner/repo', GITHUB_REF_NAME='branch', GITHUB_SHA='abc')
        with patch.dict('os.environ', env), patch.object(pr_coverage, 'print'), \
                patch.object(pr_coverage, 'fetch', side_effect=TimeoutError), patch.object(Path, 'open') as output:
            pr_coverage.main()
            output.assert_not_called()


if __name__ == '__main__':
    unittest.main()

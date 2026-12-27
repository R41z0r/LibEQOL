"""Use the verified artifact in place of the pinned packager's zip command."""
from pathlib import Path
import sys

from check import check_notes


def prepare(path):
    source = path.read_text()
    anchor = '( cd "$releasedir" && zip -X -r "$archive" "${zip_root_dirs[@]}" )'
    if source.count(anchor) != 1:
        raise ValueError('Packager archive step changed')
    replacement = """cp "${VERIFIED_ZIP:?Missing verified ZIP}" "$archive" || exit 1
    python3 -B "$topdir/scripts/package.py" "$archive" "$GITHUB_REF_NAME" || exit 1"""
    # The upstream function otherwise discards individual asset failures.
    for name in ('"$archive_name" "$archive"', '"release.json" "$versionfile"'):
        call = 'upload_github_asset "$release_id" ' + name
        if source.count(call) != 1:
            raise ValueError('Packager GitHub upload step changed')
        source = source.replace(call, call + ' || return_code=1')
    path.write_text(source.replace(anchor, replacement))


def prepare_notes(root, tag):
    # Keep the tracked changelog and local packager defaults untouched.
    notes = check_notes(tag, (root / 'CHANGELOG.md').read_text())
    meta = (root / '.pkgmeta').read_text()
    field = '  filename: CHANGELOG.md'
    if meta.splitlines().count(field) != 1:
        raise ValueError('Expected the manual CHANGELOG.md entry in .pkgmeta')
    output = root / '.packager'
    (output / 'release-notes.md').write_text(notes)
    (output / 'release.pkgmeta').write_text(meta.replace(field, '  filename: .packager/release-notes.md'))


if __name__ == '__main__':
    prepare_notes(Path.cwd(), sys.argv[2])
    prepare(Path(sys.argv[1]))

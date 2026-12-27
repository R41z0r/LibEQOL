"""Use the verified artifact in place of the pinned packager's zip command."""
from pathlib import Path
import sys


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


if __name__ == '__main__':
    prepare(Path(sys.argv[1]))

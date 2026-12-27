# Checking LibEQOL

Use Python 3.10+, Lua 5.1 and Luacheck 1.2.0. From the repository root run

```sh
python3 -B scripts/check.py
python3 -B scripts/test_ci.py
```

Local checks prefer `lua5.1` and `luac5.1` and fall back to `lua` and `luac`.
Set `LUA` and `LUAC` for a specific installation. CI uses Lua 5.1.

Review the hook and scripts before enabling them in a trusted clone. Check
`git config --get core.hooksPath` and existing Git hooks first. If unused, run
`git config --local core.hooksPath .githooks`. Undo with
`git config --local --unset core.hooksPath` if there was no previous setting.
The hook checks whitespace and tests a temporary copy of the raw Git blobs, independent of local checkout filters. It never
stages changes or increments a revision. Run it manually with
`git hook run pre-commit`. Include the hook and its Python scripts together
when first staging the validation tooling. Review changes to hooks and test
scripts before working with untrusted branches.

## Library revisions

LibStub picks the highest public revision. Keep the revision in source so
embedded copies and packaged copies agree. Release 29 shipped Edit Mode
26.2.1 and Settings 25.1.1 after modifying only the build workspace.
The checks account for those published revisions when comparing older tags.

When modifying a module, run the matching command once for the candidate
and include the updated files with your changes. The default is a patch bump.
Use `minor` or `major` as a second argument for larger changes.

```sh
python3 scripts/versions.py editmode
python3 scripts/versions.py settings
python3 scripts/versions.py native
python3 scripts/versions.py debug
```

Settings shares one revision across its Lua files and templates. Settings
and Edit Mode also have matching JSON files in scripts/. The existing
bump_settings_version.py and bump_editmode_version.py entry points remain
available. Resolve conflicting revisions after rebasing on main.

## Validation and release

GitHub checks the proposed merge as `validate`. Branch pushes check
whitespace first. If a PR is open, they wait up to 40 seconds for full validation
of the same commit and base revision to start or pass. Otherwise the branch
runs its own checks. README files, this guide and the docs submodule alone
need only whitespace checks. Changes to the changelog, package metadata or
workflows trigger full checks.

When pushing a branch and release tag together, the branch verifies whitespace
and revision changes against the previous push. It reuses the release tests and
ZIP checks only after the build job succeeds for that tag and exact commit.
Missing, failed or delayed builds fall back to a full branch check. PRs and
tag builds always keep their own validation.

Headless Lua covers public and private embeds and sortable lists. Snapping
and layout events need a WoW simulator with the corresponding Blizzard UI.
Follow the setup at the top of each simulator script in scripts/. Keep test
fixtures out of the shipped addon.

Start CHANGELOG.md with one release section such as `## [30-beta1]` and at least one bullet before
creating a numeric tag or a tag ending in -alphaN or -betaN. Use a new tag
for every release. The read-only build checks against the latest earlier numeric release or prerelease,
runs the pinned packager without uploads and verifies both TOCs and every
file. Only the publisher receives write access. It rechecks the downloaded
ZIP against the tagged source and uses that artifact for distribution.
The publisher generates temporary packager metadata and notes for the leading
tag section only. The repository keeps the complete changelog.
Check the platform results before retrying a partially completed release.

The installer action uses Python 3.10+, GitHub CLI, curl and Git on the runner.
It stages files from the selected release ZIP except LibStub. Use a reviewed
action revision when updating consumers. Existing pinned releases of the
action keep their original code.

"""Reuse a successful release build only for the exact tagged branch revision."""
import json
import os
import subprocess
import sys
import time

from check import TAG, git
import versions


def fetch(endpoint):
    repo = os.environ['GITHUB_REPOSITORY']
    result = subprocess.check_output(
        ['gh', 'api', f'repos/{repo}/actions/{endpoint}'], text=True, timeout=8)
    return json.loads(result)


def covered(sha, tags):
    if not tags:
        return False
    # The branch and tag events can be delivered in either order.
    query = f'workflows/release.yml/runs?event=push&head_sha={sha}'
    for attempt in range(3):
        if attempt:
            time.sleep(2)
        runs = [run for run in fetch(query)['workflow_runs']
                if run['event'] == 'push' and run['head_sha'] == sha and run['head_branch'] in tags]
        if runs:
            break
    else:
        return False

    run = max(runs, key=lambda item: item['id'])
    endpoint = f"runs/{run['id']}/attempts/{run['run_attempt']}/jobs"
    # Never wait for publication. Only the read-only build covers the tests.
    for attempt in range(13):
        if attempt:
            time.sleep(5)
        for job in fetch(endpoint)['jobs']:
            if job['name'] == 'build' and job['head_sha'] == sha and job['status'] == 'completed':
                return job['conclusion'] == 'success'
        if run['status'] == 'completed':
            return False
    return False


def main(base):
    sha = git('rev-parse', 'HEAD').decode().strip()
    tags = {t for t in git('tag', '--points-at', 'HEAD').decode().splitlines() if TAG.fullmatch(t)}
    try:
        reuse = covered(sha, tags)
    except (OSError, subprocess.SubprocessError, KeyError, ValueError, TypeError):
        print('Could not confirm a release build. Running branch checks.')
        return
    if reuse:
        # The release compares with the last tag, the branch with the previous push.
        versions.validate(base)
        print(f'Reusing successful release checks for {sha}')
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            output.write('covered=true\n')


if __name__ == '__main__':
    main(sys.argv[1])

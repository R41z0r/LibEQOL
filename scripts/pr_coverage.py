"""Defer a push only to a matching PR that actually runs the full checks."""
import json
import os
from pathlib import Path
import subprocess
import time
from urllib.parse import urlencode


def fetch(repo, endpoint, deadline):
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise TimeoutError
    return json.loads(subprocess.check_output(
        ['gh', 'api', f'repos/{repo}/{endpoint}'], text=True, timeout=min(8, remaining)))


def matches(run, repo, branch, sha, bases):
    # The same commit can have a previous run against a different base.
    if (run['event'] != 'pull_request' or run['head_sha'] != sha or run['head_branch'] != branch
            or run['head_repository']['full_name'] != repo):
        return False
    return any(pr['number'] in bases and pr['head']['sha'] == sha and pr['base']['sha'] == bases[pr['number']]
               for pr in run['pull_requests'])


def matching_run(repo, branch, sha):
    deadline = time.monotonic() + 40
    query = urlencode({'state': 'open', 'head': f"{repo.split('/')[0]}:{branch}"})
    runs = f'actions/workflows/ci.yml/runs?event=pull_request&head_sha={sha}&per_page=100'
    for attempt in range(11):
        pulls = fetch(repo, 'pulls?' + query, deadline)
        if not pulls:
            return None
        bases = {pr['number']: pr['base']['sha'] for pr in pulls if pr['head']['sha'] == sha}
        candidates = fetch(repo, runs, deadline)['workflow_runs'] if bases else []
        run = max((r for r in candidates if matches(r, repo, branch, sha, bases)),
                  key=lambda r: r['id'], default=None)
        if not run:
            # The PR event can arrive just after the push. Conflicts may produce no run.
            if attempt >= 2:
                return None
        elif run['status'] in ('in_progress', 'completed'):
            if run['status'] == 'completed' and run['conclusion'] != 'success':
                return None
            path = f"actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs"
            jobs = fetch(repo, path, deadline)['jobs']
            job = next((j for j in jobs if j['name'] == 'validate' and j['head_sha'] == sha), None)
            if job and (job['status'] == 'in_progress' or job['conclusion'] == 'success'):
                # Documentation-only checks can be green with this step skipped.
                if any(step['name'] == 'Run full validation' and
                       (step['status'] == 'in_progress' or step['conclusion'] == 'success')
                       for step in job.get('steps', [])):
                    return run['id']
            if run['status'] == 'completed' or (job and job['status'] == 'completed'):
                return None

        remaining = deadline - time.monotonic()
        if remaining <= 0 or attempt == 10:
            break
        time.sleep(min(4 if run else 2, remaining))
    return None


def main():
    repo = os.environ['GITHUB_REPOSITORY']
    try:
        run = matching_run(repo, os.environ['GITHUB_REF_NAME'], os.environ['GITHUB_SHA'])
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.SubprocessError):
        print('::warning::Could not confirm PR validation. Running branch checks.')
        return
    if run:
        print(f'Full PR validation started or passed at https://github.com/{repo}/actions/runs/{run}')
        with Path(os.environ['GITHUB_OUTPUT']).open('a') as output:
            print('covered=true', file=output)
    else:
        print('No matching full PR validation. Running branch checks.')


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""One look at the CI runs of a commit, for scripts/ci_wait.sh.

Reads `gh run list --json databaseId,status,conclusion,workflowName,headSha,createdAt,url` from stdin and prints one line,
`<state><TAB><text>`. State: none (no run for the commit), pending, passed, failed or cancelled. The failing jobs' names come
from `gh run view <id> --json jobs`. A run that is still going but already has a failed job reports failed at once, and a job
queued for a long time (CI_WAIT_QUEUED_S, default 900) is named so a missing runner shows. CI_WAIT_GH names the gh command.
Python 3.11, stdlib only.
"""
from __future__ import annotations

import json
import os
import shlex
import subprocess
import sys
from datetime import datetime, timezone

GOOD = {"success", "skipped", "neutral"}
BAD_JOB = {"failure", "timed_out", "startup_failure", "action_required"}


def gh_jobs(run_id: int) -> list[dict]:
    cmd = shlex.split(os.environ.get("CI_WAIT_GH", "gh")) + ["run", "view", str(run_id), "--json", "jobs"]
    result = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if result.returncode != 0:
        return []
    try:
        return json.loads(result.stdout).get("jobs", [])
    except (ValueError, AttributeError):
        return []


def age_seconds(stamp: str | None) -> float:
    if not stamp:
        return 0.0
    when = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    return (datetime.now(timezone.utc) - when).total_seconds()


def classify(runs: list[dict]) -> tuple[str, str]:
    if not runs:
        return "none", ""
    failed: list[str] = []
    pending: list[str] = []
    cancelled = 0
    jobs_total = 0
    for run in runs:
        name = run.get("workflowName") or "run"
        status, conclusion = run.get("status"), run.get("conclusion")
        if status == "completed" and conclusion in GOOD:
            continue
        if status == "completed" and conclusion == "cancelled":
            cancelled += 1
            continue
        jobs = gh_jobs(run["databaseId"])
        jobs_total += len(jobs)
        bad = [j["name"] for j in jobs if j.get("conclusion") in BAD_JOB]
        if status == "completed":
            failed.append(f"{name}: " + (", ".join(bad) if bad else f"run {conclusion}") + f" ({run.get('url', '')})")
            continue
        if bad:
            failed.append(f"{name}: " + ", ".join(bad) + " (run still going)")
            continue
        queued_limit = float(os.environ.get("CI_WAIT_QUEUED_S", "900"))
        waiting = [
            f"'{j['name']}' queued {int(age_seconds(j.get('startedAt') or run.get('createdAt')) // 60)} min, no runner assigned"
            for j in jobs
            if j.get("status") in ("queued", "waiting", "pending")
            and age_seconds(j.get("startedAt") or run.get("createdAt")) > queued_limit
        ]
        done = sum(1 for j in jobs if j.get("status") == "completed")
        pending.append(f"{name} {done}/{len(jobs)} jobs done" + (f"; {'; '.join(waiting)}" if waiting else ""))
    if failed:
        return "failed", "; ".join(failed)
    if pending:
        return "pending", "; ".join(pending)
    if cancelled == len(runs):
        return "cancelled", "every run was cancelled (a newer push to the branch replaces the run: wait for that commit)"
    return "passed", f"{len(runs)} run(s)"


def main() -> int:
    sha = sys.argv[1] if len(sys.argv) > 1 else ""
    runs = json.load(sys.stdin)
    runs = [r for r in runs if not sha or r.get("headSha", sha) == sha]
    state, text = classify(runs)
    print(f"{state}\t{text}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

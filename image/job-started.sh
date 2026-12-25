#!/usr/bin/env bash
# The runner's job-started hook (ACTIONS_RUNNER_HOOK_JOB_STARTED): holds a runner to the jobs of one
# ref, RUNNER_ONLY_REF. GitHub hands a repository's runner every job that names its labels, whatever
# the branch, and a job leaves things behind for the next one: the cache, the runner's own files.
#
# A failed hook fails the job, but the runner still runs its steps that say `if: always()`. So a
# refusal ends the runner's worker, this script's parent, before the first step. The runner then
# reports the job as failed and waits for the next one. See README.md, "A runner for one ref".
set -euo pipefail

only="${RUNNER_ONLY_REF:-}"
ref="${GITHUB_REF:-}"
# <owner>/<repo>/.github/workflows/<file>@<ref>: the version of the workflow this job runs.
workflow_ref="${GITHUB_WORKFLOW_REF:-}"
workflow_ref="${workflow_ref#*@}"

if [ -z "$only" ]; then
  echo "[github-runner] This runner takes the jobs of every ref; RUNNER_ONLY_REF holds it to one"
  exit 0
fi
if [ "$ref" = "$only" ] && [ "$workflow_ref" = "$only" ]; then
  echo "[github-runner] A job of $only, the one ref this runner works for"
  exit 0
fi

# Cancelling the job must not end this script before it has ended the worker.
trap '' INT TERM
echo "::error title=Refused by the runner::This runner works for $only alone. The job is of ${ref:-no ref}, by the workflow of ${workflow_ref:-no ref}. No step of it ran."
# The line above reaches GitHub in this time. The runner kills a cancelled hook after 10 seconds.
sleep "${RUNNER_REFUSAL_GRACE:-3}"
kill -KILL "$PPID"
exit 1

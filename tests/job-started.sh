#!/usr/bin/env bash
# What the job-started hook lets through and what it ends. Each case runs the hook as the runner's
# worker does, as its direct child, in a worker that goes on after a failed hook, as the runner does
# with every step that says `if: always()`.
#
#   bash tests/job-started.sh
set -euo pipefail

hook="$(cd "$(dirname "$0")/../image" && pwd)/job-started.sh"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
workflow=OWNER/REPO/.github/workflows/deploy.yml
failed=0

# A worker that waits for its hook and goes on to the step. CANCELLED: it ends its hook first, as the
# runner does when a job is cancelled.
# shellcheck disable=SC2016
worker='bash -e "$HOOK" & hook=$!
if [ -n "${CANCELLED:-}" ]; then sleep 0.3; kill -INT "$hook"; kill -TERM "$hook"; fi
wait "$hook" || true
touch "$STEP"'

# expect <runs|refused> <name> [NAME=value ...]: does a step after the hook still run?
expect() {
  local wanted="$1" name="$2" ran=refused
  shift 2
  rm -f "$scratch/step"
  {
    env -u RUNNER_ONLY_REF -u GITHUB_REF -u GITHUB_WORKFLOW_REF RUNNER_REFUSAL_GRACE=0 HOOK="$hook" \
      STEP="$scratch/step" "$@" bash -c "$worker" >"$scratch/log" 2>&1 || true
  } 2>/dev/null
  if [ -f "$scratch/step" ]; then ran=runs; fi
  if [ "$ran" = "$wanted" ]; then
    echo "ok   $name"
    return
  fi
  failed=1
  echo "FAIL $name: wanted $wanted, got $ran"
  sed 's/^/     /' "$scratch/log"
}

main=refs/heads/main

expect runs 'a runner without a ref of its own takes every job' \
  GITHUB_REF=refs/heads/topic "GITHUB_WORKFLOW_REF=$workflow@refs/heads/topic"
expect runs 'a job of the ref, by the workflow of the ref' \
  RUNNER_ONLY_REF=$main GITHUB_REF=$main "GITHUB_WORKFLOW_REF=$workflow@$main"

expect refused 'a job of another branch' \
  RUNNER_ONLY_REF=$main GITHUB_REF=refs/heads/topic "GITHUB_WORKFLOW_REF=$workflow@refs/heads/topic"
expect refused 'a job of a pull request' \
  RUNNER_ONLY_REF=$main GITHUB_REF=refs/pull/7/merge "GITHUB_WORKFLOW_REF=$workflow@refs/pull/7/merge"
expect refused 'a branch whose name begins as the ref does' \
  RUNNER_ONLY_REF=$main GITHUB_REF=$main-2 "GITHUB_WORKFLOW_REF=$workflow@$main-2"
expect refused 'a tag that bears the name of the branch' \
  RUNNER_ONLY_REF=$main GITHUB_REF=refs/tags/main "GITHUB_WORKFLOW_REF=$workflow@refs/tags/main"
expect refused 'the workflow of another branch, on the ref' \
  RUNNER_ONLY_REF=$main GITHUB_REF=$main "GITHUB_WORKFLOW_REF=$workflow@refs/heads/topic"
expect refused 'the workflow of a branch whose name ends as the ref does' \
  RUNNER_ONLY_REF=$main GITHUB_REF=$main "GITHUB_WORKFLOW_REF=$workflow@refs/heads/topic@$main"
expect refused 'a job that names no ref' RUNNER_ONLY_REF=$main
expect refused 'a job cancelled while the refusal waits' \
  RUNNER_ONLY_REF=$main GITHUB_REF=refs/heads/topic RUNNER_REFUSAL_GRACE=1 CANCELLED=1

exit "$failed"

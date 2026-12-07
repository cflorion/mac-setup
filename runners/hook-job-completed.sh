#!/usr/bin/env bash
# ACTIONS_RUNNER_HOOK_JOB_COMPLETED of the runner-pool runners: tells RunnerBar
# which job runs on this Mac. Never fails the job.
set -euo pipefail
"$(dirname "${BASH_SOURCE[0]}")/runner-pool.sh" hook completed || true

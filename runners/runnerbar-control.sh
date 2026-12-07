#!/usr/bin/env bash
# RunnerBar control adapter (pause|resume) for runner-pool: turns this Mac's
# runners off or on. Running jobs always finish.
set -euo pipefail
exec "$(dirname "${BASH_SOURCE[0]}")/runner-pool.sh" control "${1:-}"

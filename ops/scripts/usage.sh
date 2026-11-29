#!/usr/bin/env bash
# Usage budget for sprint sizing (ADR-0005). See ops/scripts/usage.mjs for details.
#   bash ops/scripts/usage.sh status | mark <sprint-start|sprint-end|mini-end|limit-hit> | decide
set -euo pipefail
exec node "$(dirname "$0")/usage.mjs" "$@"

#!/usr/bin/env bash
# Thin wrapper kept for compatibility; logic lives in check-storage-layout.mjs (no jq dependency).
set -euo pipefail
exec node "$(dirname "$0")/check-storage-layout.mjs" "$@"

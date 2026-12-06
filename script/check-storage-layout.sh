#!/usr/bin/env bash
set -euo pipefail

contracts=(DualPoolStaking DualPoolAdminModule DualPoolUserModule EngineHarness)

normalize() {
    jq -S '.storage[] | {label, slot, offset, type}' "$1" \
    | sed -E 's/(t_struct\([^)]*\))[0-9]+/\1/g;
                s/(t_contract\([^)]*\))[0-9]+/\1/g;
                s/(t_enum\([^)]*\))[0-9]+/\1/g'
}

# 确保 artifacts 最新，否则可能缺 storageLayout
forge build >/dev/null

for c in "${contracts[@]}"; do
    tmp="$(mktemp)"
    forge inspect "$c" storage-layout --json > "$tmp"

    if ! diff -u <(normalize "snapshots/$c.json") <(normalize "$tmp"); then
        echo "❌ storage layout changed: $c"
        rm -f "$tmp"
        exit 1
    fi
    rm -f "$tmp"
done

echo "✅ storage layout unchanged"
#!/usr/bin/env bash
set -euo pipefail

goat() {
    go run github.com/bluesky-social/goat@v0.1.2 "$@"
}

# Retry a network command up to 5 times with doubling delay
# (30s, 60s, 120s, 240s) so a brief PDS outage does not skip
# the day's backup. Added after run #47 on 2026-12-18 failed
# when the PDS export download gave up after goat's own retries.
retry() {
    local attempt=1
    local delay=30
    until "$@"; do
        if [ "$attempt" -ge 5 ]; then
            echo "Failed after $attempt attempts: $*" >&2
            return 1
        fi
        echo "Attempt $attempt failed, retrying in ${delay}s: $*" >&2
        sleep "$delay"
        attempt=$((attempt + 1))
        delay=$((delay * 2))
    done
}

# Same, for commands whose stdout goes to a file. Write to a
# temp file first so a failed attempt cannot leave partial
# output behind for the next attempt to append to.
retry_to_file() {
    local out="$1"
    shift
    local attempt=1
    local delay=30
    until "$@" > "$out.tmp"; do
        if [ "$attempt" -ge 5 ]; then
            echo "Failed after $attempt attempts: $*" >&2
            rm -f "$out.tmp"
            return 1
        fi
        echo "Attempt $attempt failed, retrying in ${delay}s: $*" >&2
        sleep "$delay"
        attempt=$((attempt + 1))
        delay=$((delay * 2))
    done
    mv "$out.tmp" "$out"
}

ACCOUNT="${1#@}"

rm -f "$ACCOUNT".car
retry goat repo export -o "$ACCOUNT".car "$ACCOUNT"
retry goat blob export "$ACCOUNT"
retry_to_file "$ACCOUNT".json goat resolve "$ACCOUNT"
if jq -e '.id | startswith("did:plc:")' "$ACCOUNT".json; then
    retry_to_file "$ACCOUNT"_plc.json goat plc data "$ACCOUNT"
    retry_to_file "$ACCOUNT"_plc_history.jsonc goat plc history "$ACCOUNT"
fi

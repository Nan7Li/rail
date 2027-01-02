#!/bin/bash
# Asks the extension's part of the core what the app asks, without a tunnel. Meant for CI.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -x build/host ] || bash tools/host.sh
dir=$(mktemp -d); cp build/core/geo* "$dir"
build/host "$dir" 19090 test fresh > "$dir/log" 2>&1 & host=$!
trap 'kill $host 2>/dev/null; true' EXIT
for _ in $(seq 40); do grep -q "^ready\|^error" "$dir/log" && break; sleep .25; done
node tools/host-test.mjs || { tail -40 "$dir/log"; exit 1; }
# What the system got to see between on and off.
sleep 2; /usr/bin/log show --last 3m --style compact --predicate 'subsystem == "io.github.nan7li.rail"' > "$dir/system"; tail -25 "$dir/system" | cut -c1-200
grep -q "memory [0-9.]* MB, at most [0-9.]* MB" "$dir/system"
grep -q "log on" "$dir/system" && grep -q "tailscale stopped" "$dir/system"
[ "$(grep -c "localhost" "$dir/system")" -ge 8 ]
# Without the app only a saved configuration starts.
mkdir "$dir/none"
if build/host "$dir/none" 19190 test > "$dir/none/log" 2>&1; then exit 1; fi
grep -q "open the app" "$dir/none/log"

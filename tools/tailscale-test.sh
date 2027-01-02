#!/bin/bash
# Joins Tailscale without an account, as far as the page where the user logs in. Meant for CI.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -x build/host ] || bash tools/host.sh
try() { # name, port, main policy
  local dir; dir=$(mktemp -d); cp build/core/geo* "$dir"
  build/host "$dir" $2 test fresh > "$dir/log" 2>&1 & local id=$!
  for _ in $(seq 40); do grep -q "^ready\|^error" "$dir/log" && break; sleep .25; done
  local code=0
  node tools/tailscale-test.mjs "$1" $2 $3 > "$dir/out" 2>&1 || code=1
  { cat "$dir/out"; echo "$1: $(sudo footprint -p $id | grep -oE "Footprint: [0-9.]+ [KMG]B|phys_footprint_peak: .*" | tr '\n' ' ')"; grep -iE "tailscale|mesh|panic" "$dir/log" | tail -15 || true; } | sed -E 's#(login.tailscale.com/a/)[a-z0-9]+#\1...#g'
  kill $id 2>/dev/null || true
  return $code
}
try "direct" 19090 DIRECT & a=$!
try "through a proxy" 19290 Proxy & b=$!
code=0; wait $a || code=1
wait $b || code=1
exit $code

#!/bin/bash
# Opens, uses and closes the nodes of a large group in the simulator, and prints how busy the main thread was.
set -euo pipefail
cd "$(dirname "$0")/.."
id=$(xcrun simctl list devices available -j | node -pe 'Object.values(JSON.parse(require("fs").readFileSync(0)).devices).flat().filter(d=>d.name.startsWith("iPhone")).at(-1).udid')
xcrun simctl bootstatus "$id" -b > /dev/null & boot=$!
brew install xcodegen > /dev/null || { sleep 20; brew install xcodegen > /dev/null; }
mkdir -p build/core && touch build/core/geoip.metadb build/core/geosite.dat
xcodegen generate > /dev/null
xcodebuild -project Rail.xcodeproj -scheme Rail -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build | grep -E "error:|BUILD"
wait $boot
xcrun simctl install "$id" build/Build/Products/Release-iphonesimulator/Rail.app
sleep 15 # a phone that has just started is busy with itself
for round in 1 2 3; do
  echo "round $round"
  xcrun simctl launch --console-pty --terminate-running-process "$id" io.github.nan7li.rail -tab proxies -demo -nodes 300 -measure 默認代理 > "frames-$round.log" 2>&1 & app=$!
  if [ $round = 3 ]; then sleep 4; sample Rail 12 -file sample.txt > /dev/null 2>&1 || true; fi
  for _ in $(seq 40); do grep -q "FRAMES done" "frames-$round.log" && break; sleep 1; done
  kill $app 2>/dev/null || true
  grep FRAMES "frames-$round.log" || { cat "frames-$round.log"; exit 1; }
done
[ -s sample.txt ] || { echo "no sample was taken"; exit 0; }
echo "== where the main thread spent its time"
sed -n '/Sort by top of stack/,/Binary Images/p' sample.txt | head -45
grep -oE "[0-9]+ +[A-Za-z_][^(]*\(in Rail\)" sample.txt | awk '{n=$1; $1=""; if(n>m[$0]) m[$0]=n} END{for(k in m) print m[k], k}' | sort -rn | head -40

#!/bin/bash
# Runs the real launcher against the real download, lets it press PLAY with no window, then opens the game properly and takes pictures.
cd "$(dirname "$0")"; mkdir -p out/shots; H="$PWD/out/home"; R=out/what-happened.txt; open -n "out/Run It Back.app" --args -home "$H" -quietplay
for i in $(seq 1 130); do sleep 3; [ $((i % 3)) = 1 ] && screencapture -x -t jpg "out/shots/launcher-$i.jpg"; grep -q "SELFTEST errors" "$H/game.log" 2>/dev/null && break; done; sleep 6; screencapture -x -t jpg out/shots/launcher-end.jpg
{ sw_vers; uname -m; echo "took about $((i * 3)) s"; echo "--- launcher"; cat "$H/launcher.log"; echo "--- game"; grep -v "^$" "$H/game.log" | tail -40; echo "--- files"; find "$H/Game" -type f | wc -l; du -sh "$H/Game"; ls -la "$H/Game/Run It Back.app/Contents/MacOS"; codesign --verify --deep --strict -v "$H/Game/Run It Back.app"; } > $R 2>&1
pkill -f "home -quietplay"; sleep 2; open -n "$H/Game/Run It Back.app" --args -logFile "$PWD/out/seen.log"; for i in $(seq 1 14); do sleep 5; screencapture -x -t jpg "out/shots/game-$i.jpg"; done
{ echo "--- with a picture"; grep -i "metal\|gfx\|renderer\|error\|exception\|shader" out/seen.log | sort | uniq -c | sort -rn | head -40; ps aux | grep -i "Run It Back" | grep -v grep | head -3; } >> $R 2>&1; cp out/seen.log out/seen.txt; pkill -f "Run It Back"; rm -rf "$H"; cut -c1-300 $R | head -90; exit 0

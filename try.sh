#!/bin/bash
# Runs the real launcher against the real download, takes pictures, then plays with no window and looks at what came of it.
cd "$(dirname "$0")"; mkdir -p out/shots; H="$PWD/out/home"; open -n "out/Run It Back.app" --args -home "$H" -quietplay
for i in $(seq 1 40); do sleep 3; screencapture -x "out/shots/$i.png" || true; if [ -f "$H/installed.list" ] && [ $i -gt 20 ]; then break; fi; done
{ cat "$H/launcher.log"; echo "--- game"; tail -60 "$H/game.log"; echo "--- files"; find "$H/Game" -maxdepth 4 | head -30; file "$H/Game/Run It Back.app/Contents/MacOS/"*; codesign -dv "$H/Game/Run It Back.app" 2>&1; } > out/what-happened.txt 2>&1
pkill -f "Run It Back" || true; du -sh "$H" >> out/what-happened.txt; rm -rf "$H"; head -c 3000 out/what-happened.txt

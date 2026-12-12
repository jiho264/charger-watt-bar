#!/bin/sh
# Build, install into ~/Applications, start at login, and launch.
# Run again after `git pull` to update.
set -eu
cd "$(dirname "$0")"
./build.sh
dest="$HOME/Applications/ChargerWatt.app"
pkill -x ChargerWatt 2>/dev/null && sleep 1 || true
mkdir -p "$HOME/Applications"
rm -rf "$dest"
cp -R build/ChargerWatt.app "$dest"
"$dest/Contents/MacOS/ChargerWatt" --enable-login
open "$dest"
echo "installed $dest"

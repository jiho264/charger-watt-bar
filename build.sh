#!/bin/sh
# Build build/ChargerWatt.app (sandboxed, ad-hoc signed).
set -eu
cd "$(dirname "$0")"
app=build/ChargerWatt.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx13.0" main.swift smc.swift graph.swift -o "$app/Contents/MacOS/ChargerWatt"
codesign --force --sign - --options runtime --entitlements sandbox.entitlements "$app"
codesign --verify --strict "$app"
echo "built $PWD/$app"

#!/bin/zsh
# Usage: zsh dmg.sh   ->   build/BolDaal.dmg
set -euo pipefail
cd "${0:A:h}"
zsh build.sh
# Updates keep their permissions only if every release is signed with the same certificate.
[[ "$(codesign -dvv build/BolDaal.app 2>&1)" == *"Authority=BolDaal Dev"* ]] || { echo "Run make-cert.sh first"; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -R build/BolDaal.app "$tmp/"
ln -s /Applications "$tmp/Applications"
hdiutil create -quiet -ov -volname BolDaal -srcfolder "$tmp" -format UDZO build/BolDaal.dmg
echo "Built $PWD/build/BolDaal.dmg"
shasum -a 256 build/BolDaal.dmg

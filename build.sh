#!/bin/zsh
# Usage: zsh build.sh   ->   build/BolDaal.app
set -euo pipefail
cd "${0:A:h}"
swift build -c release
app=build/BolDaal.app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp AppIcon.icns $app/Contents/Resources/
# The app contains this code, so its licences must travel with it.
licenses=$app/Contents/Resources/Licenses
mkdir -p $licenses
install -m 644 LICENSE $licenses/BolDaal.txt
install -m 644 .build/checkouts/FluidAudio/LICENSE $licenses/FluidAudio.txt
install -m 644 .build/checkouts/FluidAudio/ThirdPartyLicenses/{fastcluster,vbx}-LICENSE.md $licenses/
cp Info.plist $app/Contents/Info.plist
cp "$(swift build -c release --show-bin-path)/BolDaal" $app/Contents/MacOS/BolDaal
# With the certificate from make-cert.sh, permissions survive rebuilds. Without it, they reset.
identity=-
if security find-certificate -c "BolDaal Dev" >/dev/null 2>&1; then identity="BolDaal Dev"; fi
codesign --force --sign "$identity" $app
echo "Built $PWD/$app"

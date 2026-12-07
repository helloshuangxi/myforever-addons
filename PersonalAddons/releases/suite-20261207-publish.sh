#!/bin/bash
# Deploy the website and create the GitHub prerelease for the 2026-12-07 batch.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 website/ops/deploy.py --public website/public --execute --reuse-current
python3 website/ops/verify_live.py --public website/public > /dev/null && echo "verify_live passed"
D=dist; M=Manager/artifacts/releases/0.8.0; FILES=()
for z in MyForeverChat-0.10.13 MyForeverProfessions-0.5.1 MyForeverNavigator-0.9.1 MyForeverTargets-0.3.3 MyForeverOneKey-0.8.1 MyForeverSealWheel-0.1.1 MyForeverCoach-0.2.2 MyForeverMacros-0.2.4 MyForeverFieldKit-0.1.2; do FILES+=("$D/$z-Trial.zip" "$D/$z-Trial.zip.sha256"); done
for f in MyForeverManager-0.8.0-Trial-osx-arm64.dmg MyForeverManager-0.8.0-Trial-osx-x64.dmg MyForeverManager-0.8.0-Trial-win-x64-Setup.exe; do FILES+=("$M/$f" "$M/$f.sha256"); done
gh release create suite-2026.12.07 -R helloshuangxi/myforever-addons --target 01c8b23 --prerelease \
  --title "我的无限 · 九插件界面层级与管理器 0.8.0 试用版（2026-12-07）" \
  --notes-file releases/suite-20261207-RELEASE-NOTES.md "${FILES[@]}"

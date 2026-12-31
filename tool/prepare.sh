#!/usr/bin/env bash
# Generates/patches android/ + ios/ and the local signing plugin. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.."

# The plugin must exist BEFORE the app is generated: pubspec.yaml depends on it by path.
# 1) Local plugin 'kibo_signer' (certificate signing on Android + iOS).
#    Generated from Flutter's own plugin template so Gradle/Pod config always matches your Flutter version.
if [ ! -d packages/kibo_signer ]; then
  mkdir -p packages
  flutter create --template=plugin --org tz.co.kibo --project-name kibo_signer --no-pub --platforms android,ios packages/kibo_signer
  rm -rf packages/kibo_signer/example packages/kibo_signer/test
fi
# 2) Platform folders
if [ ! -d android ] || [ ! -d ios ]; then
  flutter create --org tz.co.kibo --project-name kibo_trade --no-pub --platforms android,ios .
fi
rm -f test/widget_test.dart

KT=$(find packages/kibo_signer/android -name '*.kt' -path '*main*' | head -1)
PKG=$(grep -m1 '^package ' "$KT" | sed 's/package //; s/;//' | tr -d '\r ')
CLASS=$(basename "$KT" .kt)
if [ "$CLASS" != "KiboSignerPlugin" ]; then echo "Unexpected plugin class $CLASS"; exit 1; fi
sed "s/__PKG__/$PKG/" plugin_overlay/KiboSignerPlugin.kt.tmpl > "$KT"
SW=$(find packages/kibo_signer/ios -name 'KiboSignerPlugin.swift' | head -1 || true)
if [ -z "$SW" ]; then   # older template layout: Classes/<name>.swift (never Package.swift)
  SW=$(find packages/kibo_signer/ios -name '*.swift' ! -name 'Package.swift' | head -1 || true)
fi
if [ -z "$SW" ]; then echo "Could not find the iOS plugin source file"; find packages/kibo_signer/ios; exit 1; fi
cp plugin_overlay/KiboSignerPlugin.swift "$SW"
echo "Signing plugin installed: $KT / $SW"

# 3) Android: permissions + minSdk >= 23
MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q 'android.permission.CAMERA' "$MANIFEST"; then
  python3 - "$MANIFEST" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace('<application', open('android_overlay/permissions.xml').read() + '\n    <application', 1)
open(p, 'w').write(s)
PY
fi
G=""
for f in android/app/build.gradle.kts android/app/build.gradle; do
  if [ -z "$G" ] && [ -f "$f" ]; then G="$f"; fi
done
if [ -z "$G" ]; then echo "android/app/build.gradle(.kts) not found"; exit 1; fi
sed -i.bak -E 's/minSdk = flutter\.minSdkVersion/minSdk = maxOf(23, flutter.minSdkVersion)/; s/minSdkVersion flutter\.minSdkVersion/minSdkVersion Math.max(23, flutter.minSdkVersion)/' "$G" && rm -f "$G.bak"

# 4) iOS: usage descriptions + deployment target 15.5 (ML Kit barcode scanner needs it)
python3 - <<'PY'
import plistlib
p = 'ios/Runner/Info.plist'
d = plistlib.load(open(p, 'rb'))
d['NSCameraUsageDescription'] = 'Used to scan product barcodes.'
d['NSBluetoothAlwaysUsageDescription'] = 'Used to connect to your receipt printer.'
d['NSBluetoothPeripheralUsageDescription'] = 'Used to connect to your receipt printer.'
plistlib.dump(d, open(p, 'wb'))
PY
sed -i.bak -E 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;/IPHONEOS_DEPLOYMENT_TARGET = 15.5;/g' ios/Runner.xcodeproj/project.pbxproj && rm -f ios/Runner.xcodeproj/project.pbxproj.bak
if [ -f ios/Podfile ]; then
  sed -i.bak -E "s/^# *platform :ios.*/platform :ios, '15.5'/; s/^platform :ios.*/platform :ios, '15.5'/" ios/Podfile && rm -f ios/Podfile.bak
fi
python3 tool/dark_splash.py
python3 tool/setup_notifications.py
bash tool/raise_compile_sdk.sh
echo "Platform preparation done."

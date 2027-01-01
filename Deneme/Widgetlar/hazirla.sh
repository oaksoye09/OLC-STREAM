#!/bin/bash
# Widget'ların kaynağını simülatörde tek tek çizilecek bir uygulamaya çevirir. Kullanım: hazirla.sh <boş klasör>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../../OlcStream
out=$1
mkdir -p "$out/kaynak" "$out/Deneme.app"
cp "$root"/Widget/*.swift "$root"/Shared/*.swift "$here"/*.swift "$out/kaynak/"
find "$root/Widget" "$root/Shared" -name '*.jpg' -exec cp {} "$out/Deneme.app/" \;
for file in "$root"/Widget/*.swift "$root"/Shared/*.swift; do
  perl -pi -e '
    s/^\@main$//; s/\b(file)?private (?!\()//g;
    s/\\\.widgetFamily\b/\\.denemeBoyu/g; s/\\\.showsWidgetContainerBackground\b/\\.denemeZemini/g;
    s/\bcontainerBackground\(/denemeZemini(/g;
  ' "$out/kaynak/$(basename "$file")"
done
sdk=(xcrun -sdk iphonesimulator swiftc -target "$(uname -m | sed s/aarch64/arm64/)-apple-ios18.0-simulator" -Onone)
"${sdk[@]}" -swift-version 6 -parse-as-library -enable-testing -module-name StreamCore -emit-module -emit-module-path "$out/StreamCore.swiftmodule" \
  -emit-library -static -o "$out/libStreamCore.a" "$root"/Packages/StreamCore/Sources/StreamCore/*.swift
"${sdk[@]}" -swift-version 5 -enable-bare-slash-regex -parse-as-library -module-name Deneme -I "$out" -L "$out" -lStreamCore -o "$out/Deneme.app/Deneme" "$out"/kaynak/*.swift
cat > "$out/Deneme.app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.olcayaksoy01.WidgetDeneme</string>
<key>CFBundleExecutable</key><string>Deneme</string>
<key>CFBundleName</key><string>Deneme</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>tr</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
</dict></plist>
P

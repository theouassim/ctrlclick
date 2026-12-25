#!/bin/bash
# Construit dist/ctrlclick.app. Usage : scripts/build-app.sh [debug|release]
# CTRLCLICK_DIST=dossier construit ailleurs, pour essayer sans toucher à l'app utilisée.
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-release}"
app="${CTRLCLICK_DIST:-dist}/ctrlclick.app"

python3 scripts/make-index.py
swift build -c "$config" --product ctrlclick
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Un nouveau fichier plutôt qu'une réécriture : macOS arrêterait une app ouverte dont le programme change.
rm -f "$app/Contents/MacOS/ctrlclick"
cp "$(swift build -c "$config" --show-bin-path)/ctrlclick" "$app/Contents/MacOS/ctrlclick"
rsync -a --delete Resources/icons library "$app/Contents/Resources/"
cp Resources/logo/AppIcon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>app.ctrlclick.mac</string>
  <key>CFBundleName</key><string>ctrlclick</string>
  <key>CFBundleExecutable</key><string>ctrlclick</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>fr</string></array>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>UTExportedTypeDeclarations</key><array><dict>
    <key>UTTypeIdentifier</key><string>app.ctrlclick.mac.command</string>
    <key>UTTypeDescription</key><string>ctrlclick command</string>
    <key>UTTypeConformsTo</key><array><string>public.json</string></array>
    <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>ctrlclick</string></array></dict>
  </dict></array>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>ctrlclick command</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Owner</string>
    <key>LSItemContentTypes</key><array><string>app.ctrlclick.mac.command</string></array>
  </dict></array>
  <key>NSMicrophoneUsageDescription</key><string>To dictate what you want to automate. Your voice is transcribed on this Mac.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
mkdir -p "$app/Contents/Resources/fr.lproj" "$app/Contents/Resources/en.lproj"
echo '"NSMicrophoneUsageDescription" = "Pour dicter ce que tu veux automatiser. Ta voix est transcrite sur ce Mac.";' > "$app/Contents/Resources/fr.lproj/InfoPlist.strings"
echo '"NSMicrophoneUsageDescription" = "To dictate what you want to automate. Your voice is transcribed on this Mac.";' > "$app/Contents/Resources/en.lproj/InfoPlist.strings"
codesign --force --sign - "$app"
echo "$app"

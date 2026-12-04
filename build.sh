#!/bin/zsh
# Vérifie le protocole, compile, signe : build/ADI-2 Volume.app
set -e
cd "${0:h}"
mkdir -p build
swiftc -o build/check Sources/Protocol.swift Tests/main.swift
./build/check
APP="build/ADI-2 Volume.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/"
mkdir -p "$APP/Contents/Resources"
cp Icon/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
swiftc -O -target arm64-apple-macos14.0 -o "$APP/Contents/MacOS/ADI-2 Volume" Sources/*.swift
# Identité fixe : une signature ad hoc ferait perdre l'autorisation Surveillance de l’entrée à chaque build.
# Identité absente du trousseau (autre Mac) : signature ad hoc.
ID="${SIGN_ID:-C45742B7FFA4987EBFDF75E34FF761B07C7E22CB}"
security find-identity -v -p codesigning | grep -qF -- "$ID" || ID=-
codesign --force --sign "$ID" "$APP"
codesign --verify --strict "$APP"
echo "OK : $APP"

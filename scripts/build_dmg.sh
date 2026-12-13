#!/bin/zsh
# Build a universal (Apple Silicon + Intel) Zoomer.app and package it as Zoomer.dmg.
set -euo pipefail
cd "${0:A:h}/.."

version=${1:-1.0.0}
[[ $version =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || {
    print -u2 "Usage: $0 [version] (for example: 1.0.0)"
    exit 2
}

command -v xcodegen >/dev/null || { print -u2 "XcodeGen missing: brew install xcodegen"; exit 1; }
command -v xcodebuild >/dev/null || { print -u2 "Xcode is required to build Zoomer."; exit 1; }

xcodegen generate --quiet

derived_data="$PWD/.build/xcode-release"
products="$derived_data/Build/Products/Release"
xcodebuild -project Zoomer.xcodeproj -scheme Zoomer -configuration Release \
    -derivedDataPath "$derived_data" -destination 'generic/platform=macOS' \
    CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- ARCHS='arm64 x86_64' \
    ONLY_ACTIVE_ARCH=NO MARKETING_VERSION="$version" build

app="$products/Zoomer.app"
[[ -d "$app/Contents" ]] || { print -u2 "Build did not produce $app"; exit 1; }
codesign --verify --deep --strict "$app"
archs=$(lipo -archs "$app/Contents/MacOS/Zoomer")
[[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || { print -u2 "Expected universal binary, got: $archs"; exit 1; }

mkdir -p build/releases
staging=$(mktemp -d "$PWD/build/releases/.zoomer-dmg.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT

mkdir "$staging/contents"
ditto "$app" "$staging/contents/Zoomer.app"
ln -s /Applications "$staging/contents/Applications"

output="$PWD/build/releases/Zoomer.dmg"
temporary_dmg="$staging/Zoomer.dmg"

hdiutil create -srcfolder "$staging/contents" -volname "Zoomer" -fs HFS+ \
    -format UDZO "$temporary_dmg"
hdiutil verify "$temporary_dmg"

mv -f -- "$temporary_dmg" "$output"
print "Built and verified: $output"

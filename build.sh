#!/bin/bash
set -eu
cd "$(dirname "$0")"
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
mkdir -p build
export CLANG_MODULE_CACHE_PATH="$PWD/build/cache"
app=build/TabNest.app
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Info.plist "$app/Contents/"
if [[ ! -e build/TabNest.icns || Icon.swift -nt build/TabNest.icns ]]; then
  swift Icon.swift
  mkdir -p build/TabNest.iconset
  for n in 16 32 128 256 512; do
    for scale in 1 2; do
      suffix=""; if [[ $scale == 2 ]]; then suffix="@2x"; fi
      s=$((n*scale))
      sips -z $s $s build/icon.png --out "build/TabNest.iconset/icon_${n}x${n}$suffix.png" >/dev/null
    done
  done
  swift Pack.swift
fi
cp build/TabNest.icns "$app/Contents/Resources/"
swiftc -target "arm64-apple-macosx$minimum" -swift-version 5 -O main.swift Settings.swift -o "$app/Contents/MacOS/TabNest"
# Keep the same signing identity across updates. Never fall back to ad hoc on error.
codesign -f -s "${TABNEST_SIGN_IDENTITY:-TabNest Local Code Signing}" "$app"
codesign --verify --strict "$app"
if [[ ${1:-} == dmg ]]; then
  stage=$(mktemp -d "$PWD/build/dist.XXXXXX")
  ditto "$app" "$stage/TabNest.app"
  ln -s /Applications "$stage/Applications"
  cp README.md "$stage/"
  hdiutil create -ov -srcfolder "$stage" -fs HFS+ -volname TabNest -format UDZO build/TabNest.dmg
  hdiutil verify build/TabNest.dmg
fi

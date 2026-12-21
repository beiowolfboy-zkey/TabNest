#!/bin/bash
set -eu
cd "$(dirname "$0")"
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
mkdir -p build/checks
cat main.swift Test.swift > build/checks/main.swift
swiftc -target "arm64-apple-macosx$minimum" -swift-version 5 -D TEST -module-cache-path "$PWD/build/cache" build/checks/main.swift Settings.swift -o build/Test
cp build/Test build/Helper0
cp build/Test build/Helper1

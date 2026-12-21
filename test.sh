#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
sed '/^let controller=/,$d' main.swift > build/check.swift
cat Test.swift >> build/check.swift
swiftc -module-cache-path "$PWD/build/cache" build/check.swift -o build/Test
cp build/Test build/Helper0
cp build/Test build/Helper1

#!/bin/bash
# VINDecode Build Script
set -e

cd "$(dirname "$0")"

echo "🔨 Building VINDecode..."
xcodebuild -project VINDecode.xcodeproj \
  -scheme VINDecode \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  build 2>&1

if [ $? -eq 0 ]; then
  echo "✅ Build succeeded!"
else
  echo "❌ Build failed!"
  exit 1
fi

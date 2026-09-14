#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

# Keep compiler caches inside the workspace for restricted environments.
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/ModuleCache"

./scripts/format.sh --check
swift test --disable-sandbox
xcodebuild \
  -project Gingerwrite.xcodeproj \
  -scheme Gingerwrite \
  -configuration Debug \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  build

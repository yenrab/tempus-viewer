#!/bin/sh
# Builds the TEST ONLY pass tool: tools/test-pass/.build/release/test-pass
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${BEES_ROOT:=$(cd "$here/../../.." && pwd)/project-bees}"
: "${OPENSSL_PREFIX:=/opt/homebrew/opt/openssl}"
export BEES_ROOT
swift build --package-path "$here" -c release --disable-sandbox -Xcc -I"$OPENSSL_PREFIX/include" -Xlinker -L"$OPENSSL_PREFIX/lib"
echo "built $(swift build --package-path "$here" -c release --show-bin-path)/test-pass"

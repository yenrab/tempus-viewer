#!/bin/sh
# Builds the OI-27 spike: a supervised Silica program + C host + SwiftUI app, in one executable.
# SILICA_COMPILER: path to a compiler binary from the Silica releases (the spike was run with release e53689e,
#   silica-999897-macos-applesilicon).
# SILICA_DIR: a checkout of the Silica repository (default ~/silica); the Supervisor trait unit is taken from it at
#   SILICA_COMMIT (default: the commit of release e53689e), because the release binary does not carry the standard units.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${SILICA_COMPILER:?set SILICA_COMPILER to the release compiler binary}"
SILICA_DIR=${SILICA_DIR:-$HOME/silica}
SILICA_COMMIT=${SILICA_COMMIT:-e53689ec96c92699fc996a006762d40fcc288680}
cd "$here"
mkdir -p build silica/dangerous_exposure_source/lib silica/.stdlib
git -C "$SILICA_DIR" show "$SILICA_COMMIT:compiler/stdlib/Supervisor.silica" > silica/.stdlib/Supervisor.silica
clang -O2 -mmacosx-version-min=26.0 -c host/viewer_host.c -o build/viewer_host.o
ar rcs silica/dangerous_exposure_source/lib/libviewer_host.a build/viewer_host.o
printf 'dangerous_viewer_sup.silica\n.stdlib/Supervisor.silica\n' > silica/silica.config
(cd silica && "$SILICA_COMPILER" > ../build/compile.log 2>&1 && grep -q "Compilation complete" ../build/compile.log) || { tail -30 build/compile.log; exit 1; }
for f in silica/__silica_runtime silica/dangerous_viewer_sup silica/.stdlib/Supervisor; do
  clang -mmacosx-version-min=26.0 -c -x assembler "$f.sams" -o "build/$(basename "$f").o"
done
swiftc -O -parse-as-library -import-objc-header host/viewer_host.h app/App.swift \
  build/__silica_runtime.o build/dangerous_viewer_sup.o build/Supervisor.o \
  silica/dangerous_exposure_source/lib/libviewer_host.a -o spike
echo "built $here/spike"

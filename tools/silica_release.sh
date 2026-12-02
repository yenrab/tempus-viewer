#!/bin/sh
# The Silica release a build uses (requirement 2.9: the latest release unless a ruling says otherwise; no version pinned).
# Sourced by a build script, never run alone. Before sourcing, the caller may set:
#   SILICA_RELEASE    a release tag, compiler-<commit>. Default: the latest release, looked up on GitHub.
#   SILICA_COMPILER   that release's compiler binary. Default: the release's asset for this machine, downloaded into
#                     $SILICA_DEPS/compiler/<commit>/ (kept between builds).
#   SILICA_ROOT       a clone of the public Silica repository, checked out here at the release's commit (OI-18): the
#                     standard units the release binary does not carry come from it. Default: $SILICA_DEPS/silica.
#   SILICA_DEPS       where the downloads go (the caller sets it; never a temporary directory).
# Afterwards SILICA_RELEASE, SILICA_COMMIT, SILICA_COMPILER and SILICA_ROOT are set and exported, or the script has exited.
repo=Silica-Language-and-Compiler/silica
: "${SILICA_DEPS:?the caller sets SILICA_DEPS}"
: "${SILICA_ROOT:=$SILICA_DEPS/silica}"
if [ -z "${SILICA_RELEASE:-}" ]; then
    SILICA_RELEASE=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])') \
        || { echo "could not look up the latest Silica release; set SILICA_RELEASE"; exit 2; }
fi
case "$SILICA_RELEASE" in
    compiler-*) SILICA_COMMIT=${SILICA_RELEASE#compiler-} ;;
    *) echo "SILICA_RELEASE must be a release tag, compiler-<commit>: $SILICA_RELEASE"; exit 2 ;;
esac
if [ -z "${SILICA_COMPILER:-}" ]; then
    case "$(uname -s)-$(uname -m)" in
        Darwin-arm64) plat=macos-applesilicon ;;
        Linux-aarch64) plat=linux-aarch64 ;;
        Linux-x86_64) plat=linux-x86_64 ;;
        *) echo "no Silica release compiler for $(uname -s) $(uname -m)"; exit 2 ;;
    esac
    cdir="$SILICA_DEPS/compiler/$SILICA_COMMIT"
    SILICA_COMPILER=$(ls "$cdir"/silica-*-"$plat" 2>/dev/null | head -1)
    if [ -z "$SILICA_COMPILER" ]; then
        # the plain compiler for this machine: silica-<n>-<platform>, not a cross compiler (silica-<n>-<target>-<platform>)
        url=$(curl -fsSL "https://api.github.com/repos/$repo/releases/tags/$SILICA_RELEASE" | PLAT=$plat python3 -c '
import json, os, re, sys
names = [a for a in json.load(sys.stdin)["assets"] if re.fullmatch(r"silica-[0-9]+-" + os.environ["PLAT"], a["name"])]
print(names[0]["browser_download_url"] if len(names) == 1 else "")') || url=
        [ -n "$url" ] || { echo "release $SILICA_RELEASE has no single compiler asset for $plat"; exit 2; }
        mkdir -p "$cdir"
        curl -fsSL -o "$cdir/${url##*/}.part" "$url" || { echo "download failed: $url"; exit 2; }
        mv "$cdir/${url##*/}.part" "$cdir/${url##*/}"
        chmod +x "$cdir/${url##*/}"
        SILICA_COMPILER="$cdir/${url##*/}"
    fi
fi
[ -x "$SILICA_COMPILER" ] || { echo "no compiler at $SILICA_COMPILER"; exit 2; }
mkdir -p "$(dirname "$SILICA_ROOT")"
[ -d "$SILICA_ROOT/.git" ] || git clone -q "https://github.com/$repo" "$SILICA_ROOT"
git -C "$SILICA_ROOT" cat-file -e "$SILICA_COMMIT^{commit}" 2>/dev/null || git -C "$SILICA_ROOT" fetch -q origin --tags
git -C "$SILICA_ROOT" checkout -q "$SILICA_COMMIT"
[ "$(git -C "$SILICA_ROOT" rev-parse HEAD)" = "$SILICA_COMMIT" ] || { echo "SILICA_ROOT is not at $SILICA_COMMIT"; exit 2; }
export SILICA_RELEASE SILICA_COMMIT SILICA_COMPILER SILICA_ROOT
echo "Silica release $SILICA_RELEASE ($(git -C "$SILICA_ROOT" log -1 --format='%ad' --date=short)), compiler $SILICA_COMPILER"

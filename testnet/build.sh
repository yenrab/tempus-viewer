#!/bin/sh
# Builds the slice from a clean state: the BEES natives (in a clone of project-bees), then the content node, the bridge and the
# reply check, each in its own directory under nodes/. Nothing in the user's own checkouts of BEES or Silica is written.
#
#   SILICA_COMPILER   the release compiler binary (required)
#   SILICA_ROOT       the public Silica repository checked out at the RELEASE commit (OI-18; never a local branch): its
#                     compiler/stdlib/*.silica and stdlib/net/silica_sockets.c are used. Cloned and checked out here when absent.
#                     Default: testnet/.deps/silica.
#   SILICA_COMMIT     the release commit (default e53689ec96c92699fc996a006762d40fcc288680, tag compiler-<that>)
#   BEES_ROOT         the clone of https://github.com/Silica-Language-and-Compiler/project-bees (cloned here when absent).
#                     Default: testnet/.deps/project-bees.
#   BEES_SOURCE       a working checkout of project-bees to build from instead of a clone (for BEES work not yet pushed). It is
#                     copied into BEES_ROOT at the start of every build, uncommitted changes included, so the build never writes
#                     into it, and BEES_ROOT is then a snapshot of it (without .git: a worktree's .git points back into the
#                     source repository, and git run in a copy could change that worktree's index).
#   BEES_BRANCH       with BEES_SOURCE: the branch to copy. Its checkout is found among BEES_SOURCE's worktrees (the main
#                     checkout or any `git worktree`), so the copy follows the branch wherever it is checked out.
# For this project (2026-12-01): BEES_SOURCE=../project-bees BEES_BRANCH=bees_gen, where the unpushed work is (tempus-extension-nodes
# was merged into main as PR #3 and main into bees_gen).
# The built nodes name files inside BEES_ROOT by absolute path (certificates and keys), so both roots must stay where they are
# after the build: a root under a temporary directory is refused, because a cleared scratch directory leaves nodes that
# cannot load their certificates.
#   OPENSSL_PREFIX    OpenSSL 4.1 or later (BEES finds /opt/homebrew/opt/openssl by itself)
set -eu
t0=$(date +%s)
here=$(cd "$(dirname "$0")" && pwd)
: "${SILICA_COMPILER:?set SILICA_COMPILER to the release compiler binary}"
: "${SILICA_ROOT:=$here/.deps/silica}"
: "${SILICA_COMMIT:=e53689ec96c92699fc996a006762d40fcc288680}"
: "${BEES_ROOT:=$here/.deps/project-bees}"
for root in "$SILICA_ROOT" "$BEES_ROOT"; do
    case "$root" in
        /tmp/*|/private/tmp/*|/var/folders/*|/private/var/folders/*)
            echo "refused: $root is under a temporary directory; the built nodes would lose their certificates when it is cleared"
            exit 2 ;;
    esac
done
mkdir -p "$(dirname "$SILICA_ROOT")" "$(dirname "$BEES_ROOT")"
export SILICA_ROOT BEES_ROOT
[ -x "$SILICA_COMPILER" ] || { echo "no compiler at $SILICA_COMPILER"; exit 2; }
if [ ! -d "$SILICA_ROOT/.git" ]; then
    git clone -q https://github.com/Silica-Language-and-Compiler/silica "$SILICA_ROOT"
fi
git -C "$SILICA_ROOT" checkout -q "$SILICA_COMMIT"
[ "$(git -C "$SILICA_ROOT" rev-parse HEAD)" = "$SILICA_COMMIT" ] || { echo "SILICA_ROOT is not at $SILICA_COMMIT"; exit 2; }
echo "Silica at $(git -C "$SILICA_ROOT" log -1 --format='%h %ad' --date=short)"
[ -d "$SILICA_ROOT/compiler/stdlib" ] || { echo "no compiler/stdlib in $SILICA_ROOT"; exit 2; }
if [ -n "${BEES_SOURCE:-}" ]; then
    src=$(cd "$BEES_SOURCE" && pwd)
    if [ -n "${BEES_BRANCH:-}" ]; then
        found=$(git -C "$src" worktree list --porcelain | awk -v b="branch refs/heads/$BEES_BRANCH" '/^worktree /{w=substr($0,10)} $0==b{print w}')
        [ -n "$found" ] || { echo "no checkout of branch $BEES_BRANCH among the worktrees of $src"; exit 2; }
        src=$found
    fi
    [ "$src" != "$(mkdir -p "$BEES_ROOT" && cd "$BEES_ROOT" && pwd)" ] || { echo "BEES_SOURCE and BEES_ROOT are the same directory"; exit 2; }
    # agents' worktrees, trial run outputs and Swift build products are left behind; everything else, .git included, is copied
    # status 23: some files could not be read; BEES's trials keep fixtures unreadable on purpose (n3_trust), and the test
    # network needs none of them, so those are skipped with a warning. Any other failure stops the build.
    rc=0
    rsync -a --delete --exclude '/.git' --exclude '/.claude/' --exclude '/trial_runs/' --exclude '.build/' \
        --exclude '/erl_crash.dump' "$src/" "$BEES_ROOT/" 2> "$here/.copy_errors" || rc=$?
    case $rc in
        0) ;;
        23) echo "warning: files not copied (unreadable):"; sed 's/^/  /' "$here/.copy_errors" | grep -v '^  rsync error' ;;
        *) cat "$here/.copy_errors"; exit 2 ;;
    esac
    rm -f "$here/.copy_errors"
    info="$(git -C "$src" log -1 --format='%h %ad' --date=short) ($(git -C "$src" rev-parse --abbrev-ref HEAD)), $(git -C "$src" status --short | wc -l | tr -d ' ') uncommitted paths"
    echo "BEES copied from $src: $info"
    echo "$src: $info" > "$BEES_ROOT/.copied_from"
else
    [ -d "$BEES_ROOT/.git" ] || git clone -q https://github.com/Silica-Language-and-Compiler/project-bees "$BEES_ROOT"
    echo "BEES at $(git -C "$BEES_ROOT" log -1 --format='%h %ad' --date=short) ($(git -C "$BEES_ROOT" rev-parse --abbrev-ref HEAD))"
fi
# BEES's native/dangerous_exposure_source/sockets is a relative link into a Silica checkout that sits beside the BEES one
sib="$(dirname "$BEES_ROOT")/silica"
[ "$sib" = "$SILICA_ROOT" ] || ln -sfn "$SILICA_ROOT" "$sib"
echo "$BEES_ROOT" > "$here/.bees_root"
# natives: `tls` first (tempus's rule names native/build/tls.flags, which only `tls` makes, so `tempus tls` in that order fails
# on a clean clone), then `tempus`, then `all` (the TRUST and socket archives the units link)
make -C "$BEES_ROOT/native" tls
make -C "$BEES_ROOT/native" tempus
# the sockets archive is made from SILICA_ROOT's silica_sockets.c: remake it when the source is newer or the root changed
rm -f "$BEES_ROOT/native/dangerous_exposure_source/lib/libsilica_sockets.a" "$BEES_ROOT/native/build/silica_sockets.o" 2>/dev/null || true
make -C "$BEES_ROOT/native" all
python3 "$BEES_ROOT/tools/bees_tempus_certs.py" check
make -C "$BEES_ROOT" check-compiler SILICA_COMPILER="$SILICA_COMPILER" || true
for leaf in content data authority bridge tempus replycheck; do
    make -C "$here/nodes/$leaf" clean-generated SILICA_COMPILER="$SILICA_COMPILER"
    start=$(date +%s)
    make -C "$here/nodes/$leaf" build SILICA_COMPILER="$SILICA_COMPILER"
    echo "[build.sh] $leaf: $(( $(date +%s) - start )) s"
done
echo "[build.sh] total: $(( $(date +%s) - t0 )) s"

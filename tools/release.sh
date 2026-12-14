#!/usr/bin/env bash
# Publish a Moonlight+ release from a local machine (no GitHub token in CI).
#
#   tools/release.sh VERSION path/to/Moonlight-plus.ipa [MIN_OS]
#   (TARGET=<full commit SHA> tags the commit Codemagic built; default: main)
#
# 1. Creates GitHub Release vVERSION with the IPA attached (notes from
#    docs/releases/vVERSION.md). Get the IPA with: bash tools/codemagic.sh download BUILD_ID
# 2. Rebuilds the SideStore source from all releases (tools/make_source.py).
# 3. Publishes source.json + icon.png on the gh-pages branch (served by GitHub Pages at
#    https://OWNER.github.io/REPO/source.json).
#
# Needs: gh (logged in), git, python. Set GH=/path/to/gh if gh is not on PATH.
set -euo pipefail

VERSION="${1:?version, e.g. 0.1.0}"
IPA="${2:?path to Moonlight-plus.ipa}"
MIN_OS="${3:-16.0}"
GH="${GH:-gh}"
TARGET="${TARGET:-main}"
PY=python3; python3 -c 1 >/dev/null 2>&1 || PY=python
TAG="v$VERSION"
ROOT="$(git rev-parse --show-toplevel)"
cd "$ROOT"
# owner/repo of origin (not "gh repo view": with an "upstream" remote it picks moonlight-ios)
REPO="$(git remote get-url origin | sed -E 's#\.git$##; s#^.*github\.com[:/]##')"
case "$REPO" in */*) ;; *) echo "cannot tell the GitHub repo from origin"; exit 1 ;; esac
[ "$REPO" != "moonlight-stream/moonlight-ios" ] || { echo "origin is upstream; refusing"; exit 1; }
echo "Releasing to $REPO"
NOTES="docs/releases/$TAG.md"
[ -f "$NOTES" ] || { echo "missing $NOTES"; exit 1; }
[ -f "$IPA" ] || { echo "missing $IPA"; exit 1; }

if "$GH" release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  echo "Release $TAG exists; replacing its IPA."
  "$GH" release upload "$TAG" "$IPA" --clobber -R "$REPO"
else
  "$GH" release create "$TAG" "$IPA" -R "$REPO" --target "$TARGET" \
    --title "Moonlight+ $TAG" --notes-file "$NOTES"
fi

WORK="$(mktemp -d)"
trap 'git -C "$ROOT" worktree remove --force "$WORK/pages" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
"$GH" api "repos/$REPO/releases?per_page=50" > "$WORK/releases.json"

if git ls-remote --exit-code --heads origin gh-pages >/dev/null 2>&1; then
  git fetch -q origin gh-pages
  git worktree add -q -B gh-pages "$WORK/pages" origin/gh-pages
else
  git worktree add -q --orphan -b gh-pages "$WORK/pages"
fi

"$PY" "$ROOT/tools/make_source.py" "$WORK/releases.json" "$REPO" "$WORK/pages/source.json" "$MIN_OS"
cp "$ROOT/sidestore/icon.png" "$WORK/pages/icon.png"
: > "$WORK/pages/.nojekyll"
cat > "$WORK/pages/index.html" <<HTML
<!doctype html><meta charset="utf-8"><title>Moonlight+ source</title>
<p>Moonlight+ SideStore source: <a href="source.json">source.json</a> &middot;
<a href="https://github.com/$REPO/releases">releases</a></p>
HTML

git -C "$WORK/pages" add -A
if git -C "$WORK/pages" diff --cached --quiet; then
  echo "source.json unchanged"
else
  git -C "$WORK/pages" commit -q -m "SideStore source for $TAG"
  git -C "$WORK/pages" push -q origin gh-pages
  echo "Published source.json for $TAG"
fi

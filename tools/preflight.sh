#!/usr/bin/env bash
# Moonlight+ pre-flight check, one command:   bash tools/preflight.sh
#
# Compiles and links the whole iOS app locally (iOS SDK from xtool) the way the Xcode
# archive on Codemagic does, and fails if the real build would fail. See tools/preflight.py.
#
# On Windows (Git Bash) it runs inside WSL; the two pinned dependency zips are downloaded
# on the Windows side, which is much faster than WSL's network, into ~/.cache.
# Extra arguments go to preflight.py (e.g. -v, --no-link, --warnings-ok).
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    win="$(cygpath -m "$REPO")"                    # C:/Users/...
    drive="$(printf '%s' "${win:0:1}" | tr 'A-Z' 'a-z')"
    wsl_repo="/mnt/${drive}${win:2}"
    zips="$HOME/.cache/moonlight-plus-preflight"
    mkdir -p "$zips"
    zips_win="$(cygpath -m "$zips")"
    zips_wsl="/mnt/$(printf '%s' "${zips_win:0:1}" | tr 'A-Z' 'a-z')${zips_win:2}"
    WSL=(wsl.exe)
    [ -n "${MLP_WSL_DISTRO:-}" ] && WSL+=(-d "$MLP_WSL_DISTRO")
    export MSYS_NO_PATHCONV=1
    # name url sha256, from the pins in preflight.py
    "${WSL[@]}" -e python3 -I "$wsl_repo/tools/preflight.py" --print-downloads | tr -d '\r' |
    while read -r name url digest; do
      f="$zips/$name"
      if [ -s "$f" ] && [ "$(sha256sum "$f" | cut -c1-64)" = "$digest" ]; then continue; fi
      echo "  downloading $url"
      curl -fsSL --retry 3 -o "$f.part" "$url" && mv -f "$f.part" "$f"
    done
    exec "${WSL[@]}" -e bash -lc 'exec python3 -I "$0/tools/preflight.py" --zip-dir "$1" "${@:2}"' \
      "$wsl_repo" "$zips_wsl" "$@"
    ;;
  *)
    exec python3 -I "$REPO/tools/preflight.py" "$@"
    ;;
esac

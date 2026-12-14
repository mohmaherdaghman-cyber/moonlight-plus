#!/usr/bin/env bash
# Codemagic builds of Moonlight+, driven from this PC through the Codemagic REST API.
# Every build is gated by the local pre-flight check (tools/preflight.sh): if the app would
# not compile or link, nothing is sent to Codemagic and no build minutes are used.
#
#   bash tools/codemagic.sh build [BRANCH]     pre-flight -> git checks -> yaml check -> trigger -> watch
#   bash tools/codemagic.sh build --dry-run    all the checks, without starting a build
#   bash tools/codemagic.sh watch BUILD_ID     follow a build until it ends (step times, errors, minutes)
#   bash tools/codemagic.sh status             the last builds
#   bash tools/codemagic.sh cancel BUILD_ID
#   bash tools/codemagic.sh download BUILD_ID  artifacts -> ~/.cache/moonlight-plus-codemagic/build-N/
#
# The API token comes from the CM_API_TOKEN environment variable (on Windows also read from the
# user environment). It is never printed and never written to a file.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_ID="${CM_APP_ID:-6b201e90abb112990858ef26}"
TEAM_ID="${CM_TEAM_ID:-6b201d3a8d061f14d7dcf59d}"
WORKFLOW="${CM_WORKFLOW:-ios-unsigned}"
API="https://codemagic.io"
OUT="${CM_OUT_DIR:-$HOME/.cache/moonlight-plus-codemagic}"
POLL="${CM_POLL_SECONDS:-30}"

die() { echo "ERROR: $*" >&2; exit 1; }

PY=python3
if ! python3 -c 1 >/dev/null 2>&1; then PY=python; fi   # Windows: python3 may be the Store stub
"$PY" -c 1 >/dev/null 2>&1 || die "python is required"

token() {
  if [ -z "${CM_API_TOKEN:-}" ] && command -v powershell.exe >/dev/null 2>&1; then
    CM_API_TOKEN="$(powershell.exe -NoProfile -Command "[Environment]::GetEnvironmentVariable('CM_API_TOKEN','User')" | tr -d '\r\n')"
  fi
  [ -n "${CM_API_TOKEN:-}" ] || die "CM_API_TOKEN is not set"
}

# api METHOD PATH [curl args]: the token goes to curl on stdin, not on its command line
api() {
  local method=$1 path=$2; shift 2
  curl -sS --retry 2 -X "$method" -H @- "$@" "$API$path" <<<"x-auth-token: $CM_API_TOKEN"
}

# j EXPR: evaluate a Python expression on the JSON read from stdin (as d)
# (written as bytes: Windows Python would otherwise end lines with CR LF)
j() { "$PY" -I -c 'import json,sys
d=json.load(sys.stdin); r=eval(sys.argv[1])
sys.stdout.buffer.write(((r if isinstance(r, str) else json.dumps(r)) + "\n").encode())' "$1"; }

report() {  # report BUILD_JSON ACTIONS_JSON MODE  (MODE: line | final)
  "$PY" -I - "$@" <<'EOF'
import json, sys, datetime, math
b = json.load(open(sys.argv[1], encoding="utf-8"))["data"]
acts = json.load(open(sys.argv[2], encoding="utf-8")).get("data", [])
def ts(s):
    return datetime.datetime.fromisoformat(s.replace("Z", "+00:00")) if s else None
now = datetime.datetime.now(datetime.timezone.utc)
if sys.argv[3] == "line":
    cur = [a for a in acts if a.get("started_at") and not a.get("finished_at")]
    step = cur[-1]["name"] if cur else "-"
    since = int((now - ts(cur[-1]["started_at"])).total_seconds()) if cur else 0
    print(f"{b['status']} | step: {step}" + (f" ({since}s)" if cur else ""))
    sys.exit()
print(f"\nbuild #{b.get('index')} {b['id']}: {b['status']}")
for a in acts:
    s, f = ts(a.get("started_at")), ts(a.get("finished_at"))
    dur = f"{(f - s).total_seconds():6.0f}s" if s and f else "      -"
    print(f"  {a.get('status', ''):10} {dur}  {a.get('name')}")
for art in b.get("artifacts") or []:
    print(f"  artifact: {art['name']} ({art.get('size_in_bytes', 0):,} bytes)")
s, f = ts(b.get("started_at")), ts(b.get("finished_at"))
if s and f:
    secs = (f - s).total_seconds()
    print(f"  machine time {secs:.0f}s, about {math.ceil(secs / 60)} build minute(s) of the monthly quota")
EOF
}

WORK=""   # (not TMP: that is Windows' temp folder variable, which child programs rely on)
cleanup() { [ -z "$WORK" ] || rm -rf "$WORK"; }
trap cleanup EXIT

cmd_watch() {
  local id=${1:?build id}; token
  WORK="$(mktemp -d)"; local dir="$WORK"
  local last="" status=""
  while :; do
    if api GET "/api/v3/builds/$id" >"$dir/b.json" && j 'd["data"]["status"]' <"$dir/b.json" >"$dir/status" 2>/dev/null; then
      status="$(cat "$dir/status")"
      api GET "/api/v3/builds/$id/actions?page_size=100" >"$dir/a.json" 2>/dev/null || echo '{"data":[]}' >"$dir/a.json"
      j 'd["data"]' <"$dir/a.json" >/dev/null 2>&1 || echo '{"data":[]}' >"$dir/a.json"
      local line; line="$(report "$dir/b.json" "$dir/a.json" line)"
      if [ "${line%% (*}" != "${last%% (*}" ]; then echo "[$(date +%H:%M:%S)] $line"; fi
      last="$line"
      case "$status" in finished|failed|canceled|timeout|skipped|warning) break ;; esac
    fi
    sleep "$POLL"
  done
  report "$dir/b.json" "$dir/a.json" final
  if [ "$status" != "finished" ]; then
    local index; index="$(j 'd["data"].get("index", "x")' <"$dir/b.json")"
    mkdir -p "$OUT/build-$index"
    j '[a["id"] + " " + a["name"] for a in d["data"] if a.get("status") in ("failed", "canceled", "timeout")]' <"$dir/a.json" |
      "$PY" -I -c 'import json,sys; sys.stdout.buffer.write("".join(x + "\n" for x in json.load(sys.stdin)).encode())' |
      while read -r aid name; do
        local f="$OUT/build-$index/$(printf '%s' "$name" | tr -c 'A-Za-z0-9._-' '_').log"
        api GET "/api/v3/builds/$id/actions/$aid/log?max_bytes=65536" | j 'd["data"].get("text") or ""' >"$f" || true
        echo; echo "---- last lines of failed step '$name' (full tail: $f)"
        grep -nE "error:|\*\* (ARCHIVE|BUILD) FAILED|fatal" "$f" | head -20 || true
        tail -n 25 "$f"
      done
    return 1
  fi
}

cmd_build() {
  local dry=0
  if [ "${1:-}" = "--dry-run" ]; then dry=1; shift; fi
  local branch="${1:-main}"
  cd "$REPO"
  echo "== 1/4 pre-flight: compile and link the whole app locally"
  bash "$REPO/tools/preflight.sh" ||
    die "pre-flight failed. Fix the problems above; nothing was sent to Codemagic (no build minutes used)."
  echo; echo "== 2/4 git: Codemagic builds what is pushed, so that must be what pre-flight checked"
  [ -z "$(git status --porcelain --ignore-submodules=none)" ] ||
    die "uncommitted or untracked changes (git status). Commit and push them first."
  [ "$(git rev-parse --abbrev-ref HEAD)" = "$branch" ] || die "the checkout is not on branch $branch"
  git fetch -q origin "$branch"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse "origin/$branch")" ] ||
    die "this commit is not what origin/$branch has. Push first (or pull)."
  echo "  $(git log -1 --format='%h %s')"
  echo; echo "== 3/4 codemagic.yaml and queue"
  token
  local v; v="$(api POST "/api/v3/apps/$APP_ID/codemagic-yaml/validate" -H "Content-Type: application/yaml" --data-binary @codemagic.yaml)"
  [ "$(j 'str(d["data"]["valid"])' <<<"$v")" = "True" ] || die "codemagic.yaml is not valid: $(j 'd["data"]["errors"]' <<<"$v")"
  j '"  workflows: " + ", ".join(w["id"] for w in d["data"]["workflows"])' <<<"$v"
  local running; running="$(api GET "/api/v3/teams/$TEAM_ID/builds?app_id=$APP_ID&status=building&page_size=5" |
    j '" ".join(b["id"] for b in d["data"])')" || die "could not list builds (token or network problem)"
  [ -z "$running" ] || die "a build is already queued or running: $running  (bash tools/codemagic.sh watch ID)"
  echo; echo "== 4/4 trigger"
  if [ "$dry" = 1 ]; then echo "  --dry-run: everything checked, no build started"; return 0; fi
  local r id; r="$(api POST "/api/v3/apps/$APP_ID/builds" -H "Content-Type: application/json" \
    --data-binary "{\"workflow_id\":\"$WORKFLOW\",\"branch\":\"$branch\"}")"
  id="$(j 'd["data"]["id"]' <<<"$r" 2>/dev/null)" || die "trigger failed: $r"
  echo "  build $id started ($WORKFLOW, $branch). It may wait in Codemagic's queue for a free Mac first."
  cmd_watch "$id"
}

cmd_status() {
  token
  api GET "/api/v3/teams/$TEAM_ID/builds?app_id=$APP_ID&page_size=${1:-5}" | "$PY" -I -c 'import json,sys
for b in json.load(sys.stdin)["data"]:
    commit = (b.get("commit") or {}).get("hash", "")[:7]
    ref = b.get("branch") or b.get("tag") or ""
    created = (b.get("created_at") or "")[:16]
    print("#%s %s %-10s %s %s %s" % (b.get("index"), b["id"], b["status"], ref, commit, created))'
}

cmd_cancel() {
  token
  api POST "/api/v3/builds/${1:?build id}/cancel" >/dev/null && echo "cancel requested for $1"
}

cmd_download() {
  local id=${1:?build id}; token
  local b; b="$(api GET "/api/v3/builds/$id")"
  local index; index="$(j 'str(d["data"]["index"])' <<<"$b")"
  local dir="$OUT/build-$index"; mkdir -p "$dir"
  j '"\n".join(a["name"] + "\t" + a["short_lived_download_url"] for a in d["data"]["artifacts"])' <<<"$b" |
    while IFS=$'\t' read -r name url; do
      [ -n "$name" ] || continue
      case "$name" in */*|..*) echo "skipping odd artifact name: $name"; continue ;; esac
      case "$url" in https://codemagic.io/*|https://api.codemagic.io/*)
        curl -fsSL -H @- -o "$dir/$name" "$url" <<<"x-auth-token: $CM_API_TOKEN" ;;
      *) curl -fsSL -o "$dir/$name" "$url" ;;   # never send the token to another host
      esac
      echo "  $dir/$name  $(wc -c <"$dir/$name") bytes  sha256 $(sha256sum "$dir/$name" | cut -c1-64)"
    done
}

case "${1:-}" in
  build) shift; cmd_build "$@" ;;
  watch) shift; cmd_watch "$@" ;;
  status) shift; cmd_status "$@" ;;
  cancel) shift; cmd_cancel "$@" ;;
  download) shift; cmd_download "$@" ;;
  *) sed -n '2,14p' "$0"; exit 2 ;;
esac

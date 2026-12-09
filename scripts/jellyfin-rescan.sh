#!/bin/bash
# Trigger a Jellyfin library scan (all libraries: /media and /audiobooks) via the API.
# Run on the ThinkPad. Needs JELLYFIN_API_KEY (Dashboard → API Keys), read from the
# environment or from .env.prod next to this repo's docker-compose file.
#
#   scripts/jellyfin-rescan.sh          # start scan, return immediately
#   scripts/jellyfin-rescan.sh --wait   # start scan, wait until it finishes (max 30 min)
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
JELLYFIN_URL="${JELLYFIN_URL:-http://127.0.0.1:8096}"
WAIT=0
[ "${1:-}" = "--wait" ] && WAIT=1

if [ -z "${JELLYFIN_API_KEY:-}" ] && [ -f "${REPO_DIR}/.env.prod" ]; then
  JELLYFIN_API_KEY="$( (grep -E '^JELLYFIN_API_KEY=' "${REPO_DIR}/.env.prod" || true) | tail -1 | cut -d= -f2- | tr -d '"'"'"' ')"
fi
if [ -z "${JELLYFIN_API_KEY:-}" ]; then
  echo "ERROR: JELLYFIN_API_KEY not set. Create one in Jellyfin (Dashboard → API Keys) and add" >&2
  echo "       JELLYFIN_API_KEY=... to ${REPO_DIR}/.env.prod" >&2
  exit 2
fi

auth=(-H "Authorization: MediaBrowser Token=\"${JELLYFIN_API_KEY}\"")

# State of the "Scan Media Library" scheduled task: Idle | Running | Cancelling
scan_state() {
  curl -fsS "${auth[@]}" "${JELLYFIN_URL}/ScheduledTasks?isHidden=false" |
    python3 -c 'import json,sys
for t in json.load(sys.stdin):
    if t.get("Key") == "RefreshLibrary":
        p = t.get("CurrentProgressPercentage")
        print(t.get("State", "?") + (f" {p:.0f}%" if p is not None else ""))
        break
else:
    print("unknown")'
}

code=$(curl -sS -o /dev/null -w '%{http_code}' -X POST "${auth[@]}" "${JELLYFIN_URL}/Library/Refresh")
case "${code}" in
  204|200) echo "Jellyfin library scan started (${JELLYFIN_URL})." ;;
  401|403) echo "ERROR: Jellyfin rejected the API key (HTTP ${code})." >&2; exit 1 ;;
  *)       echo "ERROR: Jellyfin returned HTTP ${code} for POST /Library/Refresh." >&2; exit 1 ;;
esac

[ "${WAIT}" = 1 ] || exit 0

sleep 3
last=""
for _ in $(seq 1 360); do
  state="$(scan_state 2>/dev/null || echo unknown)"
  case "${state}" in
    Idle*)    echo "Scan finished."; exit 0 ;;
    unknown)  echo "Could not read scan status; check Dashboard → Scheduled Tasks."; exit 0 ;;
  esac
  # Print progress only when it moves by a 10% step, to keep output short.
  bucket="${state%%%*}"; bucket="${bucket##* }"; bucket=$(( ${bucket:-0} / 10 ))
  [ "${bucket}" != "${last}" ] && echo "  scan: ${state}" && last="${bucket}"
  sleep 5
done
echo "Scan still running after 30 min; leaving it to finish in the background."

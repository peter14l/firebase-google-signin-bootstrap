#!/usr/bin/env bash
# Store the generated Google Web Client ID (or secret) as a GitHub Actions secret.
#
# Usage: set-github-secret.sh [OWNER/REPO] [SECRET_NAME] [VALUE]
# Env:   GH_REPO / GITHUB_REPOSITORY, OUTPUT_DIR

set -euo pipefail

resolve_script_dir() {
  local src="${BASH_SOURCE[0]}"
  while [ -L "$src" ]; do
    local dir
    dir="$(cd -P "$(dirname "$src")" && pwd)"
    src="$(readlink "$src")"
    [[ "$src" != /* ]] && src="$dir/$src"
  done
  cd -P "$(dirname "$src")" && pwd
}
SCRIPT_DIR="$(resolve_script_dir)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

REPO="${1:-${GH_REPO:-${GITHUB_REPOSITORY:-}}}"
SECRET_NAME="${2:-GOOGLE_WEB_CLIENT_ID}"
VALUE="${3:-}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT_DIR/output}"

header "Set GitHub Actions secret"

have gh || die "GitHub CLI (gh) not found. Install it from https://cli.github.com/ then re-run."

if [ -z "$REPO" ]; then
  REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || true)"
fi
if [ -z "$REPO" ] && [ "${NONINTERACTIVE:-0}" != "1" ]; then
  REPO="$(prompt "GitHub repo (owner/repo)" "")"
fi
require_var "GitHub repo (owner/repo)" "$REPO"

if [ -z "$VALUE" ] && [ -f "$OUTPUT_DIR/google-auth.json" ]; then
  if have python3; then
    VALUE="$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("webClientSecret","") if sys.argv[2]=="GOOGLE_OAUTH_CLIENT_SECRET" else d.get("webClientId",""))' "$OUTPUT_DIR/google-auth.json" "$SECRET_NAME" 2>/dev/null || true)"
  elif have node; then
    VALUE="$(node -e 'try{const d=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.stdout.write(process.argv[3]==="GOOGLE_OAUTH_CLIENT_SECRET"?(d.webClientSecret||""):(d.webClientId||""))}catch(e){}' "$OUTPUT_DIR/google-auth.json" "$SECRET_NAME" 2>/dev/null || true)"
  fi
fi
if [ -z "$VALUE" ] && [ "${NONINTERACTIVE:-0}" != "1" ]; then
  if [ "$SECRET_NAME" = "GOOGLE_OAUTH_CLIENT_SECRET" ]; then
    VALUE="$(prompt_secret "Value for $SECRET_NAME")"
  else
    VALUE="$(prompt "Value for $SECRET_NAME" "")"
  fi
fi
require_var "Value for $SECRET_NAME" "$VALUE"

log "Setting ${SECRET_NAME} on ${REPO}..."
if gh secret set "$SECRET_NAME" --body "$VALUE" --repo "$REPO"; then
  ok "Secret ${SECRET_NAME} set on ${REPO}."
  printf "%s Re-run your release/build workflow to pick it up.\n" "$INFO"
  exit 0
fi

err "Failed to set secret. Check 'gh auth status' and repo permissions."
exit 1

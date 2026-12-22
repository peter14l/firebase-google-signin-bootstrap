#!/usr/bin/env bash
# Shared helpers for firebase-google-signin-bootstrap.
# Compatible with bash 3.2+ (macOS default).

set -o pipefail

# -------------------------
# Colors / styling
# -------------------------
if [ -t 1 ] && [ "${NO_COLOR:-}" = "" ]; then
  BOLD="$(printf '\033[1m')"
  DIM="$(printf '\033[2m')"
  RED="$(printf '\033[31m')"
  GREEN="$(printf '\033[32m')"
  YELLOW="$(printf '\033[33m')"
  BLUE="$(printf '\033[34m')"
  MAGENTA="$(printf '\033[35m')"
  CYAN="$(printf '\033[36m')"
  RESET="$(printf '\033[0m')"
else
  BOLD="" DIM="" RED="" GREEN="" YELLOW="" BLUE="" MAGENTA="" CYAN="" RESET=""
fi

CHECK="${GREEN}✔${RESET}"
CROSS="${RED}✖${RESET}"
WARN="${YELLOW}⚠${RESET}"
INFO="${CYAN}ℹ${RESET}"
ARROW="${MAGENTA}➜${RESET}"

log()    { printf "%s %s\n" "$INFO" "$*"; }
ok()     { printf "%s %s\n" "$CHECK" "$*"; }
warn()   { printf "%s %s\n" "$WARN" "$*"; }
err()    { printf "%s %s\n" "$CROSS" "$*" >&2; }
die()    { err "$*"; exit 1; }
header() {
  printf "\n${BOLD}${CYAN}━━━ %s ━━━${RESET}\n" "$*"
}

have() { command -v "$1" >/dev/null 2>&1; }

hr() {
  printf "${DIM}%s${RESET}\n" "────────────────────────────────────────────────────────────"
}

# -------------------------
# Prompts (cross-platform)
# -------------------------
prompt() {
  # prompt "Label" "default"
  local label="$1"
  local def="${2:-}"
  local val=""
  if [ -n "$def" ]; then
    printf "%s %s ${DIM}[%s]${RESET}: " "$ARROW" "$label" "$def" >&2
  else
    printf "%s %s: " "$ARROW" "$label" >&2
  fi
  IFS= read -r val || true
  if [ -z "$val" ]; then
    val="$def"
  fi
  printf "%s" "$val"
}

prompt_secret() {
  local label="$1"
  local val=""
  printf "%s %s ${DIM}(hidden)${RESET}: " "$ARROW" "$label" >&2
  IFS= read -r -s val || true
  printf "\n" >&2
  printf "%s" "$val"
}

confirm() {
  # confirm "Question?" "y|n"
  local label="$1"
  local def="${2:-y}"
  local val=""
  local hint="Y/n"
  if [ "$def" = "n" ]; then hint="y/N"; fi
  printf "%s %s ${DIM}[%s]${RESET}: " "$ARROW" "$label" "$hint" >&2
  IFS= read -r val || true
  val="$(printf "%s" "$val" | tr '[:upper:]' '[:lower:]')"
  if [ -z "$val" ]; then val="$def"; fi
  case "$val" in
    y|yes) return 0 ;;
    *) return 1 ;;
  esac
}

# -------------------------
# Simple menu (numbered, portable)
# -------------------------
choose_one() {
  # choose_one "Title" "opt1" "opt2" ...
  local title="$1"; shift
  local i=1
  local choice=""
  printf "\n${BOLD}%s${RESET}\n" "$title" >&2
  for opt in "$@"; do
    printf "  ${CYAN}%d)${RESET} %s\n" "$i" "$opt" >&2
    i=$((i+1))
  done
  printf "%s Select ${DIM}[1-%d]${RESET}: " "$ARROW" "$((i-1))" >&2
  IFS= read -r choice || true
  if ! printf "%s" "$choice" | grep -Eq '^[0-9]+$'; then
    printf "" 
    return 1
  fi
  if [ "$choice" -lt 1 ] || [ "$choice" -ge "$i" ]; then
    printf ""
    return 1
  fi
  # print selected option (1-based)
  local idx=1
  for opt in "$@"; do
    if [ "$idx" -eq "$choice" ]; then
      printf "%s" "$opt"
      return 0
    fi
    idx=$((idx+1))
  done
  return 1
}

pause() {
  printf "\n${DIM}Press Enter to continue...${RESET}" >&2
  IFS= read -r _ || true
}

# -------------------------
# Config helpers
# -------------------------
load_env_file() {
  local file="$1"
  if [ -f "$file" ]; then
    # shellcheck disable=SC1090
    set -a
    . "$file"
    set +a
    ok "Loaded config: $file"
  fi
}

save_env_file() {
  local file="$1"
  mkdir -p "$(dirname "$file")"
  cat > "$file" <<EOF
# Generated/updated by firebase-google-signin-bootstrap
# PROJECT_MODE: "create" or "existing" (or leave empty to be asked)
PROJECT_MODE="${PROJECT_MODE:-}"
PROJECT_ID="${PROJECT_ID:-}"
DISPLAY_NAME="${DISPLAY_NAME:-}"
ANDROID_PACKAGE="${ANDROID_PACKAGE:-}"
ANDROID_SHA1="${ANDROID_SHA1:-}"
IOS_BUNDLE_ID="${IOS_BUNDLE_ID:-}"
WEB_APP_NAME="${WEB_APP_NAME:-}"
OUTPUT_DIR="${OUTPUT_DIR:-./output}"
GOOGLE_AUTH_SUPPORT_EMAIL="${GOOGLE_AUTH_SUPPORT_EMAIL:-}"
GOOGLE_AUTH_REDIRECT_URIS="${GOOGLE_AUTH_REDIRECT_URIS:-}"
SUPABASE_PROJECT_REF="${SUPABASE_PROJECT_REF:-}"
GH_REPO="${GH_REPO:-}"
EOF
  ok "Saved config: $file"
}

# -------------------------
# Validation / helpers
# -------------------------
require_var() {
  local name="$1"
  local val="$2"
  if [ -z "$val" ]; then
    die "Missing required value: $name"
  fi
}

is_sha1() {
  printf "%s" "$1" | grep -Eiq '^([A-F0-9]{2}:){19}[A-F0-9]{2}$'
}

normalize_sha1() {
  # Uppercase and trim spaces
  printf "%s" "$1" | tr '[:lower:]' '[:upper:]' | sed 's/[[:space:]]//g'
}

slugify_project_id() {
  # Lowercase, replace non-alnum with hyphens, collapse, trim, limit length.
  local s="$1"
  s="$(printf "%s" "$s" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
  # Firebase project IDs: 6-30 chars, start with letter, end with letter/number.
  s="$(printf "%s" "$s" | cut -c1-24)"
  s="$(printf "%s" "$s" | sed 's/-$//')"
  printf "%s" "$s"
}

suggest_project_id() {
  local base="$1"
  local slug suffix
  slug="$(slugify_project_id "$base")"
  if [ -z "$slug" ]; then slug="my-app"; fi
  # ensure starts with letter
  case "$slug" in
    [a-z]*) ;;
    *) slug="app-$slug" ;;
  esac
  suffix="$(date +%y%m%d)-$RANDOM"
  suffix="$(printf "%s" "$suffix" | cut -c1-10)"
  printf "%s-%s" "$slug" "$suffix" | cut -c1-30 | sed 's/-$//'
}

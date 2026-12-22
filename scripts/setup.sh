#!/usr/bin/env bash
# Non-interactive / CLI entrypoint for firebase-google-signin-bootstrap.
# Wraps the same helpers the TUI uses.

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
# shellcheck source=firebase-helpers.sh
. "$SCRIPT_DIR/firebase-helpers.sh"

usage() {
  cat <<USAGE
Usage: $(basename "$0") [options]

One-command bootstrap for Firebase project + apps + Google Sign-In setup.

Options:
  --project ID              Firebase project ID (existing or new)
  --name NAME               Display name (default: project ID)
  --android-package NAME    Android package name (e.g. com.example.app)
  --android-sha1 SHA1       Android SHA-1 fingerprint (AA:BB:...:FF)
  --ios-bundle-id ID        iOS bundle ID
  --web-name NAME           Web app display name
  --output-dir DIR          Output dir for config files (default: ./output)
  --config FILE             Load/save env config file (default: ./config/.env)
  --existing-project        Treat --project as an existing Firebase project to integrate
  --new-project             Create the Firebase project if it doesn't exist (default when unknown)
  --enable-google-auth      Attempt to enable Google Sign-In provider (default)
  --skip-google-auth        Skip enabling Google Sign-In provider
  --support-email EMAIL     Support email for the OAuth consent screen (auto-detected if omitted)
  --supabase-ref REF        Supabase project ref to enable Google on via Management API
  --github-repo OWNER/REPO  GitHub repo where GOOGLE_WEB_CLIENT_ID should be set
  --skip-downstream         Do not configure Supabase / GitHub secret after enabling Google
  --non-interactive         Do not prompt; fail on missing required inputs
  -h, --help                Show this help

Environment (optional):
  GOOGLE_AUTH_SUPPORT_EMAIL       Email shown on the OAuth consent screen
  GOOGLE_AUTH_REDIRECT_URIS       Comma-separated extra redirect URIs
  GOOGLE_AUTH_BRAND_NAME          OAuth brand display name (default: --name)
  GOOGLE_OAUTH_CLIENT_ID / SECRET  Optional explicit Web OAuth client
  ACCESS_TOKEN / gcloud auth / GOOGLE_APPLICATION_CREDENTIALS(_JSON) for REST fallback
  SUPABASE_ACCESS_TOKEN           Supabase classic PAT (needed with --supabase-ref)
  GH_REPO                         Alternative to --github-repo

Examples:
  $(basename "$0") --project my-app-123 --android-package com.example.app --android-sha1 "AA:BB:..."
  $(basename "$0") --project my-app-123 --android-package com.example.app --ios-bundle-id com.example.app --web-name "My Web"
USAGE
}

CONFIG_FILE="$ROOT_DIR/config/.env"
PROJECT_ID="${PROJECT_ID:-}"
DISPLAY_NAME="${DISPLAY_NAME:-}"
ANDROID_PACKAGE="${ANDROID_PACKAGE:-}"
ANDROID_SHA1="${ANDROID_SHA1:-}"
IOS_BUNDLE_ID="${IOS_BUNDLE_ID:-}"
WEB_APP_NAME="${WEB_APP_NAME:-}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT_DIR/output}"
DO_ENABLE_GOOGLE_AUTH=1
DO_DOWNSTREAM=1
NONINTERACTIVE="${NONINTERACTIVE:-0}"

# Load config if present (before args so args override)
if [ -f "$CONFIG_FILE" ]; then
  load_env_file "$CONFIG_FILE"
fi

PROJECT_MODE="${PROJECT_MODE:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --project) PROJECT_ID="$2"; shift 2 ;;
    --name) DISPLAY_NAME="$2"; shift 2 ;;
    --android-package) ANDROID_PACKAGE="$2"; shift 2 ;;
    --android-sha1) ANDROID_SHA1="$2"; shift 2 ;;
    --ios-bundle-id) IOS_BUNDLE_ID="$2"; shift 2 ;;
    --web-name) WEB_APP_NAME="$2"; shift 2 ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    --config) CONFIG_FILE="$2"; load_env_file "$CONFIG_FILE"; shift 2 ;;
    --enable-google-auth) DO_ENABLE_GOOGLE_AUTH=1; shift ;;
    --skip-google-auth) DO_ENABLE_GOOGLE_AUTH=0; shift ;;
    --support-email) GOOGLE_AUTH_SUPPORT_EMAIL="$2"; shift 2 ;;
    --supabase-ref) SUPABASE_PROJECT_REF="$2"; shift 2 ;;
    --github-repo) GH_REPO="$2"; shift 2 ;;
    --skip-downstream) DO_DOWNSTREAM=0; shift ;;
    --existing-project) PROJECT_MODE="existing"; shift ;;
    --new-project) PROJECT_MODE="create"; shift ;;
    --non-interactive) NONINTERACTIVE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1 (use --help)" ;;
  esac
done

# Friendly interactive fallback for first-time users (no project/CLI setup yet).
if [ "$NONINTERACTIVE" != "1" ]; then
  if [ -z "$DISPLAY_NAME" ]; then
    DISPLAY_NAME="$(prompt "Display name (e.g. My App)" "My App")"
  fi

  if [ -z "$PROJECT_MODE" ] && [ -z "$PROJECT_ID" ]; then
    mode_choice="$(choose_one "Do you want to use an existing Firebase project or create a new one?" \
      "Create a NEW Firebase project (I don't have a project ID yet)" \
      "Use an EXISTING Firebase project (I already have a project ID)")" || true
    case "$mode_choice" in
      "Use an EXISTING"*) PROJECT_MODE="existing" ;;
      *) PROJECT_MODE="create" ;;
    esac
  fi

  if [ -z "$PROJECT_ID" ]; then
    if [ "$PROJECT_MODE" = "existing" ]; then
      printf "%s Enter the existing Firebase project ID (Firebase Console > Project settings > Project ID).\n" "$INFO" >&2
      PROJECT_ID="$(prompt "Existing Firebase project ID" "")"
    else
      printf "%s No project ID? I can generate one and create the Firebase project for you.\n" "$INFO" >&2
      PROJECT_ID="$(suggest_project_id "$DISPLAY_NAME")"
      PROJECT_ID="$(prompt "Firebase project ID (globally unique; edit or accept suggestion)" "$PROJECT_ID")"
    fi
  fi

  if [ -z "$PROJECT_MODE" ] && [ -n "$PROJECT_ID" ]; then
    if confirm "Is '$PROJECT_ID' an existing Firebase project you want to integrate?" "n"; then
      PROJECT_MODE="existing"
    else
      PROJECT_MODE="create"
    fi
  fi

  if [ -z "$ANDROID_PACKAGE" ] && [ -z "$IOS_BUNDLE_ID" ] && [ -z "$WEB_APP_NAME" ]; then
    printf "%s Select at least one platform.\n" "$INFO" >&2
    ANDROID_PACKAGE="$(prompt "Android package name (blank to skip)" "")"
    IOS_BUNDLE_ID="$(prompt "iOS bundle ID (blank to skip)" "")"
    WEB_APP_NAME="$(prompt "Web app name (blank to skip)" "$DISPLAY_NAME Web")"
    if [ -z "$WEB_APP_NAME" ]; then WEB_APP_NAME=""; fi
  fi

  if [ "$DO_ENABLE_GOOGLE_AUTH" = "1" ] && [ -z "${GOOGLE_AUTH_SUPPORT_EMAIL:-}" ]; then
    printf "%s Modern firebase-tools creates the OAuth brand automatically; it needs a support email.\n" "$INFO" >&2
    GOOGLE_AUTH_SUPPORT_EMAIL="$(prompt "Support email for OAuth consent screen (blank = auto-detect from gcloud)" "")"
  fi
fi

DISPLAY_NAME="${DISPLAY_NAME:-$PROJECT_ID}"

require_var "PROJECT_ID" "$PROJECT_ID"
require_var "DISPLAY_NAME" "$DISPLAY_NAME"

export OUTPUT_DIR PROJECT_ID DISPLAY_NAME
export GOOGLE_AUTH_SUPPORT_EMAIL="${GOOGLE_AUTH_SUPPORT_EMAIL:-}"
export GOOGLE_AUTH_BRAND_NAME="${GOOGLE_AUTH_BRAND_NAME:-$DISPLAY_NAME}"
export GOOGLE_AUTH_REDIRECT_URIS="${GOOGLE_AUTH_REDIRECT_URIS:-}"
export SUPABASE_PROJECT_REF="${SUPABASE_PROJECT_REF:-}"
export GH_REPO="${GH_REPO:-}"

if [ -z "$ANDROID_PACKAGE" ] && [ -z "$IOS_BUNDLE_ID" ] && [ -z "$WEB_APP_NAME" ]; then
  die "Specify at least one of --android-package, --ios-bundle-id, or --web-name"
fi

ensure_firebase_login
ensure_project "$PROJECT_ID" "$DISPLAY_NAME" "$PROJECT_MODE"
mkdir -p "$OUTPUT_DIR"

ANDROID_APP_ID=""
IOS_APP_ID=""
WEB_APP_ID=""

if [ -n "$ANDROID_PACKAGE" ]; then
  ANDROID_APP_ID="$(ensure_android_app "$PROJECT_ID" "$ANDROID_PACKAGE" "$DISPLAY_NAME")"
  add_android_sha "$PROJECT_ID" "$ANDROID_APP_ID" "$ANDROID_SHA1"
fi

if [ -n "$IOS_BUNDLE_ID" ]; then
  IOS_APP_ID="$(ensure_ios_app "$PROJECT_ID" "$IOS_BUNDLE_ID" "$DISPLAY_NAME")"
fi

if [ -n "$WEB_APP_NAME" ]; then
  WEB_APP_ID="$(ensure_web_app "$PROJECT_ID" "$WEB_APP_NAME")"
fi

# Enable the provider BEFORE downloading configs: Firebase adds OAuth clients
# (including default_web_client_id) to the config files when Google is enabled.
if [ "$DO_ENABLE_GOOGLE_AUTH" = "1" ]; then
  if [ -n "${GOOGLE_OAUTH_CLIENT_ID:-}" ] && [ -n "${GOOGLE_OAUTH_CLIENT_SECRET:-}" ]; then
    "$SCRIPT_DIR/enable-google-auth.sh" "$PROJECT_ID" "$GOOGLE_OAUTH_CLIENT_ID" "$GOOGLE_OAUTH_CLIENT_SECRET" || warn "Google auth enable step failed."
  else
    "$SCRIPT_DIR/enable-google-auth.sh" "$PROJECT_ID" || warn "Google auth enable step failed; run 'Enable Google Sign-In only' after fixing the cause."
  fi
fi

if [ -n "$ANDROID_APP_ID" ]; then
  download_android_config "$PROJECT_ID" "$ANDROID_APP_ID" "$OUTPUT_DIR"
fi
if [ -n "$IOS_APP_ID" ]; then
  download_ios_config "$PROJECT_ID" "$IOS_APP_ID" "$OUTPUT_DIR"
fi
if [ -n "$WEB_APP_ID" ]; then
  download_web_config "$PROJECT_ID" "$WEB_APP_ID" "$OUTPUT_DIR"
fi

if [ "$DO_DOWNSTREAM" = "1" ] && [ "$DO_ENABLE_GOOGLE_AUTH" = "1" ]; then
  if [ -n "$SUPABASE_PROJECT_REF" ]; then
    "$SCRIPT_DIR/configure-supabase.sh" "$SUPABASE_PROJECT_REF" || warn "Supabase step failed (check SUPABASE_ACCESS_TOKEN)."
  fi
  if [ -n "$GH_REPO" ]; then
    "$SCRIPT_DIR/set-github-secret.sh" "$GH_REPO" GOOGLE_WEB_CLIENT_ID || warn "GitHub secret step failed (check 'gh auth status')."
  fi
fi

save_env_file "$CONFIG_FILE"

header "Summary"
printf "  Project:     %s\n" "$PROJECT_ID"
[ -n "$ANDROID_APP_ID" ] && printf "  Android:     %s (%s)\n" "$ANDROID_PACKAGE" "$ANDROID_APP_ID"
[ -n "$IOS_APP_ID" ] && printf "  iOS:         %s (%s)\n" "$IOS_BUNDLE_ID" "$IOS_APP_ID"
[ -n "$WEB_APP_ID" ] && printf "  Web:         %s (%s)\n" "$WEB_APP_NAME" "$WEB_APP_ID"
printf "  Output dir:  %s\n" "$OUTPUT_DIR"
ok "Bootstrap complete."

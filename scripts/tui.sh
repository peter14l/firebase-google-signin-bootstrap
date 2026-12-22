#!/usr/bin/env bash
# Interactive cross-platform TUI for Firebase Google Sign-In bootstrap.
# No external TUI dependencies (gum/whiptail not required). Uses ANSI + basic prompts.

set -o pipefail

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

CONFIG_FILE="${CONFIG_FILE:-$ROOT_DIR/config/.env}"
OUTPUT_DIR_DEFAULT="$ROOT_DIR/output"

# State
PROJECT_MODE="${PROJECT_MODE:-}"   # "create" | "existing" | "" (ask)
PROJECT_ID="${PROJECT_ID:-}"
DISPLAY_NAME="${DISPLAY_NAME:-}"
ANDROID_PACKAGE="${ANDROID_PACKAGE:-}"
ANDROID_SHA1="${ANDROID_SHA1:-}"
IOS_BUNDLE_ID="${IOS_BUNDLE_ID:-}"
WEB_APP_NAME="${WEB_APP_NAME:-}"
OUTPUT_DIR="${OUTPUT_DIR:-$OUTPUT_DIR_DEFAULT}"
GOOGLE_AUTH_SUPPORT_EMAIL="${GOOGLE_AUTH_SUPPORT_EMAIL:-}"
GOOGLE_AUTH_REDIRECT_URIS="${GOOGLE_AUTH_REDIRECT_URIS:-}"
SUPABASE_PROJECT_REF="${SUPABASE_PROJECT_REF:-}"
GH_REPO="${GH_REPO:-}"
DO_ANDROID="1"
DO_IOS="1"
DO_WEB="1"
DO_ENABLE_GOOGLE_AUTH="1"


LAST_ANDROID_APP_ID=""
LAST_IOS_APP_ID=""
LAST_WEB_APP_ID=""

clear_screen() {
  if have tput; then tput clear 2>/dev/null || true; else printf '\033c'; fi
}

banner() {
  clear_screen
  cat <<'BANNER'
   ____                   _        ____  _                ___       
  / ___| ___   ___   __ _| | ___  / ___|(_) __ _ _ __    |_ _|_ __  
 | |  _ / _ \ / _ \ / _` | |/ _ \ \___ \| |/ _` | '_ \    | || '_ \ 
 | |_| | (_) | (_) | (_| | |  __/  ___) | | (_| | | | |   | || | | |
  \____|\___/ \___/ \__, |_|\___| |____/|_|\__, |_| |_|  |___|_| |_|
                    |___/                  |___/                    
        Firebase + Google Sign-In bootstrap (Android / iOS / Web)
BANNER
  hr
}

status_line() {
  local label="$1"
  local val="$2"
  if [ -n "$val" ]; then
    printf "  %-18s ${GREEN}%s${RESET}\n" "$label:" "$val"
  else
    printf "  %-18s ${DIM}(not set)${RESET}\n" "$label:" 
  fi
}

show_config() {
  banner
  printf "${BOLD}Current configuration${RESET}\n"
  status_line "Project mode" "${PROJECT_MODE:-ask}"
  status_line "Project ID" "$PROJECT_ID"
  status_line "Display name" "$DISPLAY_NAME"
  status_line "Android package" "$ANDROID_PACKAGE"
  status_line "Android SHA-1" "$ANDROID_SHA1"
  status_line "iOS bundle ID" "$IOS_BUNDLE_ID"
  status_line "Web app name" "$WEB_APP_NAME"
  status_line "Output dir" "$OUTPUT_DIR"
  status_line "Support email" "${GOOGLE_AUTH_SUPPORT_EMAIL:-auto}"
  status_line "Supabase ref" "$SUPABASE_PROJECT_REF"
  status_line "GitHub repo" "$GH_REPO"
  printf "\n${BOLD}Targets${RESET}\n"
  printf "  Android: %s   iOS: %s   Web: %s   Enable Google Auth: %s\n" \
    "$([ "$DO_ANDROID" = "1" ] && printf "${GREEN}ON${RESET}" || printf "${DIM}off${RESET}")" \
    "$([ "$DO_IOS" = "1" ] && printf "${GREEN}ON${RESET}" || printf "${DIM}off${RESET}")" \
    "$([ "$DO_WEB" = "1" ] && printf "${GREEN}ON${RESET}" || printf "${DIM}off${RESET}")" \
    "$([ "$DO_ENABLE_GOOGLE_AUTH" = "1" ] && printf "${GREEN}ON${RESET}" || printf "${DIM}off${RESET}")"
  printf "\n${DIM}Config file: %s${RESET}\n" "$CONFIG_FILE"
  show_manual_hints_compact
}

show_manual_hints_compact() {
  printf "\n${BOLD}Manual action needed before/during run${RESET}\n"
  local need_login="yes"
  if have firebase && firebase projects:list --non-interactive >/dev/null 2>&1; then need_login="no"; fi
  if ! have firebase; then
    printf "  ${YELLOW}●${RESET} Install Firebase CLI ${DIM}(menu can auto-install via npm/curl)${RESET}\n"
  else
    printf "  ${GREEN}●${RESET} Firebase CLI installed\n"
  fi
  if [ "$need_login" = "yes" ]; then
    printf "  ${YELLOW}●${RESET} Firebase login ${DIM}(browser auth will be required)${RESET}\n"
  else
    printf "  ${GREEN}●${RESET} Firebase CLI authenticated\n"
  fi
  if [ -z "$PROJECT_ID" ]; then
    if [ "$PROJECT_MODE" = "existing" ]; then
      printf "  ${YELLOW}●${RESET} Project ID ${DIM}(required - enter your existing Firebase project ID)${RESET}\n"
    else
      printf "  ${YELLOW}●${RESET} Project ID ${DIM}(leave blank in config to auto-generate + create)${RESET}\n"
    fi
  else
    if [ "$PROJECT_MODE" = "existing" ]; then
      printf "  ${GREEN}●${RESET} Project ID set ${DIM}(will integrate existing project; must be accessible)${RESET}\n"
    else
      printf "  ${GREEN}●${RESET} Project ID set ${DIM}(will be created if it doesn't exist)${RESET}\n"
    fi
  fi
  if [ "$DO_ENABLE_GOOGLE_AUTH" = "1" ]; then
    if [ -n "${GOOGLE_OAUTH_CLIENT_ID:-}" ] && [ -n "${GOOGLE_OAUTH_CLIENT_SECRET:-}" ]; then
      printf "  ${GREEN}●${RESET} Google OAuth client credentials detected (optional)\n"
    else
      printf "  ${GREEN}●${RESET} Google OAuth client will be auto-created ${DIM}(firebase-tools >= 15.6.0)${RESET}\n"
    fi
    if [ -z "$GOOGLE_AUTH_SUPPORT_EMAIL" ]; then
      printf "  ${YELLOW}●${RESET} Support email ${DIM}(auto-detected from gcloud, or set in Configure)${RESET}\n"
    fi
  fi
  if [ -n "$SUPABASE_PROJECT_REF" ]; then
    if [ -n "${SUPABASE_ACCESS_TOKEN:-}" ]; then
      printf "  ${GREEN}●${RESET} Supabase access token detected\n"
    else
      printf "  ${YELLOW}●${RESET} Supabase PAT needed ${DIM}(classic PAT; entered securely when used)${RESET}\n"
    fi
  fi
  if [ -n "$GH_REPO" ]; then
    if have gh && gh auth status >/dev/null 2>&1; then
      printf "  ${GREEN}●${RESET} GitHub CLI authenticated (secret can be set)\n"
    else
      printf "  ${YELLOW}●${RESET} GitHub CLI auth needed ${DIM}(gh auth login)${RESET}\n"
    fi
  fi
  if [ "$DO_ANDROID" = "1" ] && [ -z "$ANDROID_SHA1" ]; then
    printf "  ${YELLOW}●${RESET} Android SHA-1 not set ${DIM}(optional now; needed for Google Sign-In on Android)${RESET}\n"
  fi
}

edit_config() {
  banner
  printf "${BOLD}Configure project${RESET}\n\n"
  printf "${DIM}Choose whether to integrate an existing Firebase project or create a new one.${RESET}\n\n"

  local mode_choice
  mode_choice="$(choose_one "Project source" "Create a NEW Firebase project (I don't have a project ID yet)" "Use an EXISTING Firebase project (I already have a project ID)")" || true
  case "$mode_choice" in
    "Use an EXISTING"*) PROJECT_MODE="existing" ;;
    *) PROJECT_MODE="create" ;;
  esac

  DISPLAY_NAME="$(prompt "Display name" "${DISPLAY_NAME:-My App}")"

  if [ "$PROJECT_MODE" = "existing" ]; then
    printf "\n${DIM}Enter the existing Firebase project ID (Project settings > Project ID in Firebase Console).${RESET}\n" >&2
    PROJECT_ID="$(prompt "Existing Firebase project ID" "$PROJECT_ID")"
    while [ -z "$PROJECT_ID" ]; do
      warn "Project ID is required when using an existing project."
      PROJECT_ID="$(prompt "Existing Firebase project ID" "")"
    done
  else
    printf "\n${DIM}No project ID? Leave blank and I'll generate one, then create it for you.${RESET}\n" >&2
    PROJECT_ID="$(prompt "Firebase project ID (globally unique; blank = auto-generate)" "$PROJECT_ID")"
    if [ -z "$PROJECT_ID" ]; then
      PROJECT_ID="$(suggest_project_id "$DISPLAY_NAME")"
      printf "%s Suggested project ID: ${BOLD}%s${RESET}\n" "$INFO" "$PROJECT_ID" >&2
      PROJECT_ID="$(prompt "Use this project ID (edit if you want)" "$PROJECT_ID")"
    fi
  fi

  ANDROID_PACKAGE="$(prompt "Android package name (com.example.app, blank to skip)" "$ANDROID_PACKAGE")"
  if [ -n "$ANDROID_PACKAGE" ]; then
    ANDROID_SHA1="$(prompt "Android SHA-1 fingerprint (AA:BB:... optional)" "$ANDROID_SHA1")"
    DO_ANDROID="1"
  else
    DO_ANDROID="0"
  fi
  IOS_BUNDLE_ID="$(prompt "iOS bundle ID (com.example.app, blank to skip)" "$IOS_BUNDLE_ID")"
  [ -n "$IOS_BUNDLE_ID" ] && DO_IOS="1" || DO_IOS="0"
  WEB_APP_NAME="$(prompt "Web app name (blank to skip)" "${WEB_APP_NAME:-$DISPLAY_NAME Web}")"
  # If user explicitly blanks it out, respect that
  if [ -z "$WEB_APP_NAME" ]; then DO_WEB="0"; else DO_WEB="1"; fi
  OUTPUT_DIR="$(prompt "Output directory for config files" "$OUTPUT_DIR")"

  printf "\n"
  if confirm "Enable Google Sign-In provider during setup?" "y"; then
    DO_ENABLE_GOOGLE_AUTH="1"
  else
    DO_ENABLE_GOOGLE_AUTH="0"
  fi
  if [ "$DO_ENABLE_GOOGLE_AUTH" = "1" ]; then
    GOOGLE_AUTH_SUPPORT_EMAIL="$(prompt "Support email for OAuth consent screen (blank = auto-detect)" "$GOOGLE_AUTH_SUPPORT_EMAIL")"
    GOOGLE_AUTH_REDIRECT_URIS="$(prompt "Extra OAuth redirect URIs, comma-separated (blank = none)" "$GOOGLE_AUTH_REDIRECT_URIS")"
  fi

  printf "\n${DIM}Downstream integrations (optional) — both can be automated.${RESET}\n" >&2
  SUPABASE_PROJECT_REF="$(prompt "Supabase project ref (blank to skip)" "$SUPABASE_PROJECT_REF")"
  GH_REPO="$(prompt "GitHub repo for GOOGLE_WEB_CLIENT_ID secret, owner/repo (blank to skip)" "$GH_REPO")"

  # Normalize
  if [ -n "$ANDROID_SHA1" ]; then
    ANDROID_SHA1="$(normalize_sha1 "$ANDROID_SHA1")"
    if ! is_sha1 "$ANDROID_SHA1"; then
      warn "SHA-1 doesn't look valid (expected AA:BB:...:FF). You can fix it later."
    fi
  fi

  save_env_file "$CONFIG_FILE"
  ok "Configuration updated."
  pause
}

toggle_targets() {
  banner
  printf "${BOLD}Toggle targets${RESET}\n\n"
  if confirm "Include Android?" "$([ "$DO_ANDROID" = "1" ] && echo y || echo n)"; then DO_ANDROID="1"; else DO_ANDROID="0"; fi
  if confirm "Include iOS?" "$([ "$DO_IOS" = "1" ] && echo y || echo n)"; then DO_IOS="1"; else DO_IOS="0"; fi
  if confirm "Include Web?" "$([ "$DO_WEB" = "1" ] && echo y || echo n)"; then DO_WEB="1"; else DO_WEB="0"; fi
  if confirm "Enable Google Sign-In provider?" "$([ "$DO_ENABLE_GOOGLE_AUTH" = "1" ] && echo y || echo n)"; then DO_ENABLE_GOOGLE_AUTH="1"; else DO_ENABLE_GOOGLE_AUTH="0"; fi
  ok "Targets updated."
  pause
}

check_deps() {
  banner
  header "Dependency check"
  local ok_all=1
  if have firebase; then ok "firebase CLI: $(firebase --version 2>/dev/null | head -n1)"; else err "firebase CLI: NOT FOUND (required; can be auto-installed during setup)"; ok_all=0; fi
  if have curl; then ok "curl: found"; else err "curl: NOT FOUND (required for enabling Google auth)"; ok_all=0; fi
  if have gcloud; then ok "gcloud: found (optional, helps auth)"; else warn "gcloud: not found (optional)"; fi
  if have node; then ok "node: found (optional, improves JSON parsing/token minting)"; else warn "node: not found (optional)"; fi
  if have python3; then ok "python3: found (optional, improves JSON parsing/token minting)"; else warn "python3: not found (optional)"; fi
  if have openssl; then ok "openssl: found (optional, used for service-account token signing)"; else warn "openssl: not found (optional; needed only for SA auth without cryptography lib)"; fi
  if have gh; then ok "gh CLI: found (optional, sets GitHub Actions secrets)"; else warn "gh CLI: not found (optional; needed for GitHub secret automation)"; fi
  printf "\n"
  if [ "$ok_all" = "1" ]; then
    ok "Minimum dependencies look good."
  else
    warn "Some required dependencies are missing. Setup can attempt to install Firebase CLI."
  fi
  pause
}

show_plan() {
  banner
  printf "${BOLD}Setup plan — what happens, and where manual work is needed${RESET}\n"
  hr
  printf "\n${BOLD}Legend:${RESET} ${GREEN}[AUTO]${RESET} automated   ${YELLOW}[MANUAL]${RESET} you must act   ${CYAN}[MAY NEED MANUAL]${RESET} depends\n"

  printf "\n${BOLD}1) Install Firebase CLI${RESET} ${CYAN}[MAY NEED MANUAL]${RESET}\n"
  printf "   - If missing, this tool can install via npm or curl (you'll be prompted).\n"
  printf "   - Manual if: no npm/curl, or permissions require sudo/admin install.\n"
  printf "   - Manual install: https://firebase.google.com/docs/cli\n"

  printf "\n${BOLD}2) Authenticate Firebase CLI${RESET} ${YELLOW}[MANUAL]${RESET}\n"
  printf "   - Runs 'firebase login' and opens a browser for Google sign-in.\n"
  printf "   - You must complete the browser auth flow yourself.\n"
  printf "   - CI alternative: use a service account (GOOGLE_APPLICATION_CREDENTIALS).\n"

  printf "\n${BOLD}3) Select existing project OR create a new one${RESET} ${CYAN}[MAY NEED MANUAL]${RESET}\n"
  printf "   - You choose first: integrate an EXISTING Firebase project, or CREATE a new one.\n"
  printf "   - Existing: enter the project ID (must be accessible to your logged-in account).\n"
  printf "   - New: leave Project ID blank and the TUI suggests a unique ID.\n"
  printf "   - ${GREEN}[AUTO]${RESET} Creates project via 'firebase projects:create' when possible.\n"
  printf "   - Manual if: project ID is taken globally, org/billing restrictions apply,\n"
  printf "     or you lack permission. Fix: pick a new ID, or create project in Console\n"
  printf "     and run 'firebase projects:addfirebase <id>'.\n"

  printf "\n${BOLD}4) Create/register apps (Android/iOS/Web)${RESET} ${GREEN}[AUTO]${RESET}\n"
  printf "   - Creates missing apps for the package/bundle/name you provided.\n"
  printf "   - Reuses existing apps if found (idempotent).\n"

  printf "\n${BOLD}5) Add Android SHA-1 fingerprint${RESET} ${CYAN}[MAY NEED MANUAL]${RESET}\n"
  printf "   - ${GREEN}[AUTO]${RESET} Adds SHA-1 to the Android app if you provide it.\n"
  printf "   - ${YELLOW}[MANUAL]${RESET} You must obtain the SHA-1 yourself:\n"
  printf "       ./gradlew signingReport   (Android project)\n"
  printf "       keytool -list -v -keystore <keystore> -alias <alias>\n"
  printf "   - You can skip now and add later (menu: 'Add Android SHA-1 only').\n"
  printf "   - Remember to add release SHA-1/SHA-256 too for production sign-in.\n"

  printf "\n${BOLD}6) Enable Google Sign-In provider${RESET} ${GREEN}[AUTO with firebase-tools >= 15.6.0]${RESET}\n"
  printf "   - ${GREEN}[AUTO]${RESET} 'firebase deploy --only auth' creates the OAuth brand and\n"
  printf "     the 'Web client (auto created by Google Service)' — no hand-made client needed.\n"
  printf "   - ${GREEN}[AUTO]${RESET} Registers redirect URIs, including https://<supabase-ref>.supabase.co/auth/v1/callback\n"
  printf "     when a Supabase ref is configured.\n"
  printf "   - ${YELLOW}[MANUAL only if needed]${RESET} older CLI: upgrade with\n"
  printf "     'npm install -g --prefix ~/.local firebase-tools@latest', or provide an\n"
  printf "     existing GOOGLE_OAUTH_CLIENT_ID/SECRET (REST fallback).\n"
  printf "   - Generated Web client ID/secret is saved to output/google-auth.json.\n"

  printf "\n${BOLD}7) Download config files (after enabling Google)${RESET} ${GREEN}[AUTO]${RESET}\n"
  printf "   - Downloads google-services.json / GoogleService-Info.plist / web config.\n"
  printf "   - Re-downloading after enabling picks up oauth_client / default_web_client_id.\n"
  printf "   - ${YELLOW}[MANUAL]${RESET} Place files into your app:\n"
  printf "       Android: android/app/google-services.json\n"
  printf "       iOS:     add GoogleService-Info.plist to Xcode target\n"
  printf "       Web:     use firebase-web-config.json in your Firebase init\n"

  printf "\n${BOLD}8) Supabase provider${RESET} ${CYAN}[AUTO if configured]${RESET}\n"
  printf "   - ${GREEN}[AUTO]${RESET} PATCHes Supabase Management API with the generated Web client.\n"
  printf "   - ${YELLOW}[MANUAL]${RESET} You provide a classic Supabase personal access token (hidden input).\n"
  printf "   - ${YELLOW}[MANUAL]${RESET} Publish the Google OAuth consent screen if it is in Testing.\n"

  printf "\n${BOLD}9) GitHub Actions secret${RESET} ${CYAN}[AUTO if configured]${RESET}\n"
  printf "   - ${GREEN}[AUTO]${RESET} 'gh secret set GOOGLE_WEB_CLIENT_ID --repo owner/repo'.\n"
  printf "   - ${YELLOW}[MANUAL]${RESET} You need 'gh auth login' and repo secret permissions.\n"

  printf "\n${BOLD}10) App-side integration${RESET} ${YELLOW}[MANUAL]${RESET}\n"
  printf "   - Add Firebase/Auth SDKs to your app, wire the Google Sign-In button/flow.\n"
  printf "   - iOS: configure URL scheme (reversed client ID).\n"
  printf "   - Android: ensure SHA-1/SHA-256 for debug+release are registered.\n"
  printf "   - Web: add authorized domains in Firebase Auth settings if needed.\n"

  printf "\n${DIM}Tip: run 'Check dependencies' first, then 'Configure', then 'Run full setup'.${RESET}\n"
  pause
}

ensure_ready() {
  require_firebase

  if [ -z "$DISPLAY_NAME" ] && [ -z "$PROJECT_ID" ]; then
    DISPLAY_NAME="$(prompt "Display name (e.g. My App)" "My App")"
  fi

  if [ -z "$PROJECT_MODE" ] && [ -z "$PROJECT_ID" ]; then
    local mode_choice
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
      while [ -z "$PROJECT_ID" ]; do
        warn "Project ID is required when using an existing project."
        PROJECT_ID="$(prompt "Existing Firebase project ID" "")"
      done
    else
      printf "%s No project ID set. I can generate one and create the Firebase project for you.\n" "$INFO" >&2
      local suggested
      suggested="$(suggest_project_id "${DISPLAY_NAME:-My App}")"
      PROJECT_ID="$(prompt "Firebase project ID (globally unique; edit or accept)" "$suggested")"
    fi
    DISPLAY_NAME="${DISPLAY_NAME:-$PROJECT_ID}"
    save_env_file "$CONFIG_FILE"
  fi

  # If project ID was pre-set but mode wasn't, default sensibly.
  if [ -z "$PROJECT_MODE" ]; then
    if confirm "Is '$PROJECT_ID' an existing Firebase project you want to integrate?" "n"; then
      PROJECT_MODE="existing"
    else
      PROJECT_MODE="create"
    fi
    save_env_file "$CONFIG_FILE"
  fi

  DISPLAY_NAME="${DISPLAY_NAME:-$PROJECT_ID}"

  # Make sure at least one platform is selected/configured.
  if [ "$DO_ANDROID" != "1" ] && [ "$DO_IOS" != "1" ] && [ "$DO_WEB" != "1" ]; then
    warn "No platforms selected."
    if confirm "Configure platforms now?" "y"; then
      edit_config
    fi
  fi
  if [ -z "$ANDROID_PACKAGE" ] && [ -z "$IOS_BUNDLE_ID" ] && [ -z "$WEB_APP_NAME" ]; then
    warn "No app platforms configured."
    ANDROID_PACKAGE="$(prompt "Android package name (blank to skip)" "")"
    [ -n "$ANDROID_PACKAGE" ] && DO_ANDROID="1"
    IOS_BUNDLE_ID="$(prompt "iOS bundle ID (blank to skip)" "")"
    [ -n "$IOS_BUNDLE_ID" ] && DO_IOS="1"
    WEB_APP_NAME="$(prompt "Web app name (blank to skip)" "${DISPLAY_NAME} Web")"
    [ -n "$WEB_APP_NAME" ] && DO_WEB="1"
    save_env_file "$CONFIG_FILE"
  fi

  require_var "PROJECT_ID" "$PROJECT_ID"
  require_var "DISPLAY_NAME" "$DISPLAY_NAME"
  if [ "$DO_ANDROID" = "1" ]; then require_var "ANDROID_PACKAGE" "$ANDROID_PACKAGE"; fi
  if [ "$DO_IOS" = "1" ]; then require_var "IOS_BUNDLE_ID" "$IOS_BUNDLE_ID"; fi
  if [ "$DO_WEB" = "1" ]; then require_var "WEB_APP_NAME" "$WEB_APP_NAME"; fi
}

run_setup() {
  banner
  printf "${BOLD}Running setup${RESET}\n"
  hr
  ensure_firebase_login
  ensure_ready
  ensure_project "$PROJECT_ID" "$DISPLAY_NAME" "$PROJECT_MODE"
  # ensure_project may update PROJECT_ID if user retried with a new ID
  save_env_file "$CONFIG_FILE"

  mkdir -p "$OUTPUT_DIR"

  # Pass configuration to the child scripts.
  export OUTPUT_DIR PROJECT_ID DISPLAY_NAME
  export GOOGLE_AUTH_SUPPORT_EMAIL GOOGLE_AUTH_REDIRECT_URIS
  export GOOGLE_AUTH_BRAND_NAME="${GOOGLE_AUTH_BRAND_NAME:-$DISPLAY_NAME}"
  export SUPABASE_PROJECT_REF GH_REPO

  if [ "$DO_ANDROID" = "1" ]; then
    LAST_ANDROID_APP_ID="$(ensure_android_app "$PROJECT_ID" "$ANDROID_PACKAGE" "$DISPLAY_NAME")"
    export LAST_ANDROID_APP_ID
    add_android_sha "$PROJECT_ID" "$LAST_ANDROID_APP_ID" "$ANDROID_SHA1"
  fi

  if [ "$DO_IOS" = "1" ]; then
    LAST_IOS_APP_ID="$(ensure_ios_app "$PROJECT_ID" "$IOS_BUNDLE_ID" "$DISPLAY_NAME")"
    export LAST_IOS_APP_ID
  fi

  if [ "$DO_WEB" = "1" ]; then
    LAST_WEB_APP_ID="$(ensure_web_app "$PROJECT_ID" "$WEB_APP_NAME")"
    export LAST_WEB_APP_ID
  fi

  # Enable Google FIRST: Firebase adds OAuth clients to the downloaded configs.
  if [ "$DO_ENABLE_GOOGLE_AUTH" = "1" ]; then
    if [ -n "${GOOGLE_OAUTH_CLIENT_ID:-}" ] && [ -n "${GOOGLE_OAUTH_CLIENT_SECRET:-}" ]; then
      "$SCRIPT_DIR/enable-google-auth.sh" "$PROJECT_ID" "$GOOGLE_OAUTH_CLIENT_ID" "$GOOGLE_OAUTH_CLIENT_SECRET" || warn "Google auth enable step failed (see above)."
    else
      "$SCRIPT_DIR/enable-google-auth.sh" "$PROJECT_ID" || warn "Google auth enable step failed (see above)."
    fi
  fi

  if [ "$DO_ANDROID" = "1" ] && [ -n "$LAST_ANDROID_APP_ID" ]; then
    download_android_config "$PROJECT_ID" "$LAST_ANDROID_APP_ID" "$OUTPUT_DIR"
  fi
  if [ "$DO_IOS" = "1" ] && [ -n "$LAST_IOS_APP_ID" ]; then
    download_ios_config "$PROJECT_ID" "$LAST_IOS_APP_ID" "$OUTPUT_DIR"
  fi
  if [ "$DO_WEB" = "1" ] && [ -n "$LAST_WEB_APP_ID" ]; then
    download_web_config "$PROJECT_ID" "$LAST_WEB_APP_ID" "$OUTPUT_DIR"
  fi

  if [ "$DO_ENABLE_GOOGLE_AUTH" = "1" ]; then
    configure_downstream "1"
  fi

  header "Summary"
  printf "  Project:        %s\n" "$PROJECT_ID"
  [ -n "$LAST_ANDROID_APP_ID" ] && printf "  Android app:    %s (%s)\n" "$ANDROID_PACKAGE" "$LAST_ANDROID_APP_ID"
  [ -n "$LAST_IOS_APP_ID" ]     && printf "  iOS app:        %s (%s)\n" "$IOS_BUNDLE_ID" "$LAST_IOS_APP_ID"
  [ -n "$LAST_WEB_APP_ID" ]     && printf "  Web app:        %s (%s)\n" "$WEB_APP_NAME" "$LAST_WEB_APP_ID"
  printf "  Output dir:     %s\n" "$OUTPUT_DIR"
  printf "\n${BOLD}${GREEN}Done.${RESET}\n"
  printf "${DIM}Next: place config files in your app, add Firebase SDK, and configure OAuth consent if needed.${RESET}\n"
  pause
}

configure_downstream() {
  # mode "1" = non-blocking (called from full setup); "0" = interactive menu item
  local mode="${1:-0}"
  local did=0

  if [ "$mode" = "0" ]; then
    banner
    printf "${BOLD}Downstream integrations${RESET}\n"
    hr
    printf "${DIM}Uses the Web client ID generated by the Google auth step (output/google-auth.json).${RESET}\n\n"
    if [ -z "$SUPABASE_PROJECT_REF" ]; then
      SUPABASE_PROJECT_REF="$(prompt "Supabase project ref (blank to skip)" "$SUPABASE_PROJECT_REF")"
    fi
    if [ -z "$GH_REPO" ]; then
      GH_REPO="$(prompt "GitHub repo owner/repo (blank to skip)" "$GH_REPO")"
    fi
    save_env_file "$CONFIG_FILE"
  fi

  export SUPABASE_PROJECT_REF GH_REPO OUTPUT_DIR

  if [ -n "$SUPABASE_PROJECT_REF" ]; then
    if [ "$mode" = "1" ] && [ -z "${SUPABASE_ACCESS_TOKEN:-}" ]; then
      printf "  ${YELLOW}●${RESET} Supabase skipped ${DIM}(set SUPABASE_ACCESS_TOKEN or choose menu 10)${RESET}\n"
    else
      "$SCRIPT_DIR/configure-supabase.sh" "$SUPABASE_PROJECT_REF" || warn "Supabase step failed (see above)."
      did=1
    fi
  fi

  if [ -n "$GH_REPO" ]; then
    if [ "$mode" = "1" ] && ! (have gh && gh auth status >/dev/null 2>&1); then
      printf "  ${YELLOW}●${RESET} GitHub secret skipped ${DIM}(run 'gh auth login' or choose menu 10)${RESET}\n"
    else
      "$SCRIPT_DIR/set-github-secret.sh" "$GH_REPO" GOOGLE_WEB_CLIENT_ID || warn "GitHub secret step failed (see above)."
      did=1
    fi
  fi

  if [ "$did" = "0" ]; then
    if [ "$mode" = "0" ]; then
      warn "Nothing configured. Set a Supabase ref or GitHub repo in 'Configure' first."
    else
      printf "  ${DIM}No downstream targets configured. Use menu 10 to set them up.${RESET}\n"
    fi
  fi
  [ "$mode" = "0" ] && pause
}

run_enable_auth_only() {
  banner
  ensure_firebase_login
  require_var "PROJECT_ID" "$PROJECT_ID"
  export OUTPUT_DIR PROJECT_ID DISPLAY_NAME
  export GOOGLE_AUTH_SUPPORT_EMAIL GOOGLE_AUTH_REDIRECT_URIS
  export GOOGLE_AUTH_BRAND_NAME="${GOOGLE_AUTH_BRAND_NAME:-$DISPLAY_NAME}"
  export SUPABASE_PROJECT_REF GH_REPO

  if [ -n "${GOOGLE_OAUTH_CLIENT_ID:-}" ] || [ -n "${GOOGLE_OAUTH_CLIENT_SECRET:-}" ]; then
    printf "${DIM}Using explicit GOOGLE_OAUTH_CLIENT_ID/SECRET from config.${RESET}\n"
    "$SCRIPT_DIR/enable-google-auth.sh" "$PROJECT_ID" "${GOOGLE_OAUTH_CLIENT_ID:-}" "${GOOGLE_OAUTH_CLIENT_SECRET:-}" || warn "Google auth enable step failed (see above)."
  else
    printf "${DIM}Creating the OAuth brand + Web client automatically via firebase deploy --only auth.${RESET}\n"
    "$SCRIPT_DIR/enable-google-auth.sh" "$PROJECT_ID" || warn "Google auth enable step failed (see above)."
  fi

  # Re-download so oauth_client / default_web_client_id land in the config files.
  ok "Re-downloading config files with OAuth clients included..."
  mkdir -p "$OUTPUT_DIR"
  if [ "$DO_ANDROID" = "1" ] && [ -n "$ANDROID_PACKAGE" ]; then
    local aid; aid="$(find_app_id "$PROJECT_ID" "ANDROID" "packageName" "$ANDROID_PACKAGE" || true)"
    [ -n "$aid" ] && download_android_config "$PROJECT_ID" "$aid" "$OUTPUT_DIR" || warn "Android app not found; skipping."
  fi
  if [ "$DO_IOS" = "1" ] && [ -n "$IOS_BUNDLE_ID" ]; then
    local iid; iid="$(find_app_id "$PROJECT_ID" "IOS" "bundleId" "$IOS_BUNDLE_ID" || true)"
    [ -n "$iid" ] && download_ios_config "$PROJECT_ID" "$iid" "$OUTPUT_DIR" || warn "iOS app not found; skipping."
  fi
  if [ "$DO_WEB" = "1" ] && [ -n "$WEB_APP_NAME" ]; then
    local wid
    local json; json="$("$FIREBASE_BIN" apps:list WEB --project "$PROJECT_ID" --json 2>/dev/null || true)"
    wid=""
    if [ -n "$json" ] && have node; then
      wid="$(node -e 'const d=JSON.parse(require("fs").readFileSync(0,"utf8"));const want=process.argv[1];const m=(d.result||[]).find(a=>(a.displayName||a.name||"")===want); if(m&&m.appId)process.stdout.write(m.appId);' "$WEB_APP_NAME" <<<"$json")"
    elif [ -n "$json" ] && have python3; then
      wid="$(python3 - "$WEB_APP_NAME" <<'PY' <<<"$json"
import json,sys
want=sys.argv[1]; d=json.load(sys.stdin)
for a in d.get("result",[]):
    if (a.get("displayName") or a.get("name")) == want:
        print(a.get("appId",""), end=""); break
PY
)"
    fi
    [ -n "$wid" ] && download_web_config "$PROJECT_ID" "$wid" "$OUTPUT_DIR" || warn "Web app not found; skipping."
  fi

  configure_downstream "0"
}

run_add_sha_only() {
  banner
  ensure_firebase_login
  require_var "PROJECT_ID" "$PROJECT_ID"
  require_var "ANDROID_PACKAGE" "$ANDROID_PACKAGE"
  local sha
  sha="$(prompt "SHA-1 fingerprint (AA:BB:...:FF)" "$ANDROID_SHA1")"
  sha="$(normalize_sha1 "$sha")"
  is_sha1 "$sha" || die "Invalid SHA-1 format."
  ANDROID_SHA1="$sha"
  local app_id
  app_id="$(find_app_id "$PROJECT_ID" "ANDROID" "packageName" "$ANDROID_PACKAGE" || true)"
  [ -n "$app_id" ] || die "Could not find Android app for $ANDROID_PACKAGE in $PROJECT_ID"
  add_android_sha "$PROJECT_ID" "$app_id" "$ANDROID_SHA1"
  save_env_file "$CONFIG_FILE"
  pause
}

run_download_only() {
  banner
  ensure_firebase_login
  require_var "PROJECT_ID" "$PROJECT_ID"
  mkdir -p "$OUTPUT_DIR"
  if [ "$DO_ANDROID" = "1" ] && [ -n "$ANDROID_PACKAGE" ]; then
    local aid; aid="$(find_app_id "$PROJECT_ID" "ANDROID" "packageName" "$ANDROID_PACKAGE" || true)"
    [ -n "$aid" ] && download_android_config "$PROJECT_ID" "$aid" "$OUTPUT_DIR" || warn "Android app not found; skipping."
  fi
  if [ "$DO_IOS" = "1" ] && [ -n "$IOS_BUNDLE_ID" ]; then
    local iid; iid="$(find_app_id "$PROJECT_ID" "IOS" "bundleId" "$IOS_BUNDLE_ID" || true)"
    [ -n "$iid" ] && download_ios_config "$PROJECT_ID" "$iid" "$OUTPUT_DIR" || warn "iOS app not found; skipping."
  fi
  if [ "$DO_WEB" = "1" ] && [ -n "$WEB_APP_NAME" ]; then
    local wid
    local json; json="$("$FIREBASE_BIN" apps:list WEB --project "$PROJECT_ID" --json 2>/dev/null || true)"
    wid=""
    if [ -n "$json" ] && have node; then
      wid="$(node -e 'const d=JSON.parse(require("fs").readFileSync(0,"utf8"));const want=process.argv[1];const m=(d.result||[]).find(a=>(a.displayName||a.name||"")===want); if(m&&m.appId)process.stdout.write(m.appId);' "$WEB_APP_NAME" <<<"$json")"
    elif [ -n "$json" ] && have python3; then
      wid="$(python3 - "$WEB_APP_NAME" <<'PY' <<<"$json"
import json,sys
want=sys.argv[1]; d=json.load(sys.stdin)
for a in d.get("result",[]):
    if (a.get("displayName") or a.get("name")) == want:
        print(a.get("appId",""), end=""); break
PY
)"
    fi
    [ -n "$wid" ] && download_web_config "$PROJECT_ID" "$wid" "$OUTPUT_DIR" || warn "Web app not found; skipping."
  fi
  ok "Download step complete."
  pause
}

main_menu() {
  while true; do
    show_config
    printf "\n${BOLD}Menu${RESET}\n"
    printf "  ${CYAN}1)${RESET} Configure / edit settings\n"
    printf "  ${CYAN}2)${RESET} Toggle targets (Android/iOS/Web/Auth)\n"
    printf "  ${CYAN}3)${RESET} Check dependencies\n"
    printf "  ${CYAN}4)${RESET} View setup plan ${DIM}(what's automatic vs manual)${RESET}\n"
    printf "  ${CYAN}5)${RESET} ${BOLD}Run full setup${RESET} ${DIM}(create project/apps, add SHA, download configs, enable Google auth)${RESET}\n"
    printf "  ${CYAN}6)${RESET} Enable Google Sign-In only\n"
    printf "  ${CYAN}7)${RESET} Add Android SHA-1 only\n"
    printf "  ${CYAN}8)${RESET} Download config files only ${DIM}(run after enabling Google)${RESET}\n"
    printf "  ${CYAN}9)${RESET} Save config\n"
    printf "  ${CYAN}10)${RESET} Configure downstream ${DIM}(Supabase provider + GitHub secret)${RESET}\n"
    printf "  ${CYAN}0)${RESET} Exit\n"
    printf "\n%s Choose an option ${DIM}[0-10]${RESET}: " "$ARROW" >&2
    local choice
    IFS= read -r choice || true
    case "$choice" in
      1) edit_config ;;
      2) toggle_targets ;;
      3) check_deps ;;
      4) show_plan ;;
      5) run_setup ;;
      6) run_enable_auth_only ;;
      7) run_add_sha_only ;;
      8) run_download_only ;;
      9) save_env_file "$CONFIG_FILE"; pause ;;
      10) configure_downstream "0" ;;
      0) printf "\n${DIM}Bye.${RESET}\n"; exit 0 ;;
      *) warn "Invalid option: $choice"; sleep 1 ;;
    esac
  done
}

# Entry
load_env_file "$CONFIG_FILE"
# Allow env overrides from shell
PROJECT_ID="${PROJECT_ID:-}"
DISPLAY_NAME="${DISPLAY_NAME:-${PROJECT_ID:-}}"
main_menu

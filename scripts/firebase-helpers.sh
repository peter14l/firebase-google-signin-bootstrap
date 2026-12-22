#!/usr/bin/env bash
# Firebase/GCP helper functions. Requires: firebase CLI (and optionally gcloud for OAuth automation).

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
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

FIREBASE_BIN="${FIREBASE_BIN:-firebase}"

require_firebase() {
  if have "$FIREBASE_BIN"; then
    return 0
  fi
  warn "Firebase CLI (firebase-tools) not found."
  printf "%s\n" "Install options:" >&2
  printf "  - curl -sL https://firebase.tools | bash   (standalone, recommended)\n" >&2
  printf "  - npm install -g --prefix ~/.local firebase-tools   (no sudo)\n" >&2
  printf "  - npm install -g firebase-tools   (may need sudo)\n" >&2
  printf "  - https://firebase.google.com/docs/cli\n" >&2

  if [ "${NONINTERACTIVE:-0}" = "1" ]; then
    die "Firebase CLI is required. Install it, then re-run (non-interactive mode cannot prompt)."
  fi

  while ! have "$FIREBASE_BIN"; do
    printf "\n${BOLD}How would you like to install Firebase CLI?${RESET}\n" >&2
    printf "  ${CYAN}1)${RESET} curl standalone installer ${DIM}(recommended)${RESET}\n" >&2
    printf "  ${CYAN}2)${RESET} npm global to ~/.local ${DIM}(no sudo)${RESET}\n" >&2
    printf "  ${CYAN}3)${RESET} npm global (system) ${DIM}(may need sudo)${RESET}\n" >&2
    printf "  ${CYAN}4)${RESET} sudo npm global (system)\n" >&2
    printf "  ${CYAN}5)${RESET} I installed it manually - retry detection\n" >&2
    printf "  ${CYAN}6)${RESET} Cancel\n" >&2
    printf "%s Choose ${DIM}[1-6]${RESET}: " "$ARROW" >&2
    local choice
    IFS= read -r choice || true
    case "$choice" in
      1)
        if have curl; then
          log "Running: curl -sL https://firebase.tools | bash"
          if curl -sL https://firebase.tools | bash; then
            hash -r 2>/dev/null || true
          else
            warn "curl installer failed."
          fi
        else
          warn "curl not found."
        fi
        ;;
      2)
        if have npm; then
          mkdir -p "$HOME/.local/bin"
          log "Running: npm install -g --prefix \"$HOME/.local\" firebase-tools"
          if npm install -g --prefix "$HOME/.local" firebase-tools; then
            export PATH="$HOME/.local/bin:$PATH"
            hash -r 2>/dev/null || true
          else
            warn "npm install failed."
          fi
        else
          warn "npm not found."
        fi
        ;;
      3)
        if have npm; then
          log "Running: npm install -g firebase-tools"
          if npm install -g firebase-tools; then
            hash -r 2>/dev/null || true
          else
            warn "npm install failed (likely permissions). Try option 2 or 4."
          fi
        else
          warn "npm not found."
        fi
        ;;
      4)
        if have npm && have sudo; then
          log "Running: sudo npm install -g firebase-tools"
          if sudo npm install -g firebase-tools; then
            hash -r 2>/dev/null || true
          else
            warn "sudo npm install failed."
          fi
        else
          warn "npm or sudo not found."
        fi
        ;;
      5)
        hash -r 2>/dev/null || true
        ;;
      6)
        die "Firebase CLI is required. Install it, then re-run."
        ;;
      *)
        warn "Invalid choice."
        ;;
    esac

    if have "$FIREBASE_BIN"; then
      ok "Firebase CLI installed: $($FIREBASE_BIN --version 2>/dev/null | head -n1)"
      return 0
    fi

    # Also check common user-local locations and adopt them for this session.
    local cand
    for cand in "$HOME/.local/bin/firebase" "$HOME/.npm-global/bin/firebase" "$HOME/bin/firebase" "/usr/local/bin/firebase"; do
      if [ -x "$cand" ]; then
        export PATH="$(dirname "$cand"):$PATH"
        FIREBASE_BIN="$cand"
        ok "Firebase CLI found at: $cand"
        return 0
      fi
    done

    warn "Firebase CLI still not detected. Choose another method or install manually."
    printf "%s If you installed to a custom location, add it to PATH and choose option 5.\n" "$INFO" >&2
  done
}

firebase_logged_in() {
  # `firebase projects:list` is a reliable auth check; keep it quiet.
  "$FIREBASE_BIN" projects:list --non-interactive >/dev/null 2>&1
}

ensure_firebase_login() {
  require_firebase
  if firebase_logged_in; then
    ok "Firebase CLI is authenticated"
    return 0
  fi
  warn "Firebase CLI is not authenticated."
  if confirm "Run 'firebase login' now?" "y"; then
    "$FIREBASE_BIN" login || die "Firebase login failed"
    firebase_logged_in || die "Still not authenticated after login"
    ok "Firebase CLI authenticated"
  else
    die "Authentication required. Run: firebase login"
  fi
}

# Create project (or confirm it exists). Uses Firebase CLI.
# Args: project_id display_name [mode]
# mode: "create" | "existing" | "" (auto/ask)
ensure_project() {
  local project_id="$1"
  local display_name="$2"
  local mode="${3:-${PROJECT_MODE:-}}"
  require_var "PROJECT_ID" "$project_id"
  require_var "DISPLAY_NAME" "$display_name"

  header "Project"
  if "$FIREBASE_BIN" projects:list --non-interactive 2>/dev/null | awk '{print $2}' | grep -Fxq "$project_id"; then
    ok "Project exists and is accessible: $project_id"
    PROJECT_ID="$project_id"
    return 0
  fi

  if [ "$mode" = "existing" ]; then
    err "Project '$project_id' was not found in your account / not accessible."
    warn "If it exists under a different account, run: firebase login --reauth"
    warn "If it's a GCP project not yet Firebase-enabled, run: firebase projects:addfirebase $project_id"
    die "Existing project '$project_id' not accessible."
  fi

  log "Project '$project_id' not found in your account (or not accessible)."
  if [ "${NONINTERACTIVE:-0}" = "1" ]; then
    # In CI/non-interactive mode, attempt creation directly.
    if "$FIREBASE_BIN" projects:create "$project_id" --display-name "$display_name" --non-interactive; then
      ok "Created project: $project_id"
      PROJECT_ID="$project_id"
      return 0
    fi
    warn "If the GCP project exists but isn't Firebase-enabled, run:"
    printf "  ${DIM}%s projects:addfirebase %s${RESET}\n" "$FIREBASE_BIN" "$project_id" >&2
    die "Project creation/enablement failed for '$project_id'"
  fi

  if [ "$mode" = "create" ] || confirm "Create Firebase project '$project_id' now?" "y"; then
    while true; do
      if "$FIREBASE_BIN" projects:create "$project_id" --display-name "$display_name" --non-interactive; then
        ok "Created project: $project_id"
        PROJECT_ID="$project_id"
        return 0
      fi
      warn "Could not create project '$project_id'."
      warn "Common causes: project ID already taken globally, billing/org restrictions, or permissions."
      printf "  ${DIM}If the GCP project exists but isn't Firebase-enabled, run: %s projects:addfirebase %s${RESET}\n" "$FIREBASE_BIN" "$project_id" >&2
      if confirm "Try a different project ID?" "y"; then
        project_id="$(prompt "New project ID" "$(suggest_project_id "$display_name")")"
        require_var "PROJECT_ID" "$project_id"
      else
        die "Project creation/enablement failed"
      fi
    done
  else
    die "Project must exist before continuing."
  fi
}

# Return app id for a platform/package/bundle match, else empty.
# Args: project_id platform(ANDROID|IOS|WEB) matcher_field matcher_value
find_app_id() {
  local project_id="$1"
  local platform="$2"
  local matcher_field="$3"
  local matcher_value="$4"
  local json
  json="$("$FIREBASE_BIN" apps:list "$platform" --project "$project_id" --json 2>/dev/null)" || return 1
  # Use node if available for robust JSON parsing; fall back to python; then to grep-ish.
  if have node; then
    node -e '
const fs=require("fs");
const data=JSON.parse(fs.readFileSync(0,"utf8"));
const res = data.result || [];
const field=process.argv[1];
const want=process.argv[2];
const m = res.find(a => (a[field]||"") === want);
if (m && m.appId) process.stdout.write(m.appId);
' "$matcher_field" "$matcher_value" <<<"$json"
    return 0
  fi
  if have python3; then
    python3 - "$matcher_field" "$matcher_value" <<'PY' <<<"$json"
import json,sys
field=sys.argv[1]; want=sys.argv[2]
data=json.load(sys.stdin)
for a in data.get("result", []):
    if str(a.get(field,"")) == want:
        print(a.get("appId",""), end="")
        break
PY
    return 0
  fi
  # Fallback: very rough grep (may fail on complex output)
  # Looks for "appId": "...", then nearby matcher - not reliable; better than nothing.
  printf "%s" "$json" | tr '\n' ' ' | sed -n "s/.*\"appId\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*\"$matcher_field\"[[:space:]]*:[[:space:]]*\"$matcher_value\".*/\1/p"
}

ensure_android_app() {
  local project_id="$1"
  local package_name="$2"
  local display_name="$3"
  require_var "ANDROID_PACKAGE" "$package_name"
  header "Android app"
  local app_id
  app_id="$(find_app_id "$project_id" "ANDROID" "packageName" "$package_name" || true)"
  if [ -n "$app_id" ]; then
    ok "Android app exists: $package_name ($app_id)"
    printf "%s" "$app_id"
    return 0
  fi
  log "Creating Android app for package: $package_name"
  local out
  out="$("$FIREBASE_BIN" apps:create ANDROID "$display_name (Android)" --package-name "$package_name" --project "$project_id" --non-interactive 2>&1)" || {
    printf "%s\n" "$out" >&2
    die "Failed to create Android app"
  }
  printf "%s\n" "$out" >&2
  # Try to extract app id from output
  app_id="$(printf "%s" "$out" | grep -Eo '[0-9]:[0-9]+:[a-z]+:[a-f0-9]+' | head -n1 || true)"
  if [ -z "$app_id" ]; then
    app_id="$(find_app_id "$project_id" "ANDROID" "packageName" "$package_name" || true)"
  fi
  [ -n "$app_id" ] || die "Android app created but could not determine app ID"
  ok "Created Android app: $app_id"
  printf "%s" "$app_id"
}

ensure_ios_app() {
  local project_id="$1"
  local bundle_id="$2"
  local display_name="$3"
  require_var "IOS_BUNDLE_ID" "$bundle_id"
  header "iOS app"
  local app_id
  app_id="$(find_app_id "$project_id" "IOS" "bundleId" "$bundle_id" || true)"
  if [ -n "$app_id" ]; then
    ok "iOS app exists: $bundle_id ($app_id)"
    printf "%s" "$app_id"
    return 0
  fi
  log "Creating iOS app for bundle: $bundle_id"
  local out
  out="$("$FIREBASE_BIN" apps:create IOS "$display_name (iOS)" --bundle-id "$bundle_id" --project "$project_id" --non-interactive 2>&1)" || {
    printf "%s\n" "$out" >&2
    die "Failed to create iOS app"
  }
  printf "%s\n" "$out" >&2
  app_id="$(printf "%s" "$out" | grep -Eo '[0-9]:[0-9]+:ios:[a-f0-9]+' | head -n1 || true)"
  if [ -z "$app_id" ]; then
    app_id="$(find_app_id "$project_id" "IOS" "bundleId" "$bundle_id" || true)"
  fi
  [ -n "$app_id" ] || die "iOS app created but could not determine app ID"
  ok "Created iOS app: $app_id"
  printf "%s" "$app_id"
}

ensure_web_app() {
  local project_id="$1"
  local web_name="$2"
  header "Web app"
  local app_id
  # For web, match by displayName/nickname if possible
  local json
  json="$("$FIREBASE_BIN" apps:list WEB --project "$project_id" --json 2>/dev/null)" || true
  if [ -n "$json" ] && have node; then
    app_id="$(node -e '
const d=JSON.parse(require("fs").readFileSync(0,"utf8"));
const want=process.argv[1];
const m=(d.result||[]).find(a => (a.displayName||a.name||"")===want);
if(m&&m.appId) process.stdout.write(m.appId);
' "$web_name" <<<"$json")"
  elif [ -n "$json" ] && have python3; then
    app_id="$(python3 - "$web_name" <<'PY' <<<"$json"
import json,sys
want=sys.argv[1]; d=json.load(sys.stdin)
for a in d.get("result",[]):
    if (a.get("displayName") or a.get("name")) == want:
        print(a.get("appId",""), end=""); break
PY
)"
  fi
  if [ -n "$app_id" ]; then
    ok "Web app exists: $web_name ($app_id)"
    printf "%s" "$app_id"
    return 0
  fi
  log "Creating Web app: $web_name"
  local out
  out="$("$FIREBASE_BIN" apps:create WEB "$web_name" --project "$project_id" --non-interactive 2>&1)" || {
    printf "%s\n" "$out" >&2
    die "Failed to create Web app"
  }
  printf "%s\n" "$out" >&2
  app_id="$(printf "%s" "$out" | grep -Eo '[0-9]:[0-9]+:web:[a-f0-9]+' | head -n1 || true)"
  if [ -z "$app_id" ]; then
    # re-list and pick the matching name
    json="$("$FIREBASE_BIN" apps:list WEB --project "$project_id" --json 2>/dev/null)" || true
    if [ -n "$json" ] && have node; then
      app_id="$(node -e 'const d=JSON.parse(require("fs").readFileSync(0,"utf8")); const want=process.argv[1]; const m=(d.result||[]).find(a=>(a.displayName||a.name||"")===want); if(m&&m.appId)process.stdout.write(m.appId);' "$web_name" <<<"$json")"
    fi
  fi
  [ -n "$app_id" ] || die "Web app created but could not determine app ID"
  ok "Created Web app: $app_id"
  printf "%s" "$app_id"
}

add_android_sha() {
  local project_id="$1"
  local app_id="$2"
  local sha1="$3"
  [ -n "$sha1" ] || { warn "No Android SHA-1 provided; skipping SHA add."; return 0; }
  sha1="$(normalize_sha1 "$sha1")"
  is_sha1 "$sha1" || die "Invalid SHA-1 format: $sha1 (expected AA:BB:...:FF)"

  header "Android SHA-1"
  # Check existing
  local existing
  existing="$("$FIREBASE_BIN" apps:android:sha:list "$app_id" --project "$project_id" 2>/dev/null || true)"
  if printf "%s" "$existing" | tr '[:lower:]' '[:upper:]' | grep -Fq "$sha1"; then
    ok "SHA-1 already registered: $sha1"
    return 0
  fi
  log "Adding SHA-1 to $app_id"
  if "$FIREBASE_BIN" apps:android:sha:create "$app_id" "$sha1" --project "$project_id" --non-interactive; then
    ok "Added SHA-1: $sha1"
  else
    die "Failed to add SHA-1"
  fi
}

download_android_config() {
  local project_id="$1"
  local app_id="$2"
  local out_dir="$3"
  mkdir -p "$out_dir/android"
  local out="$out_dir/android/google-services.json"
  header "Download Android config"
  "$FIREBASE_BIN" apps:sdkconfig ANDROID "$app_id" --project "$project_id" --out "$out" --non-interactive >/dev/null \
    || die "Failed to download google-services.json"
  ok "Saved: $out"
}

download_ios_config() {
  local project_id="$1"
  local app_id="$2"
  local out_dir="$3"
  mkdir -p "$out_dir/ios"
  local out="$out_dir/ios/GoogleService-Info.plist"
  header "Download iOS config"
  "$FIREBASE_BIN" apps:sdkconfig IOS "$app_id" --project "$project_id" --out "$out" --non-interactive >/dev/null \
    || die "Failed to download GoogleService-Info.plist"
  ok "Saved: $out"
}

download_web_config() {
  local project_id="$1"
  local app_id="$2"
  local out_dir="$3"
  mkdir -p "$out_dir/web"
  local out="$out_dir/web/firebase-web-config.json"
  header "Download Web config"
  "$FIREBASE_BIN" apps:sdkconfig WEB "$app_id" --project "$project_id" --out "$out" --non-interactive >/dev/null \
    || die "Failed to download web config"
  ok "Saved: $out"
}

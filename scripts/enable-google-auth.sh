#!/usr/bin/env bash
# Enable Google Sign-In for a Firebase project.
#
# Two strategies, in order:
#   1. PREFERRED (firebase-tools >= 15.6.0): write a temporary firebase.json with an
#      auth.googleSignIn block and run `firebase deploy --only auth`. This calls the
#      Firebase provisioning API, which creates the OAuth brand and the
#      "Web client (auto created by Google Service)" for you — no hand-made OAuth
#      client needed. It also registers your redirect URIs (e.g. a Supabase callback).
#   2. FALLBACK: Identity Toolkit Admin API (defaultSupportedIdpConfigs) using an
#      existing client ID/secret or an already-created provider config.
#
# After enabling, the generated Web client ID (and secret, when available) is written
# to $OUTPUT_DIR/google-auth.json so downstream steps (Supabase, GitHub secrets) can
# consume it without more manual lookups.
#
# Usage: enable-google-auth.sh PROJECT_ID [CLIENT_ID] [CLIENT_SECRET] [SUPPORT_EMAIL]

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

PROJECT_ID="${1:-${PROJECT_ID:-}}"
CLIENT_ID="${GOOGLE_OAUTH_CLIENT_ID:-${2:-}}"
CLIENT_SECRET="${GOOGLE_OAUTH_CLIENT_SECRET:-${3:-}}"
SUPPORT_EMAIL="${GOOGLE_AUTH_SUPPORT_EMAIL:-${4:-}}"
BRAND_NAME="${GOOGLE_AUTH_BRAND_NAME:-${DISPLAY_NAME:-$PROJECT_ID}}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT_DIR/output}"

require_var "PROJECT_ID" "$PROJECT_ID"
have curl || die "curl is required"

header "Enable Google Sign-In provider"

TMP_DIR=""
cleanup() { [ -n "$TMP_DIR" ] && rm -rf "$TMP_DIR"; }
trap cleanup EXIT

version_ge() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    split(a, A, "."); split(b, B, ".");
    for (i = 1; i <= 3; i++) {
      x = A[i] + 0; y = B[i] + 0;
      if (x > y) exit 0;
      if (x < y) exit 1;
    }
    exit 0
  }'
}

json_string() {
  local s="$1"
  if have python3; then
    python3 -c 'import json,sys; sys.stdout.write(json.dumps(sys.argv[1]))' "$s"
  elif have node; then
    node -e 'process.stdout.write(JSON.stringify(process.argv[1]))' "$s"
  else
    printf '"%s"' "$(printf '%s' "$s" | sed 's/\\/\\\\/g; s/"/\\"/g')"
  fi
}

# Collect redirect URIs. Firebase Hosting's default handler is always safe to include.
build_redirect_uris() {
  local uris=""
  local raw="${GOOGLE_AUTH_REDIRECT_URIS:-}"
  uris="https://${PROJECT_ID}.firebaseapp.com/__/auth/handler"
  if [ -n "$raw" ]; then
    local oldifs="$IFS"; IFS=','
    for u in $raw; do
      u="$(printf '%s' "$u" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
      [ -n "$u" ] && uris="$uris $u"
    done
    IFS="$oldifs"
  fi
  # Supabase web OAuth redirects back to this callback; the Google client must allow it.
  if [ -n "${SUPABASE_PROJECT_REF:-}" ]; then
    uris="$uris https://${SUPABASE_PROJECT_REF}.supabase.co/auth/v1/callback"
  fi
  printf '%s' "$uris"
}

support_email_default() {
  if have gcloud; then
    gcloud config get-value account 2>/dev/null | grep -v '^(unset)$' || true
  fi
}

# ---------------------------------------------------------------------------
# Strategy 1: firebase deploy --only auth (auto-created OAuth brand + client)
# ---------------------------------------------------------------------------
provision_with_cli() {
  local ver=""
  if [ -n "${FIREBASE_BIN:-}" ] && have "$FIREBASE_BIN"; then
    ver="$("$FIREBASE_BIN" --version 2>/dev/null | head -n1 | tr -d '[:alpha:]' | sed 's/^v//')"
  fi
  [ -n "$ver" ] || return 1
  version_ge "$ver" "15.6.0" || return 1

  if [ -z "$SUPPORT_EMAIL" ]; then
    SUPPORT_EMAIL="$(support_email_default)"
  fi
  if [ -z "$SUPPORT_EMAIL" ] && [ "${NONINTERACTIVE:-0}" != "1" ]; then
    printf "%s Firebase needs a support email for the OAuth consent screen.\n" "$INFO" >&2
    SUPPORT_EMAIL="$(prompt "Support email for OAuth brand" "")"
  fi
  [ -n "$SUPPORT_EMAIL" ] || {
    warn "No support email available; skipping CLI provisioning."
    return 1
  }

  TMP_DIR="$(mktemp -d 2>/dev/null || mktemp -d -t fgs-auth)"

  local uris_line
  uris_line="$(build_redirect_uris)"
  local uri_json=""
  local u
  for u in $uris_line; do
    [ -n "$uri_json" ] && uri_json="$uri_json,"
    uri_json="$uri_json$(json_string "$u")"
  done

  cat > "$TMP_DIR/firebase.json" <<JSON
{
  "auth": {
    "providers": {
      "googleSignIn": {
        "oAuthBrandDisplayName": $(json_string "$BRAND_NAME"),
        "supportEmail": $(json_string "$SUPPORT_EMAIL"),
        "authorizedRedirectUris": [$uri_json]
      }
    }
  }
}
JSON

  printf '%s\n' "$SUPPORT_EMAIL" > "$TMP_DIR/support-email"
  log "Using firebase-tools $ver: provisioning Google provider + auto-created Web OAuth client..."
  log "Redirect URIs: $uris_line"

  local out
  if out="$(cd "$TMP_DIR" && "$FIREBASE_BIN" deploy --only auth --project "$PROJECT_ID" 2>&1)"; then
    ok "Google Sign-In enabled via Firebase CLI provisioning."
    printf "%s\n" "$out" | tail -n 8
    return 0
  fi

  err "firebase deploy --only auth failed:"
  printf "%s\n" "$out" | tail -n 20 >&2
  warn "Falling back to Identity Toolkit Admin API..."
  return 1
}

# ---------------------------------------------------------------------------
# Strategy 2: Identity Toolkit Admin API (existing credentials / config)
# ---------------------------------------------------------------------------
get_access_token() {
  if [ -n "${ACCESS_TOKEN:-}" ]; then
    printf "%s" "$ACCESS_TOKEN"
    return 0
  fi
  if have gcloud; then
    local t
    t="$(gcloud auth print-access-token 2>/dev/null || true)"
    if [ -n "$t" ]; then
      printf "%s" "$t"
      return 0
    fi
  fi

  local sa_json=""
  if [ -n "${GOOGLE_APPLICATION_CREDENTIALS_JSON:-}" ]; then
    sa_json="$GOOGLE_APPLICATION_CREDENTIALS_JSON"
  elif [ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ] && [ -f "${GOOGLE_APPLICATION_CREDENTIALS:-}" ]; then
    sa_json="$(cat "$GOOGLE_APPLICATION_CREDENTIALS")"
  fi

  if [ -n "$sa_json" ] && have python3; then
    python3 - <<'PY' "$sa_json"
import json, sys, time, base64, urllib.request, urllib.parse
sa = json.loads(sys.argv[1])
scope = 'https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/identitytoolkit https://www.googleapis.com/auth/firebase'

def b64url(data):
    if isinstance(data, str): data = data.encode()
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()

header = {"alg":"RS256","typ":"JWT"}
now = int(time.time())
claim = {"iss":sa['client_email'],"scope":scope,"aud":"https://oauth2.googleapis.com/token","iat":now,"exp":now+3600}
msg = b64url(json.dumps(header,separators=(',',':'))) + '.' + b64url(json.dumps(claim,separators=(',',':')))

import subprocess, tempfile, os
def sign(msg, key_pem):
    try:
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import padding
        k = serialization.load_pem_private_key(key_pem.encode(), password=None)
        return k.sign(msg.encode(), padding.PKCS1v15(), hashes.SHA256())
    except Exception:
        with tempfile.NamedTemporaryFile(delete=False, mode='w') as f:
            f.write(key_pem); path = f.name
        try:
            p = subprocess.Popen(['openssl','dgst','-sha256','-sign',path,'-binary'],
                                 stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            sig, err = p.communicate(msg.encode())
            if p.returncode != 0: raise RuntimeError(err.decode())
            return sig
        finally:
            os.unlink(path)

jwt = msg + '.' + b64url(sign(msg, sa['private_key']))
body = urllib.parse.urlencode({'grant_type':'urn:ietf:params:oauth:grant-type:jwt-bearer','assertion':jwt}).encode()
req = urllib.request.Request('https://oauth2.googleapis.com/token', data=body)
print(json.loads(urllib.request.urlopen(req).read())['access_token'])
PY
    return 0
  fi

  if [ -n "$sa_json" ] && have node; then
    node -e '
const crypto=require("crypto"), https=require("https"), qs=require("querystring");
const sa=JSON.parse(process.argv[1]), now=Math.floor(Date.now()/1000);
const b64u=o=>Buffer.from(JSON.stringify(o)).toString("base64url");
const msg=b64u({alg:"RS256",typ:"JWT"})+"."+b64u({iss:sa.client_email,scope:"https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/identitytoolkit https://www.googleapis.com/auth/firebase",aud:"https://oauth2.googleapis.com/token",iat:now,exp:now+3600});
const s=crypto.createSign("RSA-SHA256"); s.update(msg); s.end();
const jwt=msg+"."+s.sign(sa.private_key).toString("base64url");
const body=qs.stringify({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:jwt});
const req=https.request("https://oauth2.googleapis.com/token",{method:"POST",headers:{"content-type":"application/x-www-form-urlencoded","content-length":Buffer.byteLength(body)}},r=>{let d="";r.on("data",c=>d+=c);r.on("end",()=>{try{process.stdout.write(JSON.parse(d).access_token||"")}catch(e){process.exit(1)}})});
req.on("error",()=>process.exit(1)); req.write(body); req.end();
' "$sa_json"
    return 0
  fi
  return 1
}

provision_with_rest() {
  local token
  token="$(get_access_token || true)"
  if [ -z "$token" ]; then
    err "Could not obtain an access token for the Identity Toolkit Admin API."
    printf "%s\n" "Provide ACCESS_TOKEN, 'gcloud auth login', or GOOGLE_APPLICATION_CREDENTIALS(_JSON)." >&2
    printf "%s\n" "For fully automatic Google Sign-In, upgrade: npm install -g --prefix ~/.local firebase-tools@latest" >&2
    return 1
  fi
  ok "Got access token"

  local base="https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT_ID}/defaultSupportedIdpConfigs/google.com"
  local auth_hdr="Authorization: Bearer ${token}"
  local ct="Content-Type: application/json"
  local payload mask resp status body

  if [ -n "$CLIENT_ID" ] && [ -n "$CLIENT_SECRET" ]; then
    payload="{\"name\":\"projects/${PROJECT_ID}/defaultSupportedIdpConfigs/google.com\",\"enabled\":true,\"clientId\":\"${CLIENT_ID}\",\"clientSecret\":\"${CLIENT_SECRET}\"}"
    mask="enabled,clientId,clientSecret"
  else
    warn "No Web OAuth client supplied; asking Firebase to create/use its default client."
    payload="{\"name\":\"projects/${PROJECT_ID}/defaultSupportedIdpConfigs/google.com\",\"enabled\":true}"
    mask="enabled"
  fi

  resp="$(curl -sS -w '\n__HTTP_STATUS__%{http_code}' -X PATCH "${base}?updateMask=${mask}" -H "$auth_hdr" -H "$ct" -d "$payload")"
  status="$(printf '%s' "$resp" | sed -n 's/.*__HTTP_STATUS__//p')"
  body="$(printf '%s' "$resp" | sed 's/__HTTP_STATUS__.*//')"

  if [ "$status" = "200" ]; then
    ok "Google Sign-In provider enabled (updated via Admin API)."
    REST_BODY="$body"
    return 0
  fi

  if [ "$status" = "404" ]; then
    resp="$(curl -sS -w '\n__HTTP_STATUS__%{http_code}' -X POST \
      "https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT_ID}/defaultSupportedIdpConfigs?idpId=google.com" \
      -H "$auth_hdr" -H "$ct" -d "$payload")"
    status="$(printf '%s' "$resp" | sed -n 's/.*__HTTP_STATUS__//p')"
    body="$(printf '%s' "$resp" | sed 's/__HTTP_STATUS__.*//')"
    if [ "$status" = "200" ] || [ "$status" = "201" ]; then
      ok "Google Sign-In provider enabled (created via Admin API)."
      REST_BODY="$body"
      return 0
    fi
  fi

  err "Failed to enable Google provider (HTTP ${status:-none})."
  printf '%s\n' "$body" >&2
  warn "Upgrade firebase-tools to >= 15.6.0 and re-run for automatic OAuth client creation."
  return 1
}

# ---------------------------------------------------------------------------
# Extract the generated Web client ID/secret for downstream tools
# ---------------------------------------------------------------------------
REST_BODY=""

extract_json_field() {
  local field="$1" source="$2"
  if [ -z "$source" ]; then return 1; fi
  if have python3; then
    python3 -c 'import json,sys; d=json.loads(sys.argv[2]); v=d.get(sys.argv[1]); print(v) if v else sys.exit(1)' "$field" "$source"
  elif have node; then
    node -e 'let d="";process.stdin.on("data",c=>d+=c);process.stdin.on("end",()=>{try{const j=JSON.parse(d);const v=j[process.argv[1]];if(v)process.stdout.write(String(v));else process.exit(1)}catch(e){process.exit(1)}})' "$field" <<<"$source"
  else
    printf '%s' "$source" | sed -n "s/.*\"${field}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p"
  fi
}

web_client_from_config_files() {
  local json_file="$OUTPUT_DIR/android/google-services.json"
  [ -f "$json_file" ] || return 1
  if have python3; then
    python3 - "$json_file" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(1)
clients = d.get("client", [])
# client_type 3 == WEB_CLIENT (the default_web_client_id used by Google Sign-In)
for c in clients:
    if str(c.get("client_type")) == "3":
        cid = c.get("client_id", "")
        if cid:
            print(cid)
            break
PY
    return $?
  fi
  if have node; then
    node -e '
const fs=require("fs"); let d; try{d=JSON.parse(fs.readFileSync(process.argv[1],"utf8"))}catch(e){process.exit(1)}
const c=(d.client||[]).find(x=>String(x.client_type)==="3"&&x.client_id);
if(c)process.stdout.write(c.client_id); else process.exit(1);
' "$json_file"
    return $?
  fi
  grep -o '"client_id"[[:space:]]*:[[:space:]]*"[0-9a-z.-]*\.apps\.googleusercontent\.com"' "$json_file" | head -n1 | sed 's/.*"\([^"]*\)"/\1/'
}

save_client_info() {
  local cid="${CLIENT_ID:-}" csec="${CLIENT_SECRET:-}"
  if [ -z "$cid" ]; then
    cid="$(extract_json_field clientId "$REST_BODY" || true)"
  fi
  if [ -z "$cid" ]; then
    cid="$(web_client_from_config_files || true)"
  fi
  if [ -z "$csec" ]; then
    csec="$(extract_json_field clientSecret "$REST_BODY" || true)"
  fi
  if [ -z "$cid" ] && [ -z "$csec" ]; then
    warn "Could not auto-read the generated Web OAuth client. Re-run after downloading configs if needed."
    return 0
  fi

  mkdir -p "$OUTPUT_DIR"
  local out="$OUTPUT_DIR/google-auth.json"
  if have python3; then
    python3 - "$out" "$PROJECT_ID" "$cid" "$csec" <<'PY'
import json, sys
out, project, cid, secret = sys.argv[1:5]
data = {"projectId": project, "webClientId": cid, "webClientSecret": secret,
        "note": "webClientSecret is sensitive. Keep output/ private."}
with open(out, "w") as f: json.dump(data, f, indent=2)
PY
  elif have node; then
    node -e 'const fs=require("fs");fs.writeFileSync(process.argv[1],JSON.stringify({projectId:process.argv[2],webClientId:process.argv[3],webClientSecret:process.argv[4],note:"webClientSecret is sensitive. Keep output/ private."},null,2))' "$out" "$PROJECT_ID" "$cid" "$csec"
  else
    printf '{"projectId":"%s","webClientId":"%s","webClientSecret":"%s"}\n' "$PROJECT_ID" "$cid" "$csec" > "$out"
  fi
  chmod 600 "$out" 2>/dev/null || true
  ok "Saved Web OAuth client info to $out"
  [ -n "$cid" ] && printf "  Web client ID: %s\n" "$cid"
}

# Run
if provision_with_cli; then
  save_client_info
  exit 0
fi

if provision_with_rest; then
  save_client_info
  exit 0
fi

exit 1

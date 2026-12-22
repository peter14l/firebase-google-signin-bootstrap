#!/usr/bin/env bash
# Enable Google sign-in provider for a Firebase project via Identity Toolkit Admin API.
#
# Requirements:
#   - curl
#   - an access token (one of):
#       * ACCESS_TOKEN env var
#       * gcloud auth print-access-token (Application Default / user login)
#       * SERVICE ACCOUNT JSON via GOOGLE_APPLICATION_CREDENTIALS (file path) or
#         GOOGLE_APPLICATION_CREDENTIALS_JSON (raw JSON) + python3 or node to mint a token
#
# Notes:
#   - Google provider typically requires a Web OAuth client ID and secret.
#   - If you don't have one yet, create an OAuth 2.0 Web client in Google Cloud Console
#     (APIs & Services > Credentials) for the same project, then re-run with:
#       GOOGLE_OAUTH_CLIENT_ID=... GOOGLE_OAUTH_CLIENT_SECRET=...
#   - This script is idempotent.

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
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

PROJECT_ID="${1:-${PROJECT_ID:-}}"
CLIENT_ID="${GOOGLE_OAUTH_CLIENT_ID:-${2:-}}"
CLIENT_SECRET="${GOOGLE_OAUTH_CLIENT_SECRET:-${3:-}}"

require_var "PROJECT_ID" "$PROJECT_ID"
have curl || die "curl is required"

header "Enable Google Sign-In provider"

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

  # Mint from service account JSON using python3 (stdlib only, signed JWT -> OAuth token)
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
client_email = sa['client_email']
private_key = sa['private_key']
scope = 'https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/identitytoolkit https://www.googleapis.com/auth/firebase'

def b64url(data):
    if isinstance(data, str): data = data.encode()
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()

header = {"alg":"RS256","typ":"JWT"}
now = int(time.time())
claim = {
  "iss": client_email,
  "scope": scope,
  "aud": "https://oauth2.googleapis.com/token",
  "iat": now,
  "exp": now + 3600,
}
msg = b64url(json.dumps(header, separators=(',',':'))) + '.' + b64url(json.dumps(claim, separators=(',',':')))

# Sign with private key using cryptography if available, else openssl via subprocess
import subprocess, tempfile, os
def sign_with_openssl(msg, key_pem):
    with tempfile.NamedTemporaryFile(delete=False, mode='w') as kf:
        kf.write(key_pem)
        kpath = kf.name
    try:
        p = subprocess.Popen(['openssl','dgst','-sha256','-sign',kpath,'-binary'],
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        sig, err = p.communicate(msg.encode())
        if p.returncode != 0:
            raise RuntimeError(err.decode())
        return sig
    finally:
        os.unlink(kpath)

try:
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding
    key = serialization.load_pem_private_key(private_key.encode(), password=None)
    sig = key.sign(msg.encode(), padding.PKCS1v15(), hashes.SHA256())
except Exception:
    sig = sign_with_openssl(msg, private_key)

jwt = msg + '.' + b64url(sig)
data = urllib.parse.urlencode({
  'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer',
  'assertion': jwt
}).encode()
req = urllib.request.Request('https://oauth2.googleapis.com/token', data=data)
resp = json.loads(urllib.request.urlopen(req).read())
print(resp['access_token'])
PY
    return 0
  fi

  if [ -n "$sa_json" ] && have node; then
    node -e '
const crypto=require("crypto"), https=require("https"), qs=require("querystring");
const sa=JSON.parse(process.argv[1]);
const now=Math.floor(Date.now()/1000);
const b64u=o=>Buffer.from(JSON.stringify(o)).toString("base64url");
const header=b64u({alg:"RS256",typ:"JWT"});
const claim=b64u({iss:sa.client_email,scope:"https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/identitytoolkit https://www.googleapis.com/auth/firebase",aud:"https://oauth2.googleapis.com/token",iat:now,exp:now+3600});
const msg=header+"."+claim;
const sign=crypto.createSign("RSA-SHA256"); sign.update(msg); sign.end();
const jwt=msg+"."+sign.sign(sa.private_key).toString("base64url");
const body=qs.stringify({grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:jwt});
const req=https.request("https://oauth2.googleapis.com/token",{method:"POST",headers:{"content-type":"application/x-www-form-urlencoded","content-length":Buffer.byteLength(body)}},res=>{let d="";res.on("data",c=>d+=c);res.on("end",()=>{try{process.stdout.write(JSON.parse(d).access_token||"")}catch(e){process.exit(1)}})});
req.on("error",()=>process.exit(1)); req.write(body); req.end();
' "$sa_json"
    return 0
  fi

  return 1
}

TOKEN="$(get_access_token || true)"
if [ -z "$TOKEN" ]; then
  err "Could not obtain an access token."
  printf "%s\n" "Provide one of:" >&2
  printf "  - ACCESS_TOKEN env var\n" >&2
  printf "  - 'gcloud auth login' / 'gcloud auth application-default login'\n" >&2
  printf "  - GOOGLE_APPLICATION_CREDENTIALS(_JSON) service account + python3/node\n" >&2
  die "No access token available for Identity Toolkit API"
fi
ok "Got access token"

BASE="https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT_ID}/defaultSupportedIdpConfigs/google.com"
AUTH_HDR="Authorization: Bearer ${TOKEN}"
CT="Content-Type: application/json"

# Build payload
if [ -n "$CLIENT_ID" ] && [ -n "$CLIENT_SECRET" ]; then
  PAYLOAD=$(cat <<JSON
{"name":"projects/${PROJECT_ID}/defaultSupportedIdpConfigs/google.com","enabled":true,"clientId":"${CLIENT_ID}","clientSecret":"${CLIENT_SECRET}"}
JSON
)
  MASK="enabled,clientId,clientSecret"
else
  warn "GOOGLE_OAUTH_CLIENT_ID/SECRET not provided."
  warn "Attempting to enable provider without explicit client credentials."
  warn "If this fails, create a Web OAuth client in Google Cloud Console and re-run with credentials."
  PAYLOAD=$(cat <<JSON
{"name":"projects/${PROJECT_ID}/defaultSupportedIdpConfigs/google.com","enabled":true}
JSON
)
  MASK="enabled"
fi

# Try PATCH first (config exists)
http_patch() {
  curl -sS -w "\n__HTTP_STATUS__%{http_code}" -X PATCH \
    "${BASE}?updateMask=${MASK}" \
    -H "$AUTH_HDR" -H "$CT" \
    -d "$PAYLOAD"
}

# Try POST create (config doesn't exist yet) - note: defaultSupportedIdpConfigs uses create with idpId param
http_create() {
  local create_base="https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT_ID}/defaultSupportedIdpConfigs?idpId=google.com"
  curl -sS -w "\n__HTTP_STATUS__%{http_code}" -X POST \
    "$create_base" \
    -H "$AUTH_HDR" -H "$CT" \
    -d "$PAYLOAD"
}

parse_response() {
  local resp="$1"
  local body status
  status="$(printf "%s" "$resp" | sed -n 's/.*__HTTP_STATUS__//p')"
  body="$(printf "%s" "$resp" | sed 's/__HTTP_STATUS__.*//')"
  printf "%s\n%s" "$status" "$body"
}

resp="$(http_patch)"
status="$(printf "%s" "$resp" | sed -n 's/.*__HTTP_STATUS__//p')"
body="$(printf "%s" "$resp" | sed 's/__HTTP_STATUS__.*//')"

if [ "$status" = "200" ]; then
  ok "Google Sign-In provider enabled (updated)."
  printf "%s\n" "$body" | sed -n '1,6p'
  exit 0
fi

if [ "$status" = "404" ]; then
  log "Provider config not found, creating..."
  resp2="$(http_create)"
  status2="$(printf "%s" "$resp2" | sed -n 's/.*__HTTP_STATUS__//p')"
  body2="$(printf "%s" "$resp2" | sed 's/__HTTP_STATUS__.*//')"
  if [ "$status2" = "200" ] || [ "$status2" = "201" ]; then
    ok "Google Sign-In provider enabled (created)."
    printf "%s\n" "$body2" | sed -n '1,6p'
    exit 0
  else
    err "Failed to create Google provider config (HTTP $status2)."
    printf "%s\n" "$body2" >&2
    exit 1
  fi
fi

err "Failed to enable Google provider (HTTP $status)."
printf "%s\n" "$body" >&2
if printf "%s" "$body" | grep -qi "client"; then
  warn "Hint: Google Sign-In usually needs a Web OAuth client ID/secret."
  warn "Set GOOGLE_OAUTH_CLIENT_ID and GOOGLE_OAUTH_CLIENT_SECRET, then retry."
fi
exit 1

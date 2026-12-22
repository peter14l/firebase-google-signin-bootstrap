# Shared helpers for the native Windows PowerShell bootstrap.
# Compatible with Windows PowerShell 5.1+ and PowerShell 7 (pwsh).

if (-not (Get-Variable FGS -Scope Global -ErrorAction SilentlyContinue)) {
  $Global:FGS = @{}
}

$FGS.Root = Split-Path -Parent $PSScriptRoot
$FGS.ConfigFile = if ($env:CONFIG_FILE) { $env:CONFIG_FILE } else { Join-Path $FGS.Root 'config\.env' }
$FGS.OutputDir = if ($env:OUTPUT_DIR) { $env:OUTPUT_DIR } else { Join-Path $FGS.Root 'output' }
$FGS.FirebaseBin = if ($env:FIREBASE_BIN) { $env:FIREBASE_BIN } else { 'firebase' }
$FGS.NonInteractive = ($env:NONINTERACTIVE -eq '1')
foreach ($k in @('ProjectMode','ProjectId','DisplayName','AndroidPackage','AndroidSha1','IosBundleId','WebAppName','SupportEmail','RedirectUris','SupabaseRef','GhRepo','ClientId','ClientSecret','BrandName')) {
  if (-not $FGS.ContainsKey($k)) { $FGS[$k] = '' }
}
if (-not $FGS.ContainsKey('DoAndroid')) { $FGS.DoAndroid = '1' }
if (-not $FGS.ContainsKey('DoIos')) { $FGS.DoIos = '1' }
if (-not $FGS.ContainsKey('DoWeb')) { $FGS.DoWeb = '1' }
if (-not $FGS.ContainsKey('DoEnableGoogleAuth')) { $FGS.DoEnableGoogleAuth = '1' }
if (-not $FGS.ContainsKey('DoDownstream')) { $FGS.DoDownstream = '1' }

$script:UseColor = ($env:NO_COLOR -ne '1') -and ($PSVersionTable.PSVersion.Major -ge 7 -or $env:WT_SESSION)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-FgsLine {
  param([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::Gray)
  if ($script:UseColor) { Write-Host $Text -ForegroundColor $Color } else { Write-Host $Text }
}
function Write-Info  { param([string]$M) Write-FgsLine "ℹ $M" ([ConsoleColor]::Cyan) }
function Write-Ok    { param([string]$M) Write-FgsLine "✔ $M" ([ConsoleColor]::Green) }
function Write-Warn  { param([string]$M) Write-FgsLine "⚠ $M" ([ConsoleColor]::Yellow) }
function Write-Err   { param([string]$M) Write-Host "✖ $M" -ForegroundColor Red }
function Write-Hr    { Write-FgsLine ('─' * 60) ([ConsoleColor]::DarkGray) }
function Write-Header {
  param([string]$Title)
  Write-Host ''
  Write-FgsLine "━━━ $Title ━━━" ([ConsoleColor]::Cyan)
}
function Write-Banner {
  if ($script:UseColor) { Clear-Host }
  Write-FgsLine '   ____                   _        ____  _                ___       ' ([ConsoleColor]::Green)
  Write-FgsLine '  / ___| ___   ___   __ _| | ___  / ___|(_) __ _ _ __    |_ _|_ __  ' ([ConsoleColor]::Green)
  Write-FgsLine ' | |  _ / _ \ / _ \ / _` | |/ _ \ \___ \| |/ _` | |''_ \    | || ''_ \ ' ([ConsoleColor]::Green)
  Write-FgsLine ' | |_| | (_) | (_) | (_| | |  __/  ___) | | (_| | | | |   | || | | |' ([ConsoleColor]::Green)
  Write-FgsLine '  \____|\___/ \___/ \__, |_|\___| |____/|_|\__, |_| |_|  |___|_| |_|' ([ConsoleColor]::Green)
  Write-FgsLine '                    |___/                  |___/                    ' ([ConsoleColor]::Green)
  Write-FgsLine '      Firebase + Google Sign-In bootstrap (Android / iOS / Web)       ' ([ConsoleColor]::DarkGray)
  Write-Hr
}
function Fail-Fgs { param([string]$M) Write-Err $M; throw $M }

function Read-FgsPrompt {
  param([string]$Label, [string]$Default = '')
  if ($Default) { $val = Read-Host "➜ $Label [$Default]" } else { $val = Read-Host "➜ $Label" }
  if ([string]::IsNullOrWhiteSpace($val)) { return $Default }
  return $val.Trim()
}
function Read-FgsSecret {
  param([string]$Label)
  $sec = Read-Host "➜ $Label (hidden)" -AsSecureString
  $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
  try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
  finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
function Read-FgsConfirm {
  param([string]$Label, [string]$Default = 'y')
  $hint = if ($Default -eq 'n') { 'y/N' } else { 'Y/n' }
  $val = (Read-Host "➜ $Label [$hint]").Trim().ToLowerInvariant()
  if (-not $val) { $val = $Default }
  return ($val -eq 'y' -or $val -eq 'yes')
}
function Read-FgsChoice {
  param([string]$Title, [string[]]$Options)
  Write-Host ''
  Write-FgsLine $Title ([ConsoleColor]::White)
  for ($i = 0; $i -lt $Options.Count; $i++) {
    Write-Host ("  {0}) {1}" -f ($i + 1), $Options[$i]) -ForegroundColor Cyan
  }
  $val = (Read-Host "➜ Select [1-$($Options.Count)]").Trim()
  $n = 0
  if ([int]::TryParse($val, [ref]$n) -and $n -ge 1 -and $n -le $Options.Count) { return $Options[$n - 1] }
  return $null
}
function Pause-Fgs {
  if ($FGS.NonInteractive) { return }
  Write-Host "`nPress Enter to continue..." -ForegroundColor DarkGray
  Read-Host | Out-Null
}

function Save-FgsConfig {
  param([string]$Path = $FGS.ConfigFile)
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $lines = @(
    '# Generated/updated by firebase-google-signin-bootstrap (Windows PowerShell)'
    '# PROJECT_MODE: "create" or "existing"'
    "PROJECT_MODE=`"$($FGS.ProjectMode)`""
    "PROJECT_ID=`"$($FGS.ProjectId)`""
    "DISPLAY_NAME=`"$($FGS.DisplayName)`""
    "ANDROID_PACKAGE=`"$($FGS.AndroidPackage)`""
    "ANDROID_SHA1=`"$($FGS.AndroidSha1)`""
    "IOS_BUNDLE_ID=`"$($FGS.IosBundleId)`""
    "WEB_APP_NAME=`"$($FGS.WebAppName)`""
    "OUTPUT_DIR=`"$($FGS.OutputDir)`""
    "GOOGLE_AUTH_SUPPORT_EMAIL=`"$($FGS.SupportEmail)`""
    "GOOGLE_AUTH_REDIRECT_URIS=`"$($FGS.RedirectUris)`""
    "SUPABASE_PROJECT_REF=`"$($FGS.SupabaseRef)`""
    "GH_REPO=`"$($FGS.GhRepo)`""
    'NONINTERACTIVE=0'
  )
  [IO.File]::WriteAllText($Path, (($lines -join "`r`n") + "`r`n"), [Text.UTF8Encoding]::new($false))
  Write-Ok "Saved config: $Path"
}
function Load-FgsConfig {
  param([string]$Path = $FGS.ConfigFile)
  if (-not (Test-Path $Path)) { return }
  foreach ($raw in (Get-Content -Path $Path)) {
    $line = $raw.Trim()
    if (-not $line -or $line.StartsWith('#')) { continue }
    if ($line -notmatch '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { continue }
    $key = $Matches[1]; $val = $Matches[2].Trim()
    if ($val.Length -ge 2 -and $val.StartsWith('"') -and $val.EndsWith('"')) { $val = $val.Substring(1, $val.Length - 2) }
    if ($val -eq '1' -or $val -eq '0') {
      # leave numeric env-style flags as strings
    }
    $map = @{
      PROJECT_MODE = 'ProjectMode'; PROJECT_ID = 'ProjectId'; DISPLAY_NAME = 'DisplayName'
      ANDROID_PACKAGE = 'AndroidPackage'; ANDROID_SHA1 = 'AndroidSha1'; IOS_BUNDLE_ID = 'IosBundleId'
      WEB_APP_NAME = 'WebAppName'; OUTPUT_DIR = 'OutputDir'; GOOGLE_AUTH_SUPPORT_EMAIL = 'SupportEmail'
      GOOGLE_AUTH_REDIRECT_URIS = 'RedirectUris'; SUPABASE_PROJECT_REF = 'SupabaseRef'; GH_REPO = 'GhRepo'
      NONINTERACTIVE = 'NonInteractive'
    }
    if ($map.ContainsKey($key)) {
      if ($map[$key] -eq 'NonInteractive') { $FGS.NonInteractive = ($val -eq '1' -or $val -eq 'True') }
      else { $FGS[$map[$key]] = $val }
    }
  }
  Write-Ok "Loaded config: $Path"
}

function Test-FgsSha1 {
  param([string]$Value)
  return ($Value -cmatch '^([A-F0-9]{2}:){19}[A-F0-9]{2}$')
}
function Normalize-FgsSha1 {
  param([string]$Value)
  return ($Value -replace '\s', '').ToUpperInvariant()
}
function New-FgsProjectIdSuggestion {
  param([string]$Base)
  $slug = ($Base.ToLowerInvariant() -replace '[^a-z0-9]', '-' -replace '-{2,}', '-' -replace '^-', '' -replace '-$', '')
  if (-not $slug) { $slug = 'my-app' }
  if ($slug -notmatch '^[a-z]') { $slug = "app-$slug" }
  $slug = $slug.Substring(0, [Math]::Min(24, $slug.Length)).TrimEnd('-')
  $suffix = ((Get-Date -Format 'yyMMdd') + '-' + (Get-Random -Minimum 1000 -Maximum 9999)).Substring(0, 10)
  return (($slug + '-' + $suffix).Substring(0, [Math]::Min(30, ($slug + '-' + $suffix).Length))).TrimEnd('-')
}

function Invoke-FgsRest {
  param([string]$Method, [string]$Uri, [hashtable]$Headers = @{}, [string]$Body = '')
  $hdrs = @{}
  foreach ($k in $Headers.Keys) { if ($k -ine 'Content-Type') { $hdrs[$k] = $Headers[$k] } }
  $params = @{ Method = $Method; Uri = $Uri; Headers = $hdrs; UseBasicParsing = $true; ErrorAction = 'Stop' }
  if ($Body) { $params['Body'] = $Body }
  if ($Headers.ContainsKey('Content-Type')) { $params['ContentType'] = $Headers['Content-Type'] }
  elseif ($Body) { $params['ContentType'] = 'application/json' }
  try {
    $r = Invoke-WebRequest @params
    return @{ Status = [int]$r.StatusCode; Body = [string]$r.Content }
  } catch {
    $resp = $_.Exception.Response
    $status = 0; $text = $_.Exception.Message
    if ($resp) {
      try { $status = [int]$resp.StatusCode } catch { }
      try {
        $sr = New-Object IO.StreamReader($resp.GetResponseStream())
        $text = $sr.ReadToEnd()
      } catch { }
    }
    return @{ Status = $status; Body = $text }
  }
}

# Minimal PKCS#8 PEM -> RSAParameters parser (works on .NET Framework 4.6+ / PS 5.1 and PS 7).
function Read-FgsDerTlv {
  param([byte[]]$Bytes, [int]$Offset)
  $tag = $Bytes[$Offset]
  $i = $Offset + 1
  $len = [int]$Bytes[$i]; $i++
  if ($len -band 0x80) {
    $n = $len -band 0x7F
    $len = 0
    for ($k = 0; $k -lt $n; $k++) { $len = ($len -shl 8) -bor [int]$Bytes[$i]; $i++ }
  }
  return @{ Tag = $tag; Start = $i; Length = $len; Next = ($i + $len) }
}
function Get-RsaParamsFromPem {
  param([string]$Pem)
  $b64 = ($Pem -replace '-----BEGIN [^-]+-----', '' -replace '-----END [^-]+-----', '' -replace '\s', '')
  $der = [Convert]::FromBase64String($b64)
  $outer = Read-FgsDerTlv $der 0
  $pos = $outer.Start
  Read-FgsDerTlv $der $pos | Out-Null # version
  $alg = Read-FgsDerTlv $der $pos
  $pos = $alg.Next
  $pk = Read-FgsDerTlv $der $pos
  $pos = $pk.Start
  $inner = Read-FgsDerTlv $der $pos
  $p = $inner.Start
  $ints = @()
  for ($j = 0; $j -lt 9; $j++) {
    $tlv = Read-FgsDerTlv $der $p
    $bytes = New-Object byte[] $tlv.Length
    [Array]::Copy($der, $tlv.Start, $bytes, 0, $tlv.Length)
    while ($bytes.Length -gt 1 -and $bytes[0] -eq 0) { $bytes = $bytes[1..($bytes.Length - 1)] }
    $ints += ,$bytes
    $p = $tlv.Next
  }
  $rp = New-Object Security.Cryptography.RSAParameters
  $rp.Modulus = $ints[1]; $rp.Exponent = $ints[2]; $rp.D = $ints[3]
  $rp.P = $ints[4]; $rp.Q = $ints[5]; $rp.DP = $ints[6]; $rp.DQ = $ints[7]; $rp.InverseQ = $ints[8]
  return $rp
}
function Get-FgsAccessToken {
  if ($env:ACCESS_TOKEN) { return $env:ACCESS_TOKEN }
  if (Get-Command gcloud -ErrorAction SilentlyContinue) {
    $t = (& gcloud auth print-access-token 2>$null | Out-String).Trim()
    if ($t) { return $t }
  }
  $saJson = $env:GOOGLE_APPLICATION_CREDENTIALS_JSON
  if (-not $saJson -and $env:GOOGLE_APPLICATION_CREDENTIALS -and (Test-Path $env:GOOGLE_APPLICATION_CREDENTIALS)) {
    $saJson = Get-Content -Raw -Path $env:GOOGLE_APPLICATION_CREDENTIALS
  }
  if (-not $saJson) { return '' }
  try {
    $sa = $saJson | ConvertFrom-Json
    $b64u = {
      param([string]$S)
      [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($S)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    }
    $now = [int][Math]::Floor([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $scope = 'https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/identitytoolkit https://www.googleapis.com/auth/firebase'
    $header = & $b64u '{"alg":"RS256","typ":"JWT"}'
    $claims = & $b64u ((@{
      iss = $sa.client_email; scope = $scope; aud = 'https://oauth2.googleapis.com/token'
      iat = $now; exp = $now + 3600
    } | ConvertTo-Json -Compress))
    $signingInput = "$header.$claims"
    $rsa = [Security.Cryptography.RSA]::Create()
    try {
      $rsa.ImportParameters((Get-RsaParamsFromPem $sa.private_key))
      $sig = $rsa.SignData([Text.Encoding]::UTF8.GetBytes($signingInput), [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
      $jwt = "$signingInput." + [Convert]::ToBase64String($sig).TrimEnd('=').Replace('+', '-').Replace('/', '_')
      $body = "grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=$jwt"
      $r = Invoke-FgsRest -Method POST -Uri 'https://oauth2.googleapis.com/token' -Headers @{ 'Content-Type' = 'application/x-www-form-urlencoded' } -Body $body
      if ($r.Status -eq 200) { return (($r.Body | ConvertFrom-Json).access_token) }
    } finally { $rsa.Dispose() }
  } catch {
    Write-Warn "Service-account token failed: $($_.Exception.Message)"
  }
  return ''
}

function Get-FgsWebClientFromFile {
  $file = Join-Path $FGS.OutputDir 'android\google-services.json'
  if (-not (Test-Path $file)) { return '' }
  try {
    $d = Get-Content -Raw -Path $file | ConvertFrom-Json
    foreach ($c in $d.client) {
      if ("$($c.client_type)" -eq '3' -and $c.client_id) { return [string]$c.client_id }
    }
  } catch { }
  return ''
}
function Get-FgsAuthJson {
  $file = Join-Path $FGS.OutputDir 'google-auth.json'
  if (-not (Test-Path $file)) { return $null }
  try { return (Get-Content -Raw -Path $file | ConvertFrom-Json) } catch { return $null }
}
function Save-FgsAuthJson {
  param([string]$ClientId, [string]$ClientSecret)
  if (-not $ClientId -and -not $ClientSecret) {
    Write-Warn 'Could not auto-read the generated Web OAuth client. Re-run after downloading configs if needed.'
    return
  }
  if (-not (Test-Path $FGS.OutputDir)) { New-Item -ItemType Directory -Path $FGS.OutputDir -Force | Out-Null }
  $obj = [ordered]@{
    projectId = $FGS.ProjectId
    webClientId = $ClientId
    webClientSecret = $ClientSecret
    note = 'webClientSecret is sensitive. Keep output/ private.'
  }
  $out = Join-Path $FGS.OutputDir 'google-auth.json'
  [IO.File]::WriteAllText($out, ($obj | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
  Write-Ok "Saved Web OAuth client info to $out"
  if ($ClientId) { Write-Host "  Web client ID: $ClientId" }
}

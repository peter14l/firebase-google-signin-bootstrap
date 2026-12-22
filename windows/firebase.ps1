# Firebase CLI helpers for the native Windows PowerShell bootstrap.

function Get-FbVersion {
  param([string]$Bin = $FGS.FirebaseBin)
  try {
    $out = (& $Bin --version 2>$null | Out-String).Trim()
    if ($out -match '(\d+\.\d+\.\d+)') { return $Matches[1] }
  } catch { }
  return ''
}
function Test-FbVersionGe {
  param([string]$Actual, [string]$Minimum = '15.6.0')
  if (-not $Actual) { return $false }
  $a = $Actual.Split('.'); $b = $Minimum.Split('.')
  for ($i = 0; $i -lt 3; $i++) {
    $x = 0; $y = 0
    [void][int]::TryParse($(if ($i -lt $a.Length) { $a[$i] } else { '0' }), [ref]$x)
    [void][int]::TryParse($(if ($i -lt $b.Length) { $b[$i] } else { '0' }), [ref]$y)
    if ($x -gt $y) { return $true }
    if ($x -lt $y) { return $false }
  }
  return $true
}

function Find-FirebaseInPath {
  $cmd = Get-Command firebase -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $candidates = @(
    (Join-Path $env:USERPROFILE '\.firebase-bootstrap\bin\firebase.exe'),
    (Join-Path $env:LOCALAPPDATA '\firebase-tools\firebase.exe'),
    (Join-Path $env:APPDATA '\npm\firebase.cmd'),
    (Join-Path $env:ProgramFiles '\nodejs\firebase.cmd')
  )
  foreach ($c in $candidates) { if ($c -and (Test-Path $c)) { return $c } }
  return ''
}

function Install-FirebaseCli {
  # Downloads the official standalone Windows binary (no Node.js required) or uses npm.
  $binDir = Join-Path $env:USERPROFILE '\.firebase-bootstrap\bin'
  if (-not (Test-Path $binDir)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
  $target = Join-Path $binDir 'firebase.exe'
  $url = 'https://github.com/firebase/firebase-tools/releases/latest/download/firebase-tools-win.exe'

  Write-Info "Downloading official standalone Firebase CLI to $target ..."
  try {
    Invoke-WebRequest -Uri $url -OutFile $target -UseBasicParsing -ErrorAction Stop
    $FGS.FirebaseBin = $target
    $env:PATH = "$binDir;$env:PATH"
    $ver = Get-FbVersion $target
    if (-not $ver) { throw 'downloaded binary did not report a version' }
    Write-Ok "Firebase CLI installed: $ver"
    Add-FgsUserPath $binDir
    return $target
  } catch {
    Write-Warn "Standalone download failed: $($_.Exception.Message)"
    if (Get-Command npm -ErrorAction SilentlyContinue) {
      Write-Info 'Falling back to: npm install -g firebase-tools'
      & npm install -g firebase-tools
      $found = Find-FirebaseInPath
      if ($found) { $FGS.FirebaseBin = $found; return $found }
    }
    Fail-Fgs 'Firebase CLI installation failed. Install manually from https://firebase.google.com/docs/cli and re-run.'
  }
}

function Add-FgsUserPath {
  param([string]$Dir)
  if ($env:OS -ne 'Windows_NT') { return }
  try {
    $current = [Environment]::GetEnvironmentVariable('Path', 'User')
    $parts = @($current -split ';' | Where-Object { $_ })
    if ($parts -notcontains $Dir) {
      $parts += $Dir
      [Environment]::SetEnvironmentVariable('Path', ($parts -join ';'), 'User')
      Write-Ok "Added $Dir to your Windows user PATH"
    }
  } catch { Write-Warn "Could not update user PATH: $($_.Exception.Message)" }
}

function Require-Firebase {
  $found = Find-FirebaseInPath
  if ($found) { $FGS.FirebaseBin = $found }
  $ver = Get-FbVersion
  if ($ver) {
    Write-Ok "Firebase CLI found: $ver"
    if (-not (Test-FbVersionGe $ver '15.6.0')) {
      Write-Warn "firebase-tools $ver is older than 15.6.0; automatic OAuth client creation needs an upgrade."
    }
    return $FGS.FirebaseBin
  }
  Write-Warn 'Firebase CLI (firebase-tools) not found.'
  if ($FGS.NonInteractive) { Fail-Fgs 'Firebase CLI is required (non-interactive mode cannot install it).' }
  $choice = Read-FgsChoice 'How would you like to install Firebase CLI?' @(
    'Download standalone Windows binary (recommended, no Node.js needed)',
    'Install with npm (requires Node.js 22+)',
    'I installed it manually - retry detection',
    'Cancel'
  )
  switch ($choice) {
    { $_ -like 'Download*' } { return (Install-FirebaseCli) }
    { $_ -like 'Install with npm*' } {
      if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { Fail-Fgs 'npm not found. Install Node.js 22+ from https://nodejs.org or choose the standalone binary.' }
      & npm install -g firebase-tools
      $found = Find-FirebaseInPath
      if ($found) { $FGS.FirebaseBin = $found; return $found }
      Fail-Fgs 'npm install failed.'
    }
    { $_ -like 'I installed*' } {
      $found = Find-FirebaseInPath
      if ($found) { $FGS.FirebaseBin = $found; return $found }
      Fail-Fgs 'Firebase CLI still not detected. Add it to PATH and retry.'
    }
    default { Fail-Fgs 'Firebase CLI is required. Install it, then re-run.' }
  }
}

function Invoke-Fb {
  param([string[]]$Arguments, [switch]$Quiet)
  $bin = $FGS.FirebaseBin
  if (-not $bin) { $bin = Require-Firebase }
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $out = (& $bin @Arguments 2>&1 | Out-String)
  $code = $LASTEXITCODE
  $ErrorActionPreference = $old
  if (-not $Quiet -and $out.Trim()) { Write-Host $out.TrimEnd() }
  return @{ Code = [int]$code; Output = $out }
}

function Invoke-FbLive {
  param([string[]]$Arguments)
  $bin = $FGS.FirebaseBin
  if (-not $bin) { $bin = Require-Firebase }
  & $bin @Arguments
  return [int]$LASTEXITCODE
}

function Get-FbJson {
  param([string[]]$Arguments)
  $r = Invoke-Fb -Arguments $Arguments -Quiet
  $text = $r.Output
  $idx = $text.IndexOfAny([char[]]@('{', '['))
  if ($idx -lt 0) { return $null }
  try { return ($text.Substring($idx) | ConvertFrom-Json) } catch { return $null }
}

function Ensure-FirebaseLogin {
  [void](Require-Firebase)
  $r = Invoke-Fb -Arguments @('projects:list', '--non-interactive') -Quiet
  if ($r.Code -eq 0) { Write-Ok 'Firebase CLI is authenticated'; return }
  Write-Warn 'Firebase CLI is not authenticated.'
  if (-not (Read-FgsConfirm 'Run "firebase login" now?' 'y')) { Fail-Fgs 'Authentication required. Run: firebase login' }
  $code = Invoke-FbLive -Arguments @('login')
  if ($code -ne 0) { Fail-Fgs 'Firebase login failed' }
  $r = Invoke-Fb -Arguments @('projects:list', '--non-interactive') -Quiet
  if ($r.Code -ne 0) { Fail-Fgs 'Still not authenticated after login' }
  Write-Ok 'Firebase CLI authenticated'
}

function Get-FbProjects {
  $d = Get-FbJson -Arguments @('projects:list', '--json', '--non-interactive')
  if ($d -and $d.result) { return @($d.result | ForEach-Object { $_.projectId }) }
  $r = Invoke-Fb -Arguments @('projects:list', '--non-interactive') -Quiet
  $ids = @()
  foreach ($line in ($r.Output -split "`r?`n")) {
    if ($line -match '│') {
      $cells = $line -split '│'
      if ($cells.Count -ge 3) {
        $id = $cells[2].Trim()
        if ($id -match '^[a-z][a-z0-9-]{4,29}$') { $ids += $id }
      }
    } elseif ($line -match '\s+([a-z][a-z0-9-]{4,29})\s+') {
      $ids += $Matches[1]
    }
  }
  return $ids
}

function Ensure-FirebaseProject {
  param([string]$ProjectId, [string]$DisplayName, [string]$Mode = '')
  if (-not $ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  if (-not $DisplayName) { $DisplayName = $ProjectId }
  if (-not $Mode) { $Mode = $FGS.ProjectMode }
  Write-Header 'Project'

  $projects = @(Get-FbProjects)
  if ($projects -contains $ProjectId) { Write-Ok "Project exists and is accessible: $ProjectId"; $FGS.ProjectId = $ProjectId; return }

  if ($Mode -eq 'existing') {
    Write-Err "Project '$ProjectId' was not found in your account / not accessible."
    Write-Warn 'If it exists under a different account, run: firebase login --reauth'
    Write-Warn "If it's a GCP project not yet Firebase-enabled, run: firebase projects:addfirebase $ProjectId"
    Fail-Fgs "Existing project '$ProjectId' not accessible."
  }

  Write-Info "Project '$ProjectId' not found in your account (or not accessible)."
  $attemptCreate = ($Mode -eq 'create') -or $FGS.NonInteractive -or (Read-FgsConfirm "Create Firebase project '$ProjectId' now?" 'y')
  if (-not $attemptCreate) { Fail-Fgs 'Project must exist before continuing.' }

  while ($true) {
    $r = Invoke-Fb -Arguments @('projects:create', $ProjectId, '--display-name', $DisplayName, '--non-interactive')
    if ($r.Code -eq 0) { Write-Ok "Created project: $ProjectId"; $FGS.ProjectId = $ProjectId; return }
    Write-Warn "Could not create project '$ProjectId'."
    Write-Warn 'Common causes: project ID already taken globally, billing/org restrictions, or permissions.'
    Write-Info "If the GCP project exists but isn't Firebase-enabled, run: firebase projects:addfirebase $ProjectId"
    if ($FGS.NonInteractive -or -not (Read-FgsConfirm 'Try a different project ID?' 'y')) {
      Fail-Fgs "Project creation/enablement failed for '$ProjectId'"
    }
    $ProjectId = Read-FgsPrompt 'New project ID' (New-FgsProjectIdSuggestion $DisplayName)
    if (-not $ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  }
}

function Find-FbAppId {
  param([string]$ProjectId, [string]$Platform, [string]$Field, [string]$Value)
  $d = Get-FbJson -Arguments @('apps:list', $Platform, '--project', $ProjectId, '--json')
  if ($d -and $d.result) {
    foreach ($a in $d.result) {
      $actual = if ($Field -eq 'displayName') { $(if ($a.displayName) { $a.displayName } else { $a.name }) } else { $a.$Field }
      if ("$actual" -eq "$Value" -and $a.appId) { return [string]$a.appId }
    }
  }
  return ''
}

function Ensure-FbApp {
  param([string]$ProjectId, [string]$Platform, [string]$DisplayName, [string]$MatchField, [string]$MatchValue, [string[]]$ExtraArgs)
  $label = switch ($Platform) { 'ANDROID' { 'Android app' } 'IOS' { 'iOS app' } default { 'Web app' } }
  Write-Header $label
  $id = Find-FbAppId $ProjectId $Platform $MatchField $MatchValue
  if ($id) { Write-Ok "$label exists: $MatchValue ($id)"; return $id }
  Write-Info "Creating $label : $MatchValue"
  $args = @('apps:create', $Platform, $DisplayName, '--project', $ProjectId, '--non-interactive') + $ExtraArgs
  $r = Invoke-Fb -Arguments $args
  if ($r.Code -ne 0) { Fail-Fgs "Failed to create $label" }
  $pattern = switch ($Platform) {
    'ANDROID' { '[0-9]+:[0-9]+:android:[a-f0-9]+' }
    'IOS'     { '[0-9]+:[0-9]+:ios:[a-f0-9]+' }
    default   { '[0-9]+:[0-9]+:web:[a-f0-9]+' }
  }
  $m = [regex]::Match($r.Output, $pattern)
  if ($m.Success) { $id = $m.Value }
  if (-not $id) { $id = Find-FbAppId $ProjectId $Platform $MatchField $MatchValue }
  if (-not $id) { Fail-Fgs "$label created but could not determine app ID" }
  Write-Ok "Created $label : $id"
  return $id
}

function Add-FbAndroidSha {
  param([string]$ProjectId, [string]$AppId, [string]$Sha1)
  if (-not $Sha1) { Write-Warn 'No Android SHA-1 provided; skipping SHA add.'; return }
  $Sha1 = Normalize-FgsSha1 $Sha1
  if (-not (Test-FgsSha1 $Sha1)) { Fail-Fgs "Invalid SHA-1 format: $Sha1 (expected AA:BB:...:FF)" }
  Write-Header 'Android SHA-1'
  $r = Invoke-Fb -Arguments @('apps:android:sha:list', $AppId, '--project', $ProjectId) -Quiet
  if ($r.Output.ToUpperInvariant().Contains($Sha1)) { Write-Ok "SHA-1 already registered: $Sha1"; return }
  Write-Info "Adding SHA-1 to $AppId"
  $r = Invoke-Fb -Arguments @('apps:android:sha:create', $AppId, $Sha1, '--project', $ProjectId, '--non-interactive')
  if ($r.Code -ne 0) { Fail-Fgs 'Failed to add SHA-1' }
  Write-Ok "Added SHA-1: $Sha1"
}

function Download-FbConfig {
  param([string]$ProjectId, [string]$AppId, [string]$Platform)
  $sub = switch ($Platform) { 'ANDROID' { 'android' } 'IOS' { 'ios' } default { 'web' } }
  $file = switch ($Platform) {
    'ANDROID' { 'google-services.json' }
    'IOS' { 'GoogleService-Info.plist' }
    default { 'firebase-web-config.json' }
  }
  $dir = Join-Path $FGS.OutputDir $sub
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $out = Join-Path $dir $file
  Write-Header "Download $sub config"
  $r = Invoke-Fb -Arguments @('apps:sdkconfig', $Platform, $AppId, '--project', $ProjectId, '--out', $out, '--non-interactive') -Quiet
  if ($r.Code -ne 0) { Fail-Fgs "Failed to download $file" }
  Write-Ok "Saved: $out"
}

function Invoke-DownloadAllConfigs {
  param([string]$ProjectId)
  if (-not (Test-Path $FGS.OutputDir)) { New-Item -ItemType Directory -Path $FGS.OutputDir -Force | Out-Null }
  $p = $ProjectId
  if ($FGS.DoAndroid -eq '1' -and $FGS.AndroidPackage) {
    $id = Find-FbAppId $p 'ANDROID' 'packageName' $FGS.AndroidPackage
    if ($id) { Download-FbConfig $p $id 'ANDROID' } else { Write-Warn 'Android app not found; skipping.' }
  }
  if ($FGS.DoIos -eq '1' -and $FGS.IosBundleId) {
    $id = Find-FbAppId $p 'IOS' 'bundleId' $FGS.IosBundleId
    if ($id) { Download-FbConfig $p $id 'IOS' } else { Write-Warn 'iOS app not found; skipping.' }
  }
  if ($FGS.DoWeb -eq '1' -and $FGS.WebAppName) {
    $id = Find-FbAppId $p 'WEB' 'displayName' $FGS.WebAppName
    if ($id) { Download-FbConfig $p $id 'WEB' } else { Write-Warn 'Web app not found; skipping.' }
  }
}

function Get-FbRedirectUris {
  $uris = New-Object 'System.Collections.Generic.List[string]'
  [void]$uris.Add("https://$($FGS.ProjectId).firebaseapp.com/__/auth/handler")
  if ($FGS.RedirectUris) {
    foreach ($u in ($FGS.RedirectUris -split ',')) {
      $u = $u.Trim()
      if ($u) { [void]$uris.Add($u) }
    }
  }
  if ($FGS.SupabaseRef) {
    [void]$uris.Add("https://$($FGS.SupabaseRef).supabase.co/auth/v1/callback")
  }
  return ,$uris.ToArray()
}

function Get-FbSupportEmail {
  if ($FGS.SupportEmail) { return $FGS.SupportEmail }
  if (Get-Command gcloud -ErrorAction SilentlyContinue) {
    $acct = (& gcloud config get-value account 2>$null | Out-String).Trim()
    if ($acct -and $acct -ne '(unset)' -and $acct -match '@') { return $acct }
  }
  if (-not $FGS.NonInteractive) {
    Write-Info 'Firebase needs a support email for the OAuth consent screen.'
    $FGS.SupportEmail = Read-FgsPrompt 'Support email for OAuth brand' ''
  }
  return $FGS.SupportEmail
}

function Enable-GoogleAuth {
  param([string]$ProjectId, [string]$ClientId = '', [string]$ClientSecret = '')
  if ($ProjectId) { $FGS.ProjectId = $ProjectId }
  if (-not $FGS.ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  Write-Header 'Enable Google Sign-In provider'
  $restBody = ''

  # Strategy 1: firebase deploy --only auth (firebase-tools >= 15.6.0)
  $ver = Get-FbVersion
  if ($ver -and (Test-FbVersionGe $ver '15.6.0')) {
    $email = Get-FbSupportEmail
    if ($email) {
      $uris = @(Get-FbRedirectUris)
      $brand = if ($FGS.BrandName) { $FGS.BrandName } elseif ($FGS.DisplayName) { $FGS.DisplayName } else { $FGS.ProjectId }
      $cfg = [ordered]@{
        auth = @{ providers = @{ googleSignIn = [ordered]@{
          oAuthBrandDisplayName = $brand
          supportEmail = $email
          authorizedRedirectUris = $uris
        } } }
      }
      $tmp = Join-Path ([IO.Path]::GetTempPath()) ("fgs-auth-" + [Guid]::NewGuid().ToString('N'))
      New-Item -ItemType Directory -Path $tmp -Force | Out-Null
      try {
        $jsonPath = Join-Path $tmp 'firebase.json'
        [IO.File]::WriteAllText($jsonPath, ($cfg | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
        Write-Info "Using firebase-tools $ver : provisioning Google provider + auto-created Web OAuth client..."
        Write-Info "Redirect URIs: $($uris -join ' ')"
        $old = Get-Location
        try {
          Set-Location $tmp
          $r = Invoke-Fb -Arguments @('deploy', '--only', 'auth', '--project', $FGS.ProjectId)
        } finally { Set-Location $old }
        if ($r.Code -eq 0) {
          Write-Ok 'Google Sign-In enabled via Firebase CLI provisioning.'
          Save-FgsAuthJson $ClientId $ClientSecret
          return $true
        }
        Write-Err 'firebase deploy --only auth failed; falling back to Identity Toolkit Admin API...'
      } finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
    } else {
      Write-Warn 'No support email available; skipping CLI provisioning.'
    }
  }

  # Strategy 2: Identity Toolkit Admin API
  $token = Get-FgsAccessToken
  if (-not $token) {
    Write-Err 'Could not obtain an access token for the Identity Toolkit Admin API.'
    Write-Info 'Provide ACCESS_TOKEN, gcloud auth login, or GOOGLE_APPLICATION_CREDENTIALS(_JSON).'
    Write-Info 'For fully automatic Google Sign-In, upgrade to firebase-tools >= 15.6.0.'
    return $false
  }
  Write-Ok 'Got access token'
  $base = "https://identitytoolkit.googleapis.com/admin/v2/projects/$($FGS.ProjectId)/defaultSupportedIdpConfigs/google.com"
  $hdrs = @{ Authorization = "Bearer $token" }
  if ($ClientId -and $ClientSecret) {
    $payload = @{ name = "projects/$($FGS.ProjectId)/defaultSupportedIdpConfigs/google.com"; enabled = $true; clientId = $ClientId; clientSecret = $ClientSecret } | ConvertTo-Json -Compress
    $mask = 'enabled,clientId,clientSecret'
  } else {
    Write-Warn 'No Web OAuth client supplied; asking Firebase to create/use its default client.'
    $payload = @{ name = "projects/$($FGS.ProjectId)/defaultSupportedIdpConfigs/google.com"; enabled = $true } | ConvertTo-Json -Compress
    $mask = 'enabled'
  }
  $r = Invoke-FgsRest -Method PATCH -Uri "$base`?updateMask=$mask" -Headers $hdrs -Body $payload
  if ($r.Status -eq 404) {
    $r = Invoke-FgsRest -Method POST -Uri "https://identitytoolkit.googleapis.com/admin/v2/projects/$($FGS.ProjectId)/defaultSupportedIdpConfigs?idpId=google.com" -Headers $hdrs -Body $payload
  }
  if ($r.Status -eq 200 -or $r.Status -eq 201) {
    Write-Ok 'Google Sign-In provider enabled (updated via Admin API).'
    $restBody = $r.Body
    $cid = $ClientId; $csec = $ClientSecret
    if (-not $cid) {
      try { $cid = (($restBody | ConvertFrom-Json).clientId) } catch { }
    }
    if (-not $cid) { $cid = Get-FgsWebClientFromFile }
    if (-not $csec) {
      try { $csec = (($restBody | ConvertFrom-Json).clientSecret) } catch { }
    }
    Save-FgsAuthJson $cid $csec
    return $true
  }
  Write-Err "Failed to enable Google provider (HTTP $($r.Status))."
  Write-Host $r.Body
  Write-Warn 'Upgrade firebase-tools to >= 15.6.0 and re-run for automatic OAuth client creation.'
  return $false
}

# Native Windows PowerShell entrypoint for firebase-google-signin-bootstrap.
# Runs on Windows PowerShell 5.1 and PowerShell 7 (pwsh).

[CmdletBinding(PositionalBinding = $false)]
param(
  [Parameter(Position = 0)]
  [string]$Command,

  [string]$Project,
  [string]$Name,
  [string]$AndroidPackage,
  [string]$AndroidSha1,
  [string]$IosBundleId,
  [string]$WebName,
  [string]$OutputDir,
  [string]$Config,
  [string]$SupportEmail,
  [string]$RedirectUris,
  [string]$SupabaseRef,
  [string]$GithubRepo,
  [string]$AccessToken,
  [string]$SupabaseAccessToken,
  [string]$ClientId,
  [string]$ClientSecret,
  [switch]$ExistingProject,
  [switch]$NewProject,
  [switch]$EnableGoogleAuth,
  [switch]$SkipGoogleAuth,
  [switch]$SkipDownstream,
  [switch]$NonInteractive,
  [switch]$Help
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'lib.ps1')
. (Join-Path $PSScriptRoot 'firebase.ps1')
. (Join-Path $PSScriptRoot 'downstream.ps1')
. (Join-Path $PSScriptRoot 'core.ps1')

function Show-FgsUsage {
  Write-Host @'
Firebase Google Sign-In Bootstrap (native Windows PowerShell)

Usage:
  .\windows\fgs.ps1                 Launch interactive TUI (default)
  .\windows\fgs.ps1 setup [options] Run non-interactive / CLI setup

Options:
  --Project ID              Firebase project ID (existing or new)
  --Name NAME               Display name (default: project ID)
  --AndroidPackage NAME     Android package name (e.g. com.example.app)
  --AndroidSha1 SHA1        Android SHA-1 fingerprint (AA:BB:...:FF)
  --IosBundleId ID          iOS bundle ID
  --WebName NAME            Web app display name
  --OutputDir DIR           Output dir for config files (default: .\output)
  --Config FILE             Load/save env config file (default: .\config\.env)
  --ExistingProject         Treat --Project as an existing Firebase project
  --NewProject              Create the Firebase project if it does not exist
  --EnableGoogleAuth        Enable Google Sign-In provider (default)
  --SkipGoogleAuth          Skip enabling Google Sign-In provider
  --SupportEmail EMAIL      Support email for the OAuth consent screen
  --RedirectUris CSV        Extra authorized redirect URIs (comma-separated)
  --SupabaseRef REF         Supabase project ref to enable Google on
  --GithubRepo OWNER/REPO   GitHub repo where GOOGLE_WEB_CLIENT_ID should be set
  --SkipDownstream          Do not configure Supabase / GitHub secret
  --NonInteractive          Do not prompt; fail on missing required inputs
  --Help                    Show this help

Examples:
  .\windows\fgs.ps1
  .\windows\fgs.ps1 setup --NewProject --Project my-app-12345 --Name "My App" --SupportEmail dev@myapp.com --AndroidPackage com.example.app
  .\windows\fgs.ps1 setup --ExistingProject --Project hackmate-ab2e8 --SupabaseRef qpyhxhqzpgrxecmxowsk --GithubRepo Dark-Niket/hackmate
'@
}

function Apply-CommonArgs {
  if ($Config) { $FGS.ConfigFile = $Config; Load-FgsConfig $Config }
  if ($OutputDir) { $FGS.OutputDir = $OutputDir }
  if ($Project) { $FGS.ProjectId = $Project }
  if ($Name) { $FGS.DisplayName = $Name }
  if ($AndroidPackage) { $FGS.AndroidPackage = $AndroidPackage }
  if ($AndroidSha1) { $FGS.AndroidSha1 = $AndroidSha1 }
  if ($IosBundleId) { $FGS.IosBundleId = $IosBundleId }
  if ($WebName) { $FGS.WebAppName = $WebName }
  if ($SupportEmail) { $FGS.SupportEmail = $SupportEmail }
  if ($RedirectUris) { $FGS.RedirectUris = $RedirectUris }
  if ($SupabaseRef) { $FGS.SupabaseRef = $SupabaseRef }
  if ($GithubRepo) { $FGS.GhRepo = $GithubRepo }
  if ($AccessToken) { $env:ACCESS_TOKEN = $AccessToken }
  if ($SupabaseAccessToken) { $env:SUPABASE_ACCESS_TOKEN = $SupabaseAccessToken }
  if ($ClientId) { $FGS.ClientId = $ClientId }
  if ($ClientSecret) { $FGS.ClientSecret = $ClientSecret }
  if ($ExistingProject) { $FGS.ProjectMode = 'existing' }
  if ($NewProject) { $FGS.ProjectMode = 'create' }
  if ($SkipGoogleAuth) { $FGS.DoEnableGoogleAuth = '0' }
  if ($EnableGoogleAuth) { $FGS.DoEnableGoogleAuth = '1' }
  if ($SkipDownstream) { $FGS.DoDownstream = '0' }
  if ($NonInteractive) { $FGS.NonInteractive = $true }
}

function Ensure-ConfigFromPrompts {
  if ($FGS.NonInteractive) { return }
  if (-not $FGS.DisplayName) { $FGS.DisplayName = Read-FgsPrompt 'Display name (e.g. My App)' 'My App' }
  if (-not $FGS.ProjectMode -and -not $FGS.ProjectId) {
    $choice = Read-FgsChoice 'Do you want to use an existing Firebase project or create a new one?' @(
      'Create a NEW Firebase project (I do not have a project ID yet)',
      'Use an EXISTING Firebase project (I already have a project ID)'
    )
    if ($choice -like 'Use an EXISTING*') { $FGS.ProjectMode = 'existing' } else { $FGS.ProjectMode = 'create' }
  }
  if (-not $FGS.ProjectId) {
    if ($FGS.ProjectMode -eq 'existing') {
      Write-Info 'Enter the existing Firebase project ID (Firebase Console > Project settings > Project ID).'
      $FGS.ProjectId = Read-FgsPrompt 'Existing Firebase project ID' ''
    } else {
      $suggested = New-FgsProjectIdSuggestion $FGS.DisplayName
      Write-Info 'No project ID? I can generate one and create the Firebase project for you.'
      $FGS.ProjectId = Read-FgsPrompt 'Firebase project ID (globally unique; edit or accept suggestion)' $suggested
    }
  }
  if (-not $FGS.ProjectMode -and $FGS.ProjectId) {
    $FGS.ProjectMode = if (Read-FgsConfirm "Is '$($FGS.ProjectId)' an existing Firebase project you want to integrate?" 'n') { 'existing' } else { 'create' }
  }
  if (-not $FGS.AndroidPackage -and -not $FGS.IosBundleId -and -not $FGS.WebAppName) {
    Write-Info 'Select at least one platform.'
    $FGS.AndroidPackage = Read-FgsPrompt 'Android package name (blank to skip)' ''
    $FGS.IosBundleId = Read-FgsPrompt 'iOS bundle ID (blank to skip)' ''
    $FGS.WebAppName = Read-FgsPrompt 'Web app name (blank to skip)' "$($FGS.DisplayName) Web"
  }
  if ($FGS.DoEnableGoogleAuth -eq '1' -and -not $FGS.SupportEmail) {
    Write-Info 'Modern firebase-tools creates the OAuth brand automatically; it needs a support email.'
    $FGS.SupportEmail = Read-FgsPrompt 'Support email for OAuth consent screen (blank = auto-detect from gcloud)' ''
  }
}

function Edit-Config {
  Write-Banner
  Write-Host 'Configure settings' -ForegroundColor White
  Write-Hr
  $choice = Read-FgsChoice 'Do you want to use an existing Firebase project or create a new one?' @(
    'Create a NEW Firebase project',
    'Use an EXISTING Firebase project',
    'Decide later / auto'
  )
  if ($choice -like 'Create*') { $FGS.ProjectMode = 'create' }
  elseif ($choice -like 'Use an EXISTING*') { $FGS.ProjectMode = 'existing' }
  else { $FGS.ProjectMode = '' }

  $FGS.DisplayName = Read-FgsPrompt 'Display name' $(if ($FGS.DisplayName) { $FGS.DisplayName } else { 'My App' })
  $pidDefault = if ($FGS.ProjectId) { $FGS.ProjectId } elseif ($FGS.ProjectMode -eq 'existing') { '' } else { New-FgsProjectIdSuggestion $FGS.DisplayName }
  $FGS.ProjectId = Read-FgsPrompt 'Firebase project ID' $pidDefault
  $FGS.AndroidPackage = Read-FgsPrompt 'Android package name (blank to skip)' $FGS.AndroidPackage
  $FGS.AndroidSha1 = Normalize-FgsSha1 (Read-FgsPrompt 'Android SHA-1 (blank to skip)' $FGS.AndroidSha1)
  if ($FGS.AndroidSha1 -and -not (Test-FgsSha1 $FGS.AndroidSha1)) { Write-Warn 'SHA-1 format looks wrong (expected AA:BB:...:FF). Saved anyway; fix before running.' }
  $FGS.IosBundleId = Read-FgsPrompt 'iOS bundle ID (blank to skip)' $FGS.IosBundleId
  $FGS.WebAppName = Read-FgsPrompt 'Web app name (blank to skip)' $(if ($FGS.WebAppName) { $FGS.WebAppName } elseif ($FGS.DisplayName) { "$($FGS.DisplayName) Web" } else { 'My Web App' })
  $FGS.OutputDir = Read-FgsPrompt 'Output directory' $FGS.OutputDir
  $FGS.SupportEmail = Read-FgsPrompt 'Support email for OAuth consent screen (blank = auto-detect)' $FGS.SupportEmail
  $FGS.RedirectUris = Read-FgsPrompt 'Extra redirect URIs (comma-separated, optional)' $FGS.RedirectUris
  $FGS.SupabaseRef = Read-FgsPrompt 'Supabase project ref (blank to skip)' $FGS.SupabaseRef
  $FGS.GhRepo = Read-FgsPrompt 'GitHub repo owner/repo for secret (blank to skip)' $FGS.GhRepo
  if (Read-FgsConfirm 'Save config now?' 'y') { Save-FgsConfig }
  Pause-Fgs
}

function Toggle-Targets {
  Write-Banner
  Write-Host 'Toggle targets' -ForegroundColor White
  $FGS.DoAndroid = if (Read-FgsConfirm 'Enable Android target?' $(if ($FGS.DoAndroid -eq '1') { 'y' } else { 'n' })) { '1' } else { '0' }
  $FGS.DoIos = if (Read-FgsConfirm 'Enable iOS target?' $(if ($FGS.DoIos -eq '1') { 'y' } else { 'n' })) { '1' } else { '0' }
  $FGS.DoWeb = if (Read-FgsConfirm 'Enable Web target?' $(if ($FGS.DoWeb -eq '1') { 'y' } else { 'n' })) { '1' } else { '0' }
  $FGS.DoEnableGoogleAuth = if (Read-FgsConfirm 'Attempt to enable Google Sign-In provider?' $(if ($FGS.DoEnableGoogleAuth -eq '1') { 'y' } else { 'n' })) { '1' } else { '0' }
  Pause-Fgs
}

function Check-Deps {
  Write-Banner
  Write-Header 'Dependency check'
  $ver = Get-FbVersion
  if ($ver) { Write-Ok "firebase-tools: $ver" } else { Write-Warn 'firebase-tools: not found (menu 3 or setup can install it automatically)' }
  foreach ($name in 'curl','gcloud','gh','node','python') {
    if (Get-Command $name -ErrorAction SilentlyContinue) { Write-Ok "${name}: found" }
  }
  Pause-Fgs
}

function Show-Plan {
  Write-Banner
  Write-Host 'Setup plan (what happens)' -ForegroundColor White
  Write-Hr
  Write-Host "`n1) Dependency check [AUTO]" -ForegroundColor White
  Write-Host '   - Detects firebase-tools (or offers to install the standalone Windows binary).'
  Write-Host "`n2) Firebase login [MANUAL]" -ForegroundColor White
  Write-Host "   - Runs 'firebase login' and opens your browser (unless already authenticated)."
  Write-Host "`n3) Project [AUTO after choice]" -ForegroundColor White
  Write-Host '   - Uses an existing project or creates a new one.'
  Write-Host "`n4) Register apps [AUTO]" -ForegroundColor White
  Write-Host '   - Android/iOS/Web apps created if missing.'
  Write-Host "`n5) Android SHA-1 [AUTO if provided]" -ForegroundColor White
  Write-Host '   - You supply the SHA-1 fingerprint.'
  Write-Host "`n6) Enable Google Sign-In provider [AUTO with firebase-tools >= 15.6.0]" -ForegroundColor White
  Write-Host "   - 'firebase deploy --only auth' creates the OAuth brand and Web client automatically."
  Write-Host '   - Registers redirect URIs including the Supabase callback when configured.'
  Write-Host "`n7) Download config files [AUTO]" -ForegroundColor White
  Write-Host "   - Saves google-services.json / GoogleService-Info.plist / firebase-web-config.json to output/."
  Write-Host "`n8) Supabase provider [AUTO if configured]" -ForegroundColor White
  Write-Host '   - PATCHes the Supabase Management API with the generated Web client.'
  Write-Host "`n9) GitHub Actions secret [AUTO if configured]" -ForegroundColor White
  Write-Host "   - 'gh secret set GOOGLE_WEB_CLIENT_ID --repo owner/repo'."
  Write-Host "`n10) App-side integration [MANUAL]" -ForegroundColor White
  Write-Host '   - Add Firebase/Auth SDKs, wire the sign-in flow, configure iOS URL scheme.'
  Pause-Fgs
}

function Run-SetupTui {
  Write-Banner
  Write-Host 'Running setup' -ForegroundColor White
  Write-Hr
  Ensure-ConfigFromPrompts
  if (-not $FGS.ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  if (-not $FGS.DisplayName) { $FGS.DisplayName = $FGS.ProjectId }
  if ($FGS.DoAndroid -eq '1' -and -not $FGS.AndroidPackage -and $FGS.DoIos -ne '1' -and $FGS.DoWeb -ne '1') { Fail-Fgs 'Missing required value: ANDROID_PACKAGE' }
  Invoke-FullSetup
  Save-FgsConfig
  Pause-Fgs
}

function Run-EnableOnly {
  Write-Banner
  Ensure-FirebaseLogin
  if (-not $FGS.ProjectId) { $FGS.ProjectId = Read-FgsPrompt 'Firebase project ID' '' }
  if (-not $FGS.ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  [void](Enable-GoogleAuth $FGS.ProjectId $FGS.ClientId $FGS.ClientSecret)
  Write-Ok 'Re-downloading config files with OAuth clients included...'
  Invoke-DownloadAllConfigs $FGS.ProjectId
  Invoke-DownstreamSetup -Interactive
}

function Run-AddShaOnly {
  Write-Banner
  Ensure-FirebaseLogin
  if (-not $FGS.ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  if (-not $FGS.AndroidPackage) { Fail-Fgs 'Missing required value: ANDROID_PACKAGE' }
  $sha = Normalize-FgsSha1 (Read-FgsPrompt 'SHA-1 fingerprint (AA:BB:...:FF)' $FGS.AndroidSha1)
  if (-not (Test-FgsSha1 $sha)) { Fail-Fgs 'Invalid SHA-1 format.' }
  $FGS.AndroidSha1 = $sha
  $appId = Find-FbAppId $FGS.ProjectId 'ANDROID' 'packageName' $FGS.AndroidPackage
  if (-not $appId) { Fail-Fgs "Could not find Android app for $($FGS.AndroidPackage) in $($FGS.ProjectId)" }
  Add-FbAndroidSha $FGS.ProjectId $appId $FGS.AndroidSha1
  Save-FgsConfig
  Pause-Fgs
}

function Run-DownloadOnly {
  Write-Banner
  Ensure-FirebaseLogin
  if (-not $FGS.ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  Invoke-DownloadAllConfigs $FGS.ProjectId
  Write-Ok 'Download step complete.'
  Pause-Fgs
}

function Show-Config {
  Write-Banner
  Write-Host 'Current configuration' -ForegroundColor White
  $rows = @(
    @('Project mode', $(if ($FGS.ProjectMode) { $FGS.ProjectMode } else { 'ask' })),
    @('Project ID', $FGS.ProjectId),
    @('Display name', $FGS.DisplayName),
    @('Android package', $FGS.AndroidPackage),
    @('Android SHA-1', $FGS.AndroidSha1),
    @('iOS bundle ID', $FGS.IosBundleId),
    @('Web app name', $FGS.WebAppName),
    @('Output dir', $FGS.OutputDir),
    @('Support email', $(if ($FGS.SupportEmail) { $FGS.SupportEmail } else { 'auto' })),
    @('Supabase ref', $FGS.SupabaseRef),
    @('GitHub repo', $FGS.GhRepo)
  )
  foreach ($r in $rows) {
    $val = if ($r[1]) { $r[1] } else { '(not set)' }
    $color = if ($r[1]) { [ConsoleColor]::Green } else { [ConsoleColor]::DarkGray }
    Write-Host ("  {0,-18} " -f ($r[0] + ':')) -NoNewline
    Write-Host $val -ForegroundColor $color
  }
  Write-Host "`nTargets" -ForegroundColor White
  $state = { param($v) if ($v -eq '1') { 'ON' } else { 'off' } }
  Write-Host "  Android: $(& $state $FGS.DoAndroid)   iOS: $(& $state $FGS.DoIos)   Web: $(& $state $FGS.DoWeb)   Enable Google Auth: $(& $state $FGS.DoEnableGoogleAuth)"
  Write-Host "Config file: $($FGS.ConfigFile)" -ForegroundColor DarkGray
  if (Get-FbVersion) { Write-Ok 'Firebase CLI installed' } else { Write-Warn 'Firebase CLI not installed (menu 3/setup can install it)' }
}

function Main-Menu {
  while ($true) {
    Show-Config
    Write-Host "`nMenu" -ForegroundColor White
    Write-Host '  1) Configure / edit settings'
    Write-Host '  2) Toggle targets (Android/iOS/Web/Auth)'
    Write-Host '  3) Check dependencies'
    Write-Host '  4) View setup plan (what is automatic vs manual)'
    Write-Host '  5) Run full setup'
    Write-Host '  6) Enable Google Sign-In only'
    Write-Host '  7) Add Android SHA-1 only'
    Write-Host '  8) Download config files only'
    Write-Host '  9) Save config'
    Write-Host ' 10) Configure downstream (Supabase provider + GitHub secret)'
    Write-Host '  0) Exit'
    $choice = (Read-Host "`n➜ Choose an option [0-10]").Trim()
    switch ($choice) {
      '1'  { Edit-Config }
      '2'  { Toggle-Targets }
      '3'  { Check-Deps }
      '4'  { Show-Plan }
      '5'  { try { Run-SetupTui } catch { Write-Err $_.Exception.Message; Pause-Fgs } }
      '6'  { try { Run-EnableOnly } catch { Write-Err $_.Exception.Message; Pause-Fgs } }
      '7'  { try { Run-AddShaOnly } catch { Write-Err $_.Exception.Message; Pause-Fgs } }
      '8'  { try { Run-DownloadOnly } catch { Write-Err $_.Exception.Message; Pause-Fgs } }
      '9'  { Save-FgsConfig; Pause-Fgs }
      '10' { try { Invoke-DownstreamSetup -Interactive } catch { Write-Err $_.Exception.Message; Pause-Fgs } }
      '0'  { Write-Host 'Bye.' -ForegroundColor DarkGray; return }
      default { Write-Warn "Invalid option: $choice" }
    }
  }
}

# Entry
Load-FgsConfig $FGS.ConfigFile
Apply-CommonArgs

if ($Help -or $Command -eq 'help' -or $Command -eq '--help' -or $Command -eq '-h') { Show-FgsUsage; exit 0 }

if ($Command -eq 'setup') {
  if (-not $FGS.ProjectId -or (-not $FGS.AndroidPackage -and -not $FGS.IosBundleId -and -not $FGS.WebAppName)) {
    Ensure-ConfigFromPrompts
  }
  if (-not $FGS.DisplayName) { $FGS.DisplayName = $FGS.ProjectId }
  if (-not $FGS.ProjectId) { Fail-Fgs 'Missing required value: PROJECT_ID' }
  if (-not $FGS.AndroidPackage -and -not $FGS.IosBundleId -and -not $FGS.WebAppName) {
    Fail-Fgs 'Specify at least one of --AndroidPackage, --IosBundleId, or --WebName'
  }
  Invoke-FullSetup
  Save-FgsConfig
  exit 0
}

Main-Menu

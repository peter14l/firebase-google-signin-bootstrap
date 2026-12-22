# Shared full-setup orchestration used by both the TUI and the CLI.

function Invoke-FullSetup {
  Ensure-FirebaseLogin
  Ensure-FirebaseProject $FGS.ProjectId $FGS.DisplayName $FGS.ProjectMode
  $pid = $FGS.ProjectId
  if (-not (Test-Path $FGS.OutputDir)) { New-Item -ItemType Directory -Path $FGS.OutputDir -Force | Out-Null }

  $aid = ''; $iid = ''; $wid = ''
  if ($FGS.DoAndroid -eq '1' -and $FGS.AndroidPackage) {
    $aid = Ensure-FbApp $pid 'ANDROID' "$($FGS.DisplayName) (Android)" 'packageName' $FGS.AndroidPackage @('--package-name', $FGS.AndroidPackage)
    Add-FbAndroidSha $pid $aid $FGS.AndroidSha1
  }
  if ($FGS.DoIos -eq '1' -and $FGS.IosBundleId) {
    $iid = Ensure-FbApp $pid 'IOS' "$($FGS.DisplayName) (iOS)" 'bundleId' $FGS.IosBundleId @('--bundle-id', $FGS.IosBundleId)
  }
  if ($FGS.DoWeb -eq '1' -and $FGS.WebAppName) {
    $wid = Ensure-FbApp $pid 'WEB' $FGS.WebAppName 'displayName' $FGS.WebAppName @()
  }

  # Enable Google FIRST: Firebase adds OAuth clients to the downloaded configs.
  if ($FGS.DoEnableGoogleAuth -eq '1') {
    if (-not (Enable-GoogleAuth $pid $FGS.ClientId $FGS.ClientSecret)) {
      Write-Warn 'Google auth enable step failed (see above).'
    }
  }

  if ($aid) { Download-FbConfig $pid $aid 'ANDROID' }
  if ($iid) { Download-FbConfig $pid $iid 'IOS' }
  if ($wid) { Download-FbConfig $pid $wid 'WEB' }

  if ($FGS.DoEnableGoogleAuth -eq '1' -and $FGS.DoDownstream -ne '0') {
    Invoke-DownstreamSetup
  }

  Write-Header 'Summary'
  Write-Host "  Project:     $($FGS.ProjectId)"
  if ($aid) { Write-Host "  Android:     $($FGS.AndroidPackage) ($aid)" }
  if ($iid) { Write-Host "  iOS:         $($FGS.IosBundleId) ($iid)" }
  if ($wid) { Write-Host "  Web:         $($FGS.WebAppName) ($wid)" }
  Write-Host "  Output dir:  $($FGS.OutputDir)"
  Write-Ok 'Bootstrap complete.'
}

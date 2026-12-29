param($Context)

$ResolvedFromApi = $false
$OfferedAtUnix = $null
if ($Context.LastState.Version) {
  $UpdateResponse = Invoke-WebRequest -Uri "https://vokeline.com/desktop-updates/v1/stable/windows/x86_64/$($Context.LastState.Version)" -SkipHttpErrorCheck
  if ($UpdateResponse.StatusCode -eq 200) {
    $Envelope = ($UpdateResponse.Content | ConvertFrom-Json).envelope
    if ($Envelope.version -and $Envelope.artifactUrl) {
      # Version
      $Context.CurrentState.Version = $Envelope.version

      # Installer
      $Context.CurrentState.Installer += [ordered]@{
        Architecture  = 'x64'
        InstallerType = 'nullsoft'
        InstallerUrl  = $Envelope.artifactUrl
      }
      $OfferedAtUnix = $Envelope.offeredAtUnix
      $ResolvedFromApi = $true
    }
  } elseif ($UpdateResponse.StatusCode -eq 204 -and ($UpdateResponse.Headers['x-vokeline-update-status'] -contains 'up_to_date') -and @($Context.LastState.Installer).Count -gt 0) {
    # Version
    $Context.CurrentState.Version = $Context.LastState.Version

    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      Architecture  = 'x64'
      InstallerType = 'nullsoft'
      InstallerUrl  = $Context.LastState.Installer[0].InstallerUrl
    }
    $ResolvedFromApi = $true
  }
}

if ($ResolvedFromApi) {
  $Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
  if ($Update.NeedsMetadata -and $OfferedAtUnix) {
    try {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [DateTimeOffset]::FromUnixTimeSeconds([long]$OfferedAtUnix).UtcDateTime
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  }
  Complete-DumplingsTaskUpdate -Context $Context -Update $Update
  return
}

# Fallback for initial bootstrap or manual_install_required responses.
$Object1 = Invoke-WebRequest -Uri 'https://vokeline.com/download' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri 'https://vokeline.com' $Object1.SelectNodes('//a[@download and contains(@download, "-windows-x86_64-setup.exe")]')[0].Attributes['href'].Value
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Auto'
  ReadVersion = {
    param($Path, $Installer)
    $Response = Get-WinGetWinINetResponseHeader -Uri $Installer.InstallerUrl -Method Head
    if ([string]$Response.Headers['Content-Disposition'] -notmatch 'filename="VokeLine-(\d+(?:\.\d+)+)-windows-x86_64-setup\.exe"') {
      throw 'The Windows installer version is absent from the Content-Disposition response header.'
    }
    $ContentDispositionVersion = $Matches[1]
    $ProductVersion = Read-ProductVersionFromExe -Path $Path
    if ($ProductVersion -ne $ContentDispositionVersion) {
      throw "Content-Disposition reports $ContentDispositionVersion but the installer reports ProductVersion $ProductVersion."
    }
    $ContentDispositionVersion
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

param($Context)

# x64
$Object1 = Invoke-RestMethod -Uri 'https://www.axantum.com/api/download?pid=ez-win-x64'
# arm64
$Object2 = Invoke-RestMethod -Uri 'https://www.axantum.com/api/download?pid=ez-win-arm64'

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $($Object1.version), arm64: $($Object2.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = Join-Uri 'https://www.axantum.com/' $Object1.path
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = Join-Uri 'https://www.axantum.com/' $Object2.path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSIX'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMSIX

  try {
    $Object3 = (Invoke-RestMethod -Uri 'https://www.axantum.com/atom/releases').Where({ $_.id.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object3) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object3[0].updated | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].content.'#cdata-section' | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

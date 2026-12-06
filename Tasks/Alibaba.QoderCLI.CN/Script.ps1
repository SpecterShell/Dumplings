param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://static.qoder.com.cn/qoder-cli-cn/channels/manifest.json'

# Version
$Context.CurrentState.Version = $Object1.latest

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq 'amd64' -and $_.url -notmatch 'legacy' }, 'First')[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq 'arm64' }, 'First')[0].url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  $Candidate = $Update.CandidateState
  try {
    # ReleaseTime
    $Candidate.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Locale = $Context.Config.Ice.Locale
  Register-DumplingsTaskIce -Context $Context -CurrentState $Candidate -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion    = $Candidate.Version
    SourceVersion     = $Candidate.Version
    PackageLocale     = $Locale
  } -Lookup @{}
  if ('ReleaseNotes' -cin $Context.IceSnapshot.MissingFields) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($Locale) for version $($Candidate.Version)"
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

param($Context)

# $Object1 = Invoke-RestMethod -Uri 'https://datalust.co/api/releases/latest'
$Prefix = 'https://datalust.co/download'
$Object1 = Invoke-WebRequest -Uri $Prefix
$Object2 = $Object1.Links.Where({ $_.outerHTML.Contains('Windows 64-bit') }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Get-RedirectedUrl1st -Uri (Join-Uri $Prefix $Object2.href) -Method Get
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = $Object1.Links.Where({ try { $_.outerHTML.Contains('Released') } catch {} }, 'First')[0]
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match($Object3.outerHTML, 'Released (\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
      'MM/dd/yyyy',
      $null
    ).ToString('yyyy-MM-dd')

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object3.href
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

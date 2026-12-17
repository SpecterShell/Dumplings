param($Context)

$Prefix = 'https://www.cypherix.com/cryptainer-pe-download-center.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'cryptainerpe(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # PackageName (en-US)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'PackageName'
    Value  = "Cryptainer PE $($Context.CurrentState.Version.Split('.')[0])"
  }
}

$SubmissionOptions = [ordered]@{}
if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
  $SubmissionOptions['WinGetNewPackageIdentifier'] = $Context.Config.WinGetIdentifier -replace '\d{2}$', $Context.CurrentState.Version.Split('.')[0]
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState -SubmissionOptions $SubmissionOptions

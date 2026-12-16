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
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    $SubmissionOptions = [ordered]@{}
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      $SubmissionOptions['WinGetNewPackageIdentifier'] = $Context.Config.WinGetIdentifier -replace '\d{2}$', $Context.CurrentState.Version.Split('.')[0]
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'PackageName'
        Value  = { $_ -replace '\d{2}$', $Context.CurrentState.Version.Split('.')[0] }
      }
    }
    Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
  }
}

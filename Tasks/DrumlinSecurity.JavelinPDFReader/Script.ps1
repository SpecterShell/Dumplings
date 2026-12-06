param($Context)

$Prefix = 'https://www.drumlinsecurity.com/javelindownloads.php'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and -not $_.href.Contains('pro') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value
$MatchesPackageMajor = $Context.CurrentState.Version.Split('.')[0] -eq $Context.Config.WinGetIdentifier.Split('.')[2]

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    if ($MatchesPackageMajor) {
      $null = Register-DumplingsTaskIce -Context $Context -Target @{
        PackageIdentifier = $Context.Config.WinGetIdentifier
        PackageVersion    = $Context.CurrentState.Version
        SourceVersion     = $Context.CurrentState.Version
        PackageLocale     = $Context.Config.Ice.Locale
      } -Lookup @{}
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    if (-not $MatchesPackageMajor) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
}

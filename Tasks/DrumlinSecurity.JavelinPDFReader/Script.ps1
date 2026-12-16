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
if ($TaskUpdate.NeedsMetadata) {
  if ($MatchesPackageMajor) {
    $null = Register-DumplingsTaskIce -Context $Context -Target @{
      PackageIdentifier = $Context.Config.WinGetIdentifier
      PackageVersion    = $TaskUpdate.CandidateState.Version
      SourceVersion     = $TaskUpdate.CandidateState.Version
      PackageLocale     = $Context.Config.Ice.Locale
    } -Lookup @{}
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SkipSubmit:(-not $MatchesPackageMajor)
if ($TaskUpdate.ShouldSubmit -and -not $MatchesPackageMajor) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
}

param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://asio4all.org/category/version-history/feed/atom/').Where({ $_.title.'#cdata-section' -match 'Version \d+(?:\.\d+)+' -and $_.title.'#cdata-section' -notmatch 'alpha|beta|rc' })[0]
# PackageUrl
$Context.CurrentState.Locale += [ordered]@{
  Key   = 'PackageUrl'
  Value = $Prefix = $Object1.link.Where({ $_.rel -eq 'alternate' }, 'First')[0].href
}

$Object2 = $Object1.content.'#cdata-section' | ConvertFrom-Html
$Prefix = Join-Uri $Prefix $Object2.SelectSingleNode('//a[contains(@class, "wp-block-button__link")]').Attributes['href'].Value
$Object3 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://asio4all.org/' $Object3.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.NSIS'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromNsis
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

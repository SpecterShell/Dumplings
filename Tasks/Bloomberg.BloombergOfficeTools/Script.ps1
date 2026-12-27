param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://professional.bloomberg.com/support/customer-support/software-updates/'
  Read-PlaywrightLocator -Page $Page -Selector html
} | ConvertFrom-Html

$OfficeToolsRow = $Object1.SelectSingleNode("//table[contains(@class, 'globalfeeds-downloads-table')]//tr[./td[contains(@class, 'name') and contains(., 'Bloomberg Office Tools')]]")
if (-not $OfficeToolsRow) {
  throw 'Bloomberg Office Tools entry not found on the software updates page.'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $OfficeToolsRow.SelectSingleNode('.//a[contains(@href, "software/trv/bxla") and not(contains(@href, "viper"))]').GetAttributeValue('href', '')
}

# Version (bxla filename encodes the first two version segments as one pair, e.g. bxla91_7_52 = 9.1.7.52)
$VersionMatch = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'bxla(\d)(\d)_(\d+)_(\d+)')
if ($VersionMatch.Success) {
  $Context.CurrentState.Version = "$($VersionMatch.Groups[1].Value).$($VersionMatch.Groups[2].Value).$($VersionMatch.Groups[3].Value).$($VersionMatch.Groups[4].Value)"
} else {
  $Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
      $OfficeToolsRow.SelectSingleNode('./td[contains(@class, "date")]').InnerText.Trim(),
      'MMM d, yyyy',
      (Get-Culture -Name 'en-US')
    ).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

param($Context)

$DownloadPage = Invoke-WebRequest -Uri 'https://krita.org/en/download/'
$DownloadDocument = $DownloadPage.Content | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $DownloadDocument.SelectSingleNode('//div[@id="windows-download"]//a').Attributes['href'].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$Candidate = $TaskUpdate.CandidateState
if ($TaskUpdate.NeedsMetadata) {
  $DateText = [regex]::Match($DownloadPage.Content, 'Released on:\s*[a-zA-Z]+,\s*(\d{1,2}\s+[a-zA-Z]+\s+\d{4})').Groups[1].Value
  $Date = [datetime]::MinValue
  if ([datetime]::TryParseExact($DateText, 'd MMMM yyyy', [cultureinfo]::InvariantCulture, 'None', [ref]$Date)) {
    $Candidate.ReleaseTime = $Date.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
  }

  $Url = $Candidate.Installer[0].InstallerUrl
  $Context.InstallerFiles[$Url] = $InstallerFile = Get-TempFile -Uri $Url
  $Candidate.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  # Keep the existing URL precedence: English history and exact links are unscoped,
  # while Chinese history is scoped and a Chinese exact link is again unscoped.
  foreach ($Locale in $Context.Config.Ice.Locales) {
    $Candidate.Locale += if ($Locale -ceq 'en-US') {
      [ordered]@{ Key = 'ReleaseNotesUrl'; Value = 'https://krita.org/en/release-history/' }
    } else {
      [ordered]@{ Locale = 'zh-CN'; Key = 'ReleaseNotesUrl'; Value = 'https://krita.org/zh-cn/release-history/' }
    }

    $Item = $null
    try {
      $Item = & "$PSScriptRoot/Read-ReleaseItem.ps1" -Version $Candidate.Version -Locale $Locale
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
    $null = Register-DumplingsTaskIce -Context $Context -CurrentState $Candidate -Target @{
      PackageIdentifier = $Context.Config.WinGetIdentifier
      PackageVersion    = $Candidate.RealVersion
      SourceVersion     = $Candidate.Version
      PackageLocale     = $Locale
    } -Lookup @{} -Response @{ Item = $Item }
    $Link = (${Item}?['link'])?.InnerText
    if ($Link) { $Candidate.Locale += [ordered]@{ Key = 'ReleaseNotesUrl'; Value = $Link } }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Candidate

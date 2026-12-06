param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.literatureandlatte.com/updates/win-scrivener/updates-v3.xml' | Read-ResponseContent | ConvertFrom-xml

# Version
$Context.CurrentState.Version = $Object1.installerInformation.release[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://www.literatureandlatte.com/downloads/win-legacy/Scrivener-$($Context.CurrentState.Version.Replace('.', ''))-installer.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Object1.installerInformation.release[0].delivery.changelog | ConvertTo-Https
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object2.SelectSingleNode('//*[@class="date"]').InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectNodes('//header/following-sibling::node()') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

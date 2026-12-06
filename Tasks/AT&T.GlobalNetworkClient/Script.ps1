param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.corp.att.com/agnc/windows/'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('agnc_') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = $Object1.Content | ConvertFrom-Html

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object2.SelectSingleNode("//p[contains(., 'Released')]").InnerText, '([a-zA-Z]+\W+\d{1,2},\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectNodes('//ul[preceding-sibling::p[contains(., "Enhancements in recent releases")]][1]/li') | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.Links.Where({ try { $_.href.Contains('versionhistory') } catch {} }, 'First')[0].href
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

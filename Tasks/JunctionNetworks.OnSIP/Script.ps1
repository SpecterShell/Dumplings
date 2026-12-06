param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.onsip.com/app/download'
$Object2 = $Object1.Links.Where({ try { $_.OuterHtml.Contains('OnSIP for Windows v') } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.OuterHtml, 'v(\d+(?:\.\d+)+)').Groups[1].Value

$Object3 = Invoke-WebRequest -Uri $Object2.href | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = [regex]::Match($Object3.SelectSingleNode('//meta[@http-equiv="refresh"]').Attributes['content'].Value, 'url=(.+)').Groups[1].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://www.onsip.com/app/release-notes/all'
    }

    $ReleaseNotesUrl = "https://www.onsip.com/app/release-notes/version-$($Context.CurrentState.Version)-desktop"
    $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object4.SelectSingleNode('//div[contains(@class, "post-body")]') | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

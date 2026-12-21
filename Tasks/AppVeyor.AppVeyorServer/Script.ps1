param($Context)

$InstallerUrl = Get-RedirectedUrl -Uri 'https://www.appveyor.com/downloads/appveyor/appveyor-server.msi' | ConvertTo-UnescapedUri

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'appveyor-server-([\d.]+)-win-x64\.msi').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US) fallback
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.appveyor.com/releases/'
    }

    $ReleaseNotesUrl = "https://www.appveyor.com/releases/$($Update.CandidateState.Version)/"
    $ReleaseNotesDocument = (Invoke-WebRequest -Uri $ReleaseNotesUrl).Content | ConvertFrom-Html

    # ReleaseTime
    $PublishedTime = $ReleaseNotesDocument.SelectSingleNode('//meta[@property="article:published_time"]')
    if ($PublishedTime) {
      $Update.CandidateState.ReleaseTime = $PublishedTime.Attributes['content'].Value | Get-Date -AsUTC
    }

    $ReleaseNotesNode = $ReleaseNotesDocument.SelectSingleNode('//div[@class="post-content"]')
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

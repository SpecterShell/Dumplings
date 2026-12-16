param($Context)

$ExportJetBrainsApps = Get-DumplingsTaskExport -From '#JetBrains' -Key 'JetBrainsApps'

$Object1 = $ExportJetBrainsApps.RD.release

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture           = 'x64'
  InstallerUrl           = $Object1.downloads.windows.link
  ProductCode            = "JetBrains Rider $($Object1.version)"
  AppsAndFeaturesEntries = @(
    [ordered]@{
      DisplayVersion = $Object1.build
    }
  )
}
$Context.CurrentState.Installer += $InstallerARM64 = [ordered]@{
  Architecture           = 'arm64'
  InstallerUrl           = $Object1.downloads.windowsARM64.link
  ProductCode            = "JetBrains Rider $($Object1.version)"
  AppsAndFeaturesEntries = @(
    [ordered]@{
      DisplayVersion = $Object1.build
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.date | Get-Date -Format 'yyyy-MM-dd'

    if ($Object1.whatsnew) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object1.whatsnew | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    if ($Object1.notesLink) {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object1.notesLink
      }
    } else {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = 'https://www.jetbrains.com/rider/whatsnew/'
      }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = 'https://www.jetbrains.com/zh-cn/rider/whatsnew/'
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # InstallerSha256
  $InstallerX64['InstallerSha256'] = (Invoke-RestMethod -Uri $Object1.downloads.windows.checksumLink).Split()[0].ToUpper()
  $InstallerARM64['InstallerSha256'] = (Invoke-RestMethod -Uri $Object1.downloads.windowsARM64.checksumLink).Split()[0].ToUpper()
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

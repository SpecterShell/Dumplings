param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.helpandmanual.com/download/helpxplain-setup.xml'

# Version
$Context.CurrentState.Version = $Object1.XML_DIZ_INFO.Program_Info.Program_Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = "https://www.helpandmanual.com/download/helpxplain-setup-v$($Context.CurrentState.Version.Replace('.', '')).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = Get-Date -Year $Object1.XML_DIZ_INFO.Program_Info.Program_Release_Year `
      -Month $Object1.XML_DIZ_INFO.Program_Info.Program_Release_Month `
      -Day $Object1.XML_DIZ_INFO.Program_Info.Program_Release_Day `
      -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.helpandmanual.com/news/'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://www.helpandmanual.com/news/feed/'

    $ReleaseNotesObject = $Object2.Where({ $_.title.Contains('HelpXplain') -and $_.title.Contains($Context.CurrentState.Version) }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].encoded.'#cdata-section' | ConvertFrom-Html | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesObject[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

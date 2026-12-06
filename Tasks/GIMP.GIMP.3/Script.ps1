param($Context)

$Object1 = ((Invoke-WebRequest -Uri 'https://www.gimp.org/gimp_versions.json').Content | ConvertFrom-Json -AsHashtable).STABLE.Where({ $_.version.StartsWith('3.') }, 'First')[0]

# Version
$Context.CurrentState.Version = "$($Object1.version).$($Object1.windows[0].Contains('revision') ? $Object1.windows[0].revision : '0')"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri "https://download.gimp.org/gimp/v$($Context.CurrentState.Version.Split('.')[0..1] -join '.')/windows/" $Object1.windows[0].filename
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesUrl = "https://www.gimp.org/release-notes/gimp-$($Context.CurrentState.Version.Split('.')[0..1] -join '.').html"
    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }

    # Remove header links
    $Object2.SelectNodes('//a[@class="headerlink"]').ForEach({ $_.Remove() })
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectSingleNode('//section[@class="page_content"]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.windows[0].date | Get-Date -Format 'yyyy-MM-dd'

    if ($Object1.windows[0].Contains('comment')) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object1.windows[0].comment | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

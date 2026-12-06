param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dwspectrum.digital-watchdog.com/api/utils/downloads'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Object1.releaseUrl $Object1.installers.Where({ $_.platform -eq 'windows_x64' -and $_.appType -eq 'client' -and $_.beta -eq $false }, 'First')[0].path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.date | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Object1.releaseNotes
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # Replace all Wingdings characters with their Unicode equivalents
    $Object2.SelectNodes('//span[contains(@style, "font-family:Wingdings")]').ForEach({ if ($_.InnerText -match 'l|o') { $_.InnerHtml = '<span>-</span>' } })
    # Remove o:p nodes
    $Object2.SelectNodes('//*[local-name() = "o:p"]').ForEach({ $_.Remove() })
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h1[contains(., 'DW Spectrum Release note for $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.InnerText -notmatch 'DW Spectrum Release note for '; $Node = $Node.NextSibling) {
        # Skip nodes that contain 'Password:' in their text
        if (-not $Node.InnerText.Contains('Password:')) {
          $Node
        }
      }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

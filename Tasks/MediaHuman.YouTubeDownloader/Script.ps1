param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.mediahuman.com/youtube-downloader/changelog.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h4[contains(text(), 'Version $($State.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h4'; $Node = $Node.NextSibling) {
        if ($Node.InnerText -match '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})') {
          # ReleaseTime
          $State.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } else {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://www.mediahuman.com/files/YouTubeDownloader.exe'
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://www.mediahuman.com/files/YouTubeDownloader-x64.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  LegacyBaseline        = @(
    @{
      Architecture = 'x86'
      Validator    = 'LastModified'
      Values       = @($Context.LastState['LastModified'])
    }
    @{
      Architecture = 'x64'
      Validator    = 'LastModified'
      Values       = @($Context.LastState['LastModifiedX64'])
    }
  )
  ReadVersion           = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

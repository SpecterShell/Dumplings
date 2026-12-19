param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://dl.draftable.com/clean/releases.win.json').Assets | Where-Object -FilterScript { $_.Type -eq 'Full' } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Version -replace '-build\.\d+$'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  Scope         = 'user'
  InstallerUrl  = "https://dl.draftable.com/clean/DraftableCleanSetup-$($Object1.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  Scope         = 'machine'
  InstallerUrl  = "https://dl.draftable.com/clean/DraftableCleanSystem-$($Context.CurrentState.Version).msi"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    $ReleaseNotesUrl = 'https://help.draftable.com/hc/en-us/Draftable-Clean-articles/Release-logs-and-notes/Release-Log-Draftable-Clean'
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }

    $AnchorId = $Update.CandidateState.Version -replace '\.', '-'
    $ReleaseNotesNode = (Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html).SelectSingleNode("//*[@id='$AnchorId']")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $DateNode = $ReleaseNotesNode.SelectSingleNode('.//*[@data-component-part="update-description"]')
      if ($DateNode) {
        $Update.CandidateState.ReleaseTime = [datetime]::Parse($DateNode.InnerText.Trim(), [cultureinfo]::InvariantCulture).ToString('yyyy-MM-dd')
      }

      # ReleaseNotes (en-US)
      $ContentNode = $ReleaseNotesNode.SelectSingleNode('.//*[@data-component-part="update-content"]')
      if ($ContentNode) {
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ContentNode | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "$ReleaseNotesUrl#$AnchorId"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

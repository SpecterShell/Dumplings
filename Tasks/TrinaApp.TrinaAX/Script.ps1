param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') } -Label 'Windows x64 electron-builder installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  ProductCode   = 'b2508caf-5672-5fce-b5f7-473fb0734a11'
  InstallerUrl  = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $Hangul = '\p{IsHangulSyllables}'
      $ReleaseNotesHtml = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesLines = New-Object System.Collections.Generic.List[string]
      foreach ($Node in $ReleaseNotesHtml.ChildNodes) {
        if ($Node.Name -eq '#text') { continue }
        $NodeText = $Node | Get-TextContent | Format-Text
        if (-not $NodeText) { continue }
        if ($Node.Name -in 'ul', 'ol') {
          foreach ($Item in ($NodeText -split "`r?`n")) { if ($Item.Trim() -and $Item -notmatch $Hangul) { $ReleaseNotesLines.Add($Item) } }
        } elseif ($NodeText -notmatch $Hangul -and $NodeText -notmatch '^Attached to this release') {
          $ReleaseNotesLines.Add($NodeText)
        }
      }

      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesLines -join "`n"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

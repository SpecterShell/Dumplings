param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^nodeterm-Setup-.*\.exe$' -Label 'x64 NSIS setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesText = $ReleaseNotesDocument | Get-TextContent | Format-Text
      if ($ReleaseNotesText.Length -gt 10000) {
        $Sections = [System.Collections.Generic.List[object]]::new()
        $Current = [System.Collections.Generic.List[object]]::new()
        for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -eq 'h2' -and $Current.Count -gt 0) {
            $Sections.Add($Current.ToArray())
            $Current = [System.Collections.Generic.List[object]]::new()
          }
          $Current.Add($Node)
        }
        if ($Current.Count -gt 0) { $Sections.Add($Current.ToArray()) }

        $KeptNodes = [System.Collections.Generic.List[object]]::new()
        $BestText = ''
        foreach ($Section in $Sections) {
          $TrialNodes = @($KeptNodes) + @($Section)
          $TrialText = $TrialNodes | Get-TextContent | Format-Text
          if ($TrialText.Length -le 10000) {
            foreach ($Item in $Section) { $KeptNodes.Add($Item) }
            $BestText = $TrialText
          } else {
            break
          }
        }
        if (-not [string]::IsNullOrWhiteSpace($BestText)) {
          $ReleaseNotesText = $BestText
        }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesText
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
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

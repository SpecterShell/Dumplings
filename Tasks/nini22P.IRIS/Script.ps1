param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^IRIS-windows-installer\.exe$' -Label 'Windows x64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Section = 'en-US'
      $ReleaseNotesNodesEn = [System.Collections.Generic.List[object]]::new()
      $ReleaseNotesNodesZh = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h[1-6]$') {
          if ($Node.InnerText -match '更新日志') {
            $Section = 'zh-CN'
            continue
          } elseif ($Node.InnerText -match 'Changelog') {
            $Section = 'en-US'
            continue
          }
        }
        if ($Section -eq 'zh-CN') {
          $ReleaseNotesNodesZh.Add($Node)
        } else {
          $ReleaseNotesNodesEn.Add($Node)
        }
      }
      if ($ReleaseNotesNodesEn.Count -gt 0) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodesEn | Get-TextContent | Format-Text
        }
      }
      if ($ReleaseNotesNodesZh.Count -gt 0) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodesZh | Get-TextContent | Format-Text
        }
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

param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name -match 'x64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows arm64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name -match 'arm64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'exe'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'table') {
          while ($ReleaseNotesNodes.Count -gt 0 -and ($ReleaseNotesNodes[$ReleaseNotesNodes.Count - 1].Name -eq '#text' -or $ReleaseNotesNodes[$ReleaseNotesNodes.Count - 1].Name -match '^h[1-6]$')) {
            $ReleaseNotesNodes.RemoveAt($ReleaseNotesNodes.Count - 1)
          }
          break
        }
        $ReleaseNotesNodes.Add($Node)
      }
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
    }

    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

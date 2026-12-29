param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'x64' -and $_.name -match 'setup' } -Label 'Windows x64 NSIS setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Section = ''
      $Skip = $false
      $EnNodes = [System.Collections.Generic.List[object]]::new()
      $ZhNodes = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h2') {
          if ($Node.InnerText -match 'English') { $Section = 'en-US'; $Skip = $false; continue }
          if ($Node.InnerText -match '中文') { $Section = 'zh-CN'; $Skip = $false; continue }
        }
        if ($Node.Name -eq 'h3') {
          $Skip = $Node.InnerText -match '^\s*(?:Official Release Assets|正式发布资产)\s*$'
        }
        if (-not $Skip) {
          if ($Section -eq 'en-US') { $EnNodes.Add($Node) }
          elseif ($Section -eq 'zh-CN') { $ZhNodes.Add($Node) }
        }
      }

      if ($EnNodes.Count -gt 0) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnNodes | Get-TextContent | Format-Text
        }
      }
      if ($ZhNodes.Count -gt 0) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhNodes | Get-TextContent | Format-Text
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

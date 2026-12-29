param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 NSIS setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x86_64') -and $_.name -match 'setup' -and $_.name -notmatch 'portable|update' }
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
      $ZhNodes = [System.Collections.Generic.List[object]]::new()
      $EnNodes = [System.Collections.Generic.List[object]]::new()
      $InEnglish = $false
      for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h[1-6]$' -and $Node.InnerText.Trim() -match '(?:^English$|\(English\)\s*$)') {
          $InEnglish = $true
          if ($Node.InnerText.Trim() -eq 'English') { continue }
        }
        if ($InEnglish) { $EnNodes.Add($Node) } else { $ZhNodes.Add($Node) }
      }
      $ZhNotes = (($ZhNodes | Get-TextContent | Format-Text) -replace ' \(English\)', '').Trim()
      if (-not [string]::IsNullOrWhiteSpace($ZhNotes)) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhNotes
        }
      }
      $EnNotes = (($EnNodes | Get-TextContent | Format-Text) -replace ' \(English\)', '').Trim()
      if (-not [string]::IsNullOrWhiteSpace($EnNotes)) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnNotes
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

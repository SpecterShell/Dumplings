param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '^dsh-go-windows-x64-.+-setup\.exe$' -Label 'x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Section = $null
      $ZhNodes = @()
      $EnNodes = @()
      for ($Node = $ReleaseNotesDocument.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h3' -and $Node.InnerText -match '^\s*中文\s*$') { $Section = 'zh'; continue }
        if ($Node.Name -eq 'h3' -and $Node.InnerText -match '^\s*English\s*$') { $Section = 'en'; continue }
        if ($Section -eq 'zh') { $ZhNodes += $Node }
        elseif ($Section -eq 'en') { $EnNodes += $Node }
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
      } else {
        $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Release -Update $Update
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
      $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Release -Update $Update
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

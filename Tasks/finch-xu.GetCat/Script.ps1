param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 MSI' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('x64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'arm64 MSI' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('arm64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $EnStart = $Document.SelectSingleNode("//comment()[contains(., 'getcat-notes:en')]")
      if ($EnStart) {
        $EnNodes = for ($Node = $EnStart.NextSibling; $Node -and $Node.Name -ne '#comment'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnNodes | Get-TextContent | Format-Text
        }
        # ReleaseNotesUrl (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Missing release notes for en-US'
      }

      $ZhStart = $Document.SelectSingleNode("//comment()[contains(., 'getcat-notes:zh-CN')]")
      if ($ZhStart) {
        $ZhNodes = for ($Node = $ZhStart.NextSibling; $Node -and $Node.Name -ne '#comment'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhNodes | Get-TextContent | Format-Text
        }
        # ReleaseNotesUrl (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = "https://github.com/finch-xu/GetCat/blob/HEAD/release-notes/$($Update.CandidateState.Version)/zh-CN.md"
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Missing release notes for zh-CN'
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

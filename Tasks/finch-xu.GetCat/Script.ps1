param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 MSI' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('x64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'arm64 MSI' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('arm64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.body) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      foreach ($Tag in 'en', 'zh-CN') {
        $Locale = if ($Tag -eq 'en') { 'en-US' } else { 'zh-CN' }
        $Start = $Document.SelectNodes('//comment()') | Where-Object { $_.OuterHtml.Trim() -eq "<!-- getcat-notes:$Tag -->" } | Select-Object -First 1
        if (-not $Start) {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Missing release notes for $Locale"
          continue
        }
        $Nodes = for ($Node = $Start.NextSibling; $Node -and $Node.Name -ne '#comment'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes
        $Update.CandidateState.Locale += [ordered]@{
          Locale = $Locale
          Key    = 'ReleaseNotes'
          Value  = $Nodes | Get-TextContent | Format-Text
        }
        # ReleaseNotesUrl
        $Update.CandidateState.Locale += [ordered]@{
          Locale = $Locale
          Key    = 'ReleaseNotesUrl'
          Value  = if ($Tag -eq 'en') { $Release.html_url } else { "https://github.com/finch-xu/GetCat/blob/HEAD/release-notes/$($Update.CandidateState.Version)/zh-CN.md" }
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

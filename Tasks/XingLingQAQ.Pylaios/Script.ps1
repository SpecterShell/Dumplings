param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'Windows x64 setup' -Predicate { $_.name -match '^pylaios-.*-x64-setup\.exe$' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'Windows arm64 setup' -Predicate { $_.name -match '^pylaios-.*-arm64-setup\.exe$' }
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
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '(?:^|[^\p{L}\p{N}])(?:Downloads?|Assets?|Install(?:ation)?|Checksums?|SHA-?256)\b|\u5b89\u88c5\u5305|\u6821\u9a8c|\u4e0b\u8f7d'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if ($Skip) { continue }
        if ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-?256|\.exe|\.zip|checksums') { continue }
        if ($Node.InnerText -match 'register-shell-ext\.ps1|SHA256SUMS') { continue }
        $Node
      }
      $ReleaseNotes = if ($ReleaseNotesNodes) { $ReleaseNotesNodes | Get-TextContent | Format-Text } else { $null }
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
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

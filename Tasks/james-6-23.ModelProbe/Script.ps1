param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupX64 = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 Tauri NSIS installer' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -match 'x64' -and $_.name -notmatch 'arm64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupX64.browser_download_url | ConvertTo-UnescapedUri
}

$SetupArm64 = Select-DumplingsAsset -Assets $Release.assets -Label 'arm64 Tauri NSIS installer' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -match 'arm64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $SetupArm64.browser_download_url | ConvertTo-UnescapedUri
}

$Msi = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 WiX installer' -Predicate { $_.name.EndsWith('.msi') -and $_.name -match 'x64' -and $_.name -notmatch 'arm64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Msi.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    $ReleaseNotesLocale = 'en-US'
    if (-not [string]::IsNullOrWhiteSpace($Release.body) -and (Test-HasMeaningfulReleaseBody -Body $Release.body)) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(下载安装|下载|Downloads?|Checksums?|SHA-?256)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if ($Node.Name -eq 'table' -and $Node.InnerText -match 'releases/download') { continue }
        if (-not $Skip) { $Node }
      }
      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      $CjkCount = [regex]::Matches($ReleaseNotes, '[一-龥]').Count
      $LatinCount = [regex]::Matches($ReleaseNotes, '[A-Za-z]').Count
      $ReleaseNotesLocale = if ($CjkCount -gt $LatinCount) { 'zh-CN' } else { 'en-US' }
      # ReleaseNotes
      $Update.CandidateState.Locale += [ordered]@{
        Locale = $ReleaseNotesLocale
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $Update.CandidateState.Locale += [ordered]@{
      Locale = $ReleaseNotesLocale
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

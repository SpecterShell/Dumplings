param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$EnUsMsi = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 en-US msi' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('x64') -and $_.name.Contains('en-US') }
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture    = 'x64'
  InstallerType   = 'wix'
  InstallerUrl    = $EnUsMsi.browser_download_url | ConvertTo-UnescapedUri
}
$ZhCnMsi = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 zh-CN msi' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('x64') -and $_.name.Contains('zh-CN') }
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  Architecture    = 'x64'
  InstallerType   = 'wix'
  InstallerUrl    = $ZhCnMsi.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $Nodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $Level = [int]$Matches[1]
          if (-not $Skip -or $Level -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Downloads?|Install|Installation|Hash(?:es)?|Checksums?|SHA-256)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $Level }
          }
        }
        if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Nodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes in the GitHub body.'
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

  try {
    $ZhDocument = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/iFence/Lumia/HEAD/Changelog-zh-CN.md' | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $ZhTitle = $ZhDocument.SelectSingleNode("//h2[normalize-space(.)='$($Release.tag_name)']")
    if ($ZhTitle) {
      $ZhNodes = for ($Node = $ZhTitle.NextSibling; $Node -and $Node.Name -ne 'h2' -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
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
        Value  = "https://github.com/iFence/Lumia/blob/HEAD/Changelog-zh-CN.md#v$($Update.CandidateState.Version -replace '\.')"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

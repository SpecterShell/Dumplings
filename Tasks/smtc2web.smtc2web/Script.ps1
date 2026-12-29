param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'x64-setup' } -Label 'x64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'arm64-setup' } -Label 'arm64 setup installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  # ReleaseTime
  $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

  try {
    $EnReleaseNotesUrl = "https://smtc2web.org/posts/v$($Update.CandidateState.Version).en"
    $EnDocument = Invoke-WebRequest -Uri $EnReleaseNotesUrl | ConvertFrom-Html
    $EnNode = $EnDocument.SelectSingleNode('//div[contains(@class, "vp-doc")]/div')
    if ($EnNode) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ((($EnNode | Get-TextContent | Format-Text) -replace "`u{200B}", '') -replace '(?s)\r?\nDownload\r?\n.*$', '').Trim()
      }
      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $EnReleaseNotesUrl
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ZhReleaseNotesUrl = "https://smtc2web.org/posts/v$($Update.CandidateState.Version)"
    $ZhDocument = Invoke-WebRequest -Uri $ZhReleaseNotesUrl | ConvertFrom-Html
    $ZhNode = $ZhDocument.SelectSingleNode('//div[contains(@class, "vp-doc")]/div')
    if ($ZhNode) {
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = ((($ZhNode | Get-TextContent | Format-Text) -replace "`u{200B}", '') -replace '(?s)\r?\n下载\r?\n.*$', '').Trim()
      }
      # ReleaseNotesUrl (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $ZhReleaseNotesUrl
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

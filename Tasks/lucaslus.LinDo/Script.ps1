param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupX64 = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 Tauri NSIS installer' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -match 'x64' }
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
$MsiX64 = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 WiX installer' -Predicate { $_.name.EndsWith('.msi') -and $_.name -match 'x64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $MsiX64.browser_download_url | ConvertTo-UnescapedUri
}
$MsiArm64 = Select-DumplingsAsset -Assets $Release.assets -Label 'arm64 WiX installer' -Predicate { $_.name.EndsWith('.msi') -and $_.name -match 'arm64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = $MsiArm64.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'table' -and $Node.InnerText -match 'Download|Android|macOS') { continue }
        if ($Node.Name -eq 'blockquote' -and $Node.InnerText -match 'macOS') { continue }
        if ($Node.InnerText -match '^\s*按系统选择下载') { continue }
        if ($Node.InnerText -match 'img.shields.io') { continue }
        $Node
      }
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful ReleaseNotes (zh-CN) body for version $($Update.CandidateState.Version)"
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

param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Navide' -and $_.name -notmatch 'portable|update|delta' } -Label 'Windows x64 electron-builder setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  Scope         = 'user'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  Scope         = 'machine'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -match 'Navide' -and $_.name -notmatch 'portable|update|delta' } -Label 'Windows arm64 electron-builder setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  Scope         = 'user'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  Scope         = 'machine'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $EnTitleNode = $ReleaseNotesObject.SelectNodes('./h1|./h2').Where({ $_.InnerText.Trim() -eq 'English' }, 'First')
      $ZhTitleNode = $ReleaseNotesObject.SelectNodes('./h1|./h2').Where({ $_.InnerText.Trim() -match "^[${CJK}\s]+$" }, 'First')

      if ($EnTitleNode -and $ZhTitleNode) {
        $EnNodes = for ($Node = $EnTitleNode[0].NextSibling; $Node -and $Node.Name -notmatch '^h[1-2]$'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnNodes | Get-TextContent | Format-Text
        }

        $ZhNodes = for ($Node = $ZhTitleNode[0].NextSibling; $Node -and $Node.Name -notmatch '^h[1-2]$'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (zh-TW)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-TW'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes = $ZhNodes | Get-TextContent | Format-Text
        }

        try {
          $Conversion = Invoke-RestMethod -Uri 'https://api.zhconvert.org/convert' -Method Post -Body @{ text = $ReleaseNotes; converter = 'China' }
          if ([string]::IsNullOrWhiteSpace($Conversion.data.text)) { throw 'Empty zhconvert response' }
          # ReleaseNotes (zh-CN)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $Conversion.data.text
          }
          Write-DumplingsTaskLog -Context $Context -Message 'Powered by zhconvert API: https://zhconvert.org/'
        } catch {
          Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No bilingual ReleaseNotes headings for version $($Update.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $Update.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

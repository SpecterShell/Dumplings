param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'x64' } -Label 'x64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.exe$' -Predicate { $_.name -match 'arm64' } -Label 'arm64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $CleanBody = $Release.body -replace '(?s)(?:\r?\n---\s*)?\r?\n*<!-- kona:downloads-start -->.*$', '' -replace '(?m)^\s*\[中文\]\(#[^)]+\)\s*\|\s*\[English\]\(#[^)]+\)\s*$', ''
      $CnPart = $null
      $EnPart = $null
      if ($CleanBody -match '(?s)(<h[1-6]\s+id="cn-[^"]*">.*?)(?=<h[1-6]\s+id="en-[^"]*">)(.*)$') {
        $CnPart = $Matches[1]
        $EnPart = $Matches[2]
      } else {
        $Parts = @($CleanBody -split '(?m)^\s*---\s*$' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($Parts.Count -ge 2) {
          $CnPart = $Parts[0]
          $EnPart = $Parts[1]
        } else {
          $EnPart = $CleanBody
        }
      }

      if (-not [string]::IsNullOrWhiteSpace($CnPart)) {
        $CnNotes = $CnPart | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($CnNotes)) {
          # ReleaseNotes (zh-CN)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $CnNotes
          }
        }
      }
      if (-not [string]::IsNullOrWhiteSpace($EnPart)) {
        $EnNotes = $EnPart | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($EnNotes)) {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $EnNotes
          }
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

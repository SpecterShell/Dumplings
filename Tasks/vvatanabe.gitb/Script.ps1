param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X86Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^gitb_.*_windows_386\.zip$' } -Label 'Windows x86 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "gitb_$($Context.CurrentState.Version)_windows_386\gitb.exe"
    }
  )
  InstallerUrl         = $X86Asset.browser_download_url | ConvertTo-UnescapedUri
}
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^gitb_.*_windows_amd64\.zip$' } -Label 'Windows x64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "gitb_$($Context.CurrentState.Version)_windows_amd64\gitb.exe"
    }
  )
  InstallerUrl         = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Release.html_url
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version); falling back to CHANGELOG.md"
      $Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/vvatanabe/gitb/HEAD/CHANGELOG.md' -TimeoutSec 20
      $Section = ($Changelog -split '(?m)^## ' | Where-Object { $_ -match "^\[$([regex]::Escape($Update.CandidateState.Version))\]" } | Select-Object -First 1)
      if ($Section) {
        $SectionBody = (($Section -split "`r?`n" | Select-Object -Skip 1) -join "`n").Trim()
        if ($SectionBody) {
          # ReleaseNotes (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $SectionBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
          }

          # ReleaseNotesUrl (en-US)
          $Update.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotesUrl'
            Value  = 'https://github.com/vvatanabe/gitb/blob/HEAD/CHANGELOG.md'
          }
        }
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

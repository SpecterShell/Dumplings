param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.msi') -and $_.name -match 'win-x64' } -Label 'Windows x64 MSI installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.msi') -and $_.name -match 'win-arm64' } -Label 'Windows arm64 MSI installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'wix'
  InstallerUrl  = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$X86Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.msi') -and $_.name -match 'win-x86' } -Label 'Windows x86 MSI installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = $X86Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $Update.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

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

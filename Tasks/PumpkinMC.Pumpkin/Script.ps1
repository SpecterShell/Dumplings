param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -ceq 'pumpkin-X64-Windows.exe' } -Label 'Windows x64 portable exe'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $X64Asset.browser_download_url
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -ceq 'pumpkin-ARM64-Windows.exe' } -Label 'Windows arm64 portable exe'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'portable'
  InstallerUrl  = $Arm64Asset.browser_download_url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesText = $ReleaseNotesObject | Get-TextContent | Format-Text
      if ($ReleaseNotesText.Length -gt 10000) {
        $TrimmedNodes = [Collections.Generic.List[object]]::new()
        $Skip = $false
        for ($Node = $ReleaseNotesObject.FirstChild; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h[1-6]$' -and (($Node.InnerText ?? '').Trim() -match '^(New Contributors|Contributors)$')) {
            $Skip = $true
            continue
          }
          if ($Node.Name -eq 'p' -and (($Node.InnerText ?? '').Trim() -match '^Full Changelog:')) {
            $Skip = $false
          }
          if (-not $Skip) { $TrimmedNodes.Add($Node) }
        }
        $ReleaseNotesText = $TrimmedNodes | Get-TextContent | Format-Text
      }
      if ($ReleaseNotesText.Length -le 10000) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesText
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

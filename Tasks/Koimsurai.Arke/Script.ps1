param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupX64 = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 Inno installer' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -notmatch 'arm64' -and $_.name -match '\d+\.\d+\.\d+' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $SetupX64.browser_download_url | ConvertTo-UnescapedUri
}
$SetupArm64 = Select-DumplingsAsset -Assets $Release.assets -Label 'arm64 Inno installer' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -match 'arm64' -and $_.name -match '\d+\.\d+\.\d+' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $SetupArm64.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body) -and (Test-HasMeaningfulReleaseBody -Body $Release.body)) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'table' -and $Node.InnerText -match 'setup\.exe|\bPortable\b') { continue }
        if ($Node.InnerText -match '^\s*VirusTotal scans') { break }
        $Node
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful ReleaseNotes (en-US) body for version $($Update.CandidateState.Version)"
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

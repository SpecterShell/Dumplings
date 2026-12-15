param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Version = $Release.tag_name -replace '^v'
if ([string]::IsNullOrWhiteSpace($Version)) {
  throw 'Expected a release version from tag_name.'
}
$Context.CurrentState.Version = $Version

# Installer
$X64Assets = @($Release.assets | Where-Object {
  $_.name.EndsWith('.zip') -and $_.name.Contains('amd64') -and $_.name -match 'windows' -and $_.name -notmatch 'debug|checksum'
})
if ($X64Assets.Count -ne 1) {
  throw "Expected one x64 Windows ZIP asset, found $($X64Assets.Count)."
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "pgmetrics_$($Context.CurrentState.Version)_windows_amd64\pgmetrics.exe"
    }
  )
  InstallerUrl         = $X64Assets[0].browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Candidate = $Update.CandidateState
  $Candidate.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $null
  }

  try {
    # ReleaseTime
    $Candidate.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.PSObject.Properties['body'] -and -not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      if ($ReleaseNotesDocument -and $ReleaseNotesDocument.ChildNodes.Count -gt 0) {
        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256)\s*$'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
        }
        $Notes = $ReleaseNotesNodes | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($Notes)) {
          # ReleaseNotes (en-US)
          $Candidate.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $Notes
          }

          # ReleaseNotesUrl (en-US)
          if ($Release.PSObject.Properties['html_url'] -and -not [string]::IsNullOrWhiteSpace($Release.html_url)) {
            $Candidate.Locale += [ordered]@{
              Locale = 'en-US'
              Key    = 'ReleaseNotesUrl'
              Value  = $Release.html_url
            }
          }
        }
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

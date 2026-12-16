param($Context)

$Release = Invoke-DumplingsTaskSource
$Exe = @($Release.assets | Where-Object { $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name -match '^BreadPilot-' -and $_.name -notmatch 'debug|portable|update' })
if ($Exe.Count -ne 1) {
  throw "Expected one BreadPilot setup EXE, found $($Exe.Count)."
}

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  AppsAndFeaturesEntries = @(
    [ordered]@{ DisplayName = "BreadPilot $($Context.CurrentState.Version)" }
  )
  InstallerUrl  = $Exe[0].browser_download_url | ConvertTo-UnescapedUri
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

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Downloads?|Verify your download|Hash(?:es)?|Checksums?|SHA-256)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip -and
          -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256|SHA256SUMS') -and
          -not ($Node.Name -eq 'p' -and ($Node.InnerText -match '^\s*https://github\.com/user-attachments/assets/' -or $Node.InnerText -match '^\s*Music:'))) {
          $Node
        }
      }
      $Notes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($Notes) {
        $Candidate.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }
        $Candidate.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

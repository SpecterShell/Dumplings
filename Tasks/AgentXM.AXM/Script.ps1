param($Context)

$Release = Invoke-DumplingsTaskSource

# Version (from stable cli-v tag, not embedded Bun PE version)
$Context.CurrentState.Version = $Release.tag_name -replace '^cli-v'

# Installer
$Assets = @($Release.assets | Where-Object {
    $_.name.EndsWith('.exe') -and
    $_.name.Contains('x64') -and
    $_.name -match 'windows' -and
    $_.name -match '^axm-' -and
    $_.name -notmatch 'debug|symbols|sha256|sig'
  })
if ($Assets.Count -ne 1) {
  throw "Expected one Windows x64 portable asset for AgentXM.AXM, found $($Assets.Count)."
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Assets[0].browser_download_url | ConvertTo-UnescapedUri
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
      $HeadingNode = $ReleaseNotesDocument.SelectSingleNode('./h2[1]')
      $StartNode = if ($HeadingNode) { $HeadingNode.NextSibling } else { $ReleaseNotesDocument.ChildNodes[0] }
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $StartNode; $Node; $Node = $Node.NextSibling) {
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

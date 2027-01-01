param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/sstraus/tuicommander/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('_x64-setup.exe') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    $ReleaseNotes = $null
    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      # The body may only carry HTML comments
      $ReleaseNotesDocument = ($Object1.body -replace '(?s)<!--.*?-->', '') | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'p' -and $Node.InnerText.Trim() -match '^(?:[^\p{L}\p{N}\s]+\s*)?(?:Downloads?|Verify(?:\s*\(optional\))?|Install(?:ation)?(?:\s+via\s+terminal)?|Checksums?)\s*$') {
          break
        }
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText.Trim() -match '^(?:[^\p{L}\p{N}\s]+\s*)?(?:Install(?:ation)?|Downloads?|Verify|Checksums?|SHA-?256)\b'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $ReleaseNotesNodes.Add($Node) }
      }
      while ($ReleaseNotesNodes.Count -gt 0 -and ($ReleaseNotesNodes[$ReleaseNotesNodes.Count - 1].Name -eq 'hr' -or [string]::IsNullOrWhiteSpace($ReleaseNotesNodes[$ReleaseNotesNodes.Count - 1].InnerText))) {
        $ReleaseNotesNodes.RemoveAt($ReleaseNotesNodes.Count - 1)
      }
      $ReleaseNotesNodes = @($ReleaseNotesNodes)
      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $FixedNode = $ReleaseNotesNodes.Where({ $_.Name -match '^h[1-6]$' -and $_.InnerText -match '^\s*Fixed\s*$' }, 'First')[0]
        if ($FixedNode) {
          $FixedIndex = [array]::IndexOf($ReleaseNotesNodes, $FixedNode)
          if ($FixedIndex -gt 0) {
            $ReleaseNotes = $ReleaseNotesNodes[0..($FixedIndex - 1)] | Get-TextContent | Format-Text
          }
        }
      }
    }
    if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
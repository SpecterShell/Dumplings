param($Context)

$Object1 = (Invoke-GitHubApi -Uri 'https://api.github.com/repos/code-yeongyu/oh-my-openagent/releases').Where({ -not $_.draft -and -not $_.prerelease }) | Sort-Object -Property { [ChunkVersion]($_.tag_name -replace '^v') } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -notmatch 'baseline' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'portable'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -notmatch 'baseline' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'table' -and $Node.InnerText -match 'sha256') { continue }
        if ($Node.Name -eq 'pre' -and $Node.InnerText -match '(?m)^\s*(bun|npm|pnpm|yarn|pip|winget|scoop)\s+(add|install)\b') { continue }
        if ($Node.Name -eq 'p' -and $Node.InnerText.Trim() -match '^Thank you to \d+ community contributor') { break }
        if ($Node.Name -eq 'ul') {
          $Items = @($Node.SelectNodes('./li'))
          if ($Items.Count -gt 0 -and $Items[0].InnerText.Trim() -match '^[0-9a-f]{7,40}\s') { break }
          foreach ($Item in $Items) {
            if ($Item.InnerText.Trim() -match '^[0-9a-f]{7,40}\s') { [void]$Item.Remove() }
          }
          if (-not $Node.SelectSingleNode('./li')) { continue }
        }
        $Node
      }
      $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $Cut = [regex]::Matches($Object1.body, '(?m)^#{2,3}\s') | Where-Object { $_.Index -gt 0 -and $_.Index -le 10000 } | Select-Object -Last 1
        if ($Cut) {
          $ReleaseNotes = $Object1.body.Substring(0, $Cut.Index) | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
      }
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

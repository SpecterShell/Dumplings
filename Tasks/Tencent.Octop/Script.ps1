param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/TencentCloud/Octop/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v' -replace '^(\d+\.\d+\.\d+)b(\d+)$', '$1-beta.$2'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('amd64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match 'Downloads'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip) { $Node }
      }
      $WhatsChangedNode = $ReleaseNotesNodes.Where({ $_.Name -match '^h[1-6]$' -and $_.InnerText -match "What'?s Changed" }, 'First')[0]
      if ($WhatsChangedNode) {
        $WhatsChangedIndex = [array]::IndexOf($ReleaseNotesNodes, $WhatsChangedNode)
        $ZhNodes = if ($WhatsChangedIndex -gt 0) { @($ReleaseNotesNodes[0..($WhatsChangedIndex - 1)]) } else { @() }
        $EnNodes = @($ReleaseNotesNodes[$WhatsChangedIndex..($ReleaseNotesNodes.Count - 1)])
        $ZhText = $ZhNodes | Get-TextContent | Format-Text
        $EnText = $EnNodes | Get-TextContent | Format-Text
        if ($EnText.Length -gt 10000) {
          $EnLines = @()
          $Len = 0
          foreach ($Line in ($EnText -split '\r?\n')) {
            if ($Len + $Line.Length + 1 -gt 9900) { break }
            $EnLines += $Line
            $Len += $Line.Length + 1
          }
          $EnText = $EnLines -join "`n"
        }
        if (-not [string]::IsNullOrWhiteSpace($ZhText)) {
          # ReleaseNotes (zh-CN)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ZhText
          }
        }
        if (-not [string]::IsNullOrWhiteSpace($EnText)) {
          # ReleaseNotes (en-US)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $EnText
          }
        }
      } else {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
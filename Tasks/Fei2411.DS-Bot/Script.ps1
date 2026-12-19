param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/Fei-Craft/DS-Bot/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $ReleaseNotesLocale = $null
      $ReleaseNotesEnNodes = [System.Collections.Generic.List[object]]::new()
      $ReleaseNotesZhNodes = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq '#comment') {
          if ($Node.OuterHtml -match '<!--\s*downloads\s*-->') { $Skip = $true; continue }
          if ($Node.OuterHtml -match '<!--\s*/downloads\s*-->') { $Skip = $false; $ReleaseNotesLocale = 'zh-CN'; continue }
          if ($Node.OuterHtml -match '<!--\s*hotfix\s*-->') { $Skip = $false; $ReleaseNotesLocale = 'zh-CN'; continue }
          continue
        }
        if ($Node.Name -eq 'hr' -and $ReleaseNotesLocale -eq 'zh-CN') { $ReleaseNotesLocale = 'en-US'; continue }
        if ($Node.Name -in @('h1', 'h2', 'h3')) {
          $Skip = $Node.InnerText -match 'Download|下载'
          if ($Node.Name -eq 'h3' -and -not $Skip) {
            if ($Node.InnerText -match 'Highlights\s*/\s*更新亮点') { $ReleaseNotesLocale = 'zh-CN'; continue }
            if ($Node.InnerText -match '^\s*(Added|Changed|Fixed)\s*$') { $ReleaseNotesLocale = 'en-US' } else { $ReleaseNotesLocale = $null }
          }
        }
        if (-not $Skip) {
          if ($ReleaseNotesLocale -eq 'zh-CN') { $ReleaseNotesZhNodes.Add($Node) }
          if ($ReleaseNotesLocale -eq 'en-US') { $ReleaseNotesEnNodes.Add($Node) }
        }
      }
      $ReleaseNotesEn = $ReleaseNotesEnNodes | Get-TextContent | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesEn)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesEn
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }
      $ReleaseNotesZh = $ReleaseNotesZhNodes | Get-TextContent | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesZh)) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesZh
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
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

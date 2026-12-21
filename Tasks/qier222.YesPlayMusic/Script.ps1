param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/qier222/YesPlayMusic/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# Version 3.0.0 is a Flutter rewrite and switched from an electron-builder NSIS installer to Inno Setup.
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesEnNodes = [System.Collections.Generic.List[object]]::new()
      $ReleaseNotesZhNodes = [System.Collections.Generic.List[object]]::new()
      $ReleaseNotesLocale = 'zh-CN'
      $Skip = $false
      for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'hr') {
          $ReleaseNotesLocale = 'en-US'
          $Skip = $false
          continue
        }
        if (-not $Skip -and $Node.Name -match '^(?:h[1-6]|p)$' -and $Node.InnerText -match '^\s*Download based on your OS\s*:?\s*$') {
          $Skip = $true
          continue
        }
        if ($Skip) { continue }
        if ($Node.Name -eq 'p' -and $Node.InnerText -match 'Full changelog|完整更新日志') {
          $ReleaseNotesEnNodes.Add($Node)
          $ReleaseNotesZhNodes.Add($Node)
          continue
        }
        if ($ReleaseNotesLocale -eq 'zh-CN') {
          $ReleaseNotesZhNodes.Add($Node)
        } else {
          $ReleaseNotesEnNodes.Add($Node)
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

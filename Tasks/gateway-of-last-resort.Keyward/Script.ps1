param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/gateway-of-last-resort/keyward/releases/latest'

$AssetX64 = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('amd64') -and $_.name -match 'windows' -and $_.name -match 'keyward' }, 'First')
$VersionX64 = [regex]::Match($AssetX64.name, '^keyward_(.+)_windows_amd64\.zip$').Groups[1].Value

$AssetARM64 = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('arm64') -and $_.name -match 'windows' -and $_.name -match 'keyward' }, 'First')
$VersionARM64 = [regex]::Match($AssetARM64.name, '^keyward_(.+)_windows_arm64\.zip$').Groups[1].Value

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $VersionX64, arm64: $VersionARM64"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'zip'
  InstallerUrl  = $AssetX64.browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'zip'
  InstallerUrl  = $AssetARM64.browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      # ReleaseNotes (en-GB)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-GB) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-GB)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-GB)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://github.com/gateway-of-last-resort/keyward/blob/HEAD/CHANGELOG.md'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/gateway-of-last-resort/keyward/HEAD/CHANGELOG.md' | Convert-MarkdownToHtml

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("/h2[contains(., '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-GB)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-GB)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + ($ReleaseNotesTitleNode.InnerText -replace '[^a-zA-Z0-9\-\s]+', '' -replace '\s+', '-').ToLower()
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-GB) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

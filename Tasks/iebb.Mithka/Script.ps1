param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/iebb/mithka/releases?per_page=100'
$WindowsReleases = foreach ($Release in $Object1) {
  $X64Asset = $Release.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'windows' -and $_.name -match 'setup' }, 'First')
  $Arm64Asset = $Release.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -match 'windows' -and $_.name -match 'setup' }, 'First')
  if (-not $Release.draft -and -not $Release.prerelease -and $X64Asset -and $Arm64Asset) {
    [pscustomobject]@{
      Release    = $Release
      X64Asset   = $X64Asset[0]
      Arm64Asset = $Arm64Asset[0]
      Version    = $Release.tag_name -replace '^v'
    }
  }
}

$Object2 = $WindowsReleases | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$Context.CurrentState.Version = $Object2.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object2.X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Object2.Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object2.Release.body)) {
      $ReleaseNotesObject = $Object2.Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = @($ReleaseNotesObject.ChildNodes | Where-Object { $_.Name -ne '#text' -and $_.InnerText -notmatch '^\s*Source:' })
      $EnglishReleaseNotesNodes = $ReleaseNotesNodes | Where-Object { $_.InnerText -notmatch '[\u4e00-\u9fff]' }
      $ChineseReleaseNotesNodes = $ReleaseNotesNodes | Where-Object { $_.InnerText -match '[\u4e00-\u9fff]' }

      if ($EnglishReleaseNotesNodes) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnglishReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }

      if ($ChineseReleaseNotesNodes) {
        # ReleaseNotes (zh-CN)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ChineseReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object2.Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

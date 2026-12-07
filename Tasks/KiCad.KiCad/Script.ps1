param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/KiCad/kicad-source-mirror/releases/latest"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x86_64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x86_64') }, 'First')[0].name, '(\d+(?:\.\d+)+(-\d+)?)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # Documentations
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'Documentations'
      Value = @(
        [ordered]@{
          DocumentLabel = 'Documentation'
          DocumentUrl   = "https://docs.kicad.org/$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.')/"
        }
      )
    }

    # Documentations (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = '文档'
          DocumentUrl   = "https://docs.kicad.org/$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.')/zh/"
        }
      )
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://www.kicad.org/blog/'
    }

    $Object2 = (Invoke-RestMethod -Uri 'https://www.kicad.org/blog/index.xml').Where({ $_.title.Contains("$($TaskUpdate.CandidateState.Version.Split('-')[0])") }, 'First')
    if ($Object2) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= $Object2[0].pubDate | Get-Date -AsUTC

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2[0].link
      }

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2[0].description | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotesUrl and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

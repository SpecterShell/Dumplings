param($Context)

$Releases = @(Invoke-GitHubApi -Uri 'https://api.github.com/repos/phiresky/ripgrep-all/releases')

$Release = $null
$Asset = $null
foreach ($Candidate in $Releases) {
  if ($Candidate.draft -or $Candidate.prerelease) { continue }
  $MatchedAssets = @($Candidate.assets | Where-Object {
      $_.name.EndsWith('.zip') -and
      $_.name.Contains('x86_64') -and
      $_.name -match 'windows' -and
      $_.name -match 'msvc' -and
      $_.name -notmatch 'debug|symbols'
    })
  if ($MatchedAssets.Count -eq 1) {
    $Release = $Candidate
    $Asset = $MatchedAssets[0]
    break
  }
  if ($MatchedAssets.Count -gt 1) {
    throw "Expected one Windows x86_64 MSVC zip asset in release '$($Candidate.tag_name)', found $($MatchedAssets.Count)."
  }
}

if (-not $Release -or -not $Asset) {
  throw 'No non-prerelease GitHub release with a Windows x86_64 MSVC zip asset was found.'
}

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$ArchiveDirectory = [IO.Path]::GetFileNameWithoutExtension($Asset.name)
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'portable'
  NestedInstallerFiles = @(
    [ordered]@{ RelativeFilePath = "${ArchiveDirectory}\rga.exe" }
    [ordered]@{ RelativeFilePath = "${ArchiveDirectory}\rga-preproc.exe" }
    [ordered]@{ RelativeFilePath = "${ArchiveDirectory}\rga-fzf.exe" }
    [ordered]@{ RelativeFilePath = "${ArchiveDirectory}\rga-fzf-open.exe" }
  )
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $null
  }

  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotes = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }

        # ReleaseNotesUrl
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

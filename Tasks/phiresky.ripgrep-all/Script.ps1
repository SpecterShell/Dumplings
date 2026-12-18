param($Context)

$Releases = @(Invoke-GitHubApi -Uri 'https://api.github.com/repos/phiresky/ripgrep-all/releases')

$Release = $null
$Asset = $null
foreach ($Candidate in $Releases) {
  if ($Candidate.draft -or $Candidate.prerelease) { continue }
  $MatchedAssets = @($Candidate.assets | Where-Object { $_.name.EndsWith('.zip') -and $_.name.Contains('x86_64') -and $_.name -match 'windows' -and $_.name -match 'msvc' -and $_.name -notmatch 'debug|symbols' })
  if ($MatchedAssets.Count -eq 1) {
    $Release = $Candidate
    $Asset = $MatchedAssets[0]
    break
  }
}

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$ArchiveDirectory = Split-Path -Path $Asset.name -LeafBase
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

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

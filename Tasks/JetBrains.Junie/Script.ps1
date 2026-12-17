param($Context)

# The official installer scripts resolve the release channel from this feed
$Object1 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/jetbrains-junie/junie/main/update-info.jsonl' | Split-LineEndings | ConvertFrom-Json
# x64
$Object2 = $Object1.Where({ $_.platform -eq 'windows-amd64' }, 'Last')[0]
$VersionX64 = $Object2.version
# arm64
$Object3 = $Object1.Where({ $_.platform -eq 'windows-aarch64' }, 'Last')[0]
$VersionARM64 = $Object3.version

if ($VersionX64 -ne $VersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionARM64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object2.downloadUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object3.downloadUrl
}

Register-DumplingsInstallerVerification -Context $Context -InstallerUrl $Object2.downloadUrl -ExpectedHash $Object2.sha256 -ChecksumAlgorithm SHA256
Register-DumplingsInstallerVerification -Context $Context -InstallerUrl $Object3.downloadUrl -ExpectedHash $Object3.sha256 -ChecksumAlgorithm SHA256

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://github.com/JetBrains/junie/releases'
    }

    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/JetBrains/junie/releases/tags/$($TaskUpdate.CandidateState.Version)"

    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object2.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

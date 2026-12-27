param($Context)

$Prefix = 'https://nuphos-releases.s3.amazonaws.com/desktop/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-ElectronBuilderUpdateFeed

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Object1.Files.Where({ $_.Url.Contains('-x64') }, 'First')[0].Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $Prefix $Object1.Files.Where({ $_.Url.Contains('-arm64') }, 'First')[0].Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://github.com/nuphos/nuphos/releases'
    }

    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/nuphos/nuphos/releases/tags/v$($TaskUpdate.CandidateState.Version)"

    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.published_at.ToUniversalTime()

    # ReleaseNotes (en-US)
    if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
      $ReleaseNotesObject = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $FormatNuphosNotes = {
        param([bool]$DropWhatsChanged)
        $Skip = $false
        $Nodes = for ($Node = $ReleaseNotesObject.FirstChild; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -eq 'h2') {
            $Heading = [System.Net.WebUtility]::HtmlDecode($Node.InnerText)
            $Skip = if ($DropWhatsChanged) {
              $Heading -match "^(Download|New Contributors|What's Changed)\b"
            } else {
              $Heading -match '^(Download|New Contributors)\b'
            }
          }
          if ($Node.Name -eq 'p' -and $Node.InnerText -match '^Full Changelog:') { $Skip = $false }
          if ($Skip -or $Node.InnerText -match '^macOS builds are signed') { continue }
          if ($Node.Name -eq 'ul' -and $Node.SelectSingleNode('.//a[contains(@href, "nuphos-releases.s3.amazonaws.com/desktop/")]')) { continue }
          $Node
        }
        $Nodes | Get-TextContent | Format-Text
      }
      $ReleaseNotes = & $FormatNuphosNotes $false
      if ($ReleaseNotes.Length -gt 10000) {
        $ReleaseNotes = & $FormatNuphosNotes $true
      }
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
      Value  = $Object2.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

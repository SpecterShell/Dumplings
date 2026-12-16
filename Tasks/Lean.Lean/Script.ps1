param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/leanprover/lean4/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Asset = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $Asset.browser_download_url | ConvertTo-UnescapedUri
  NestedInstallerFiles = @(
    [ordered]@{ RelativeFilePath = "$($Asset.name | Split-Path -LeafBase)\bin\lake.exe" }
    [ordered]@{ RelativeFilePath = "$($Asset.name | Split-Path -LeafBase)\bin\lean.exe" }
    [ordered]@{ RelativeFilePath = "$($Asset.name | Split-Path -LeafBase)\bin\leanc.exe" }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    $ReleaseNotesUrl = [regex]::Match($Object1.body, '\((https?://[^)]+)\)').Groups[1].Value
    if ($ReleaseNotesUrl) {
      $ReleaseNotesPage = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
      $HighlightsNode = $ReleaseNotesPage.SelectSingleNode("//h2[contains(@id, '--Highlights')]")
      if ($HighlightsNode) {
        # The content after the first section is the detailed language/library notes;
        # keep the concise Highlights summary paragraphs before it.
        $ReleaseNotesNodes = for ($Node = $HighlightsNode.NextSibling; $Node -and $Node.Name -notin @('h2', 'section'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No Highlights section for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes link for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = if ($ReleaseNotesUrl) { $ReleaseNotesUrl } else { $Object1.html_url }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

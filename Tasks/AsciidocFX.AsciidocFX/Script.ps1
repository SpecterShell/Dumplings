param($Context)

$Object1 = (Invoke-RestMethod -Uri "https://github.com/asciidocfx/AsciidocFX/releases/latest/download/updates.xml").updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '86' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.newVersion

$Prefix = "https://github.com/asciidocfx/AsciidocFX/releases/download/v$($Context.CurrentState.Version)/"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl    = $Prefix + $Object1.fileName
  InstallerSha256 = $Object1.sha256Sum.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://github.com/asciidocfx/AsciidocFX/releases/tag/v$($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/asciidocfx/AsciidocFX/releases/tags/v$($Context.CurrentState.Version)"

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
      $ReleaseNotesObject = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("./h2[contains(.//text(), `"Version`")]")
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

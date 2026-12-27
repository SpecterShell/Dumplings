param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'inno'
  InstallerUrl        = 'https://www.emdb.eu/bin/emdb.zip'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $Extracted = Expand-TempArchive -Path $Path -RelativeFilePath 'setup.exe' -CollisionAction Rename
    try {
      Import-DumplingsPlugin 'Installer.Inno'
      Read-ProductVersionFromInno -Path (Join-Path $Extracted 'setup.exe')
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Update.NeedsMetadata) {
  try {
    $ReleaseNotesDocument = (Invoke-WebRequest -Uri 'https://www.emdb.eu/whats-new.html').Content | ConvertFrom-Html
    $ReleaseNotesTitleNode = $ReleaseNotesDocument.SelectSingleNode("//h3[@class='release-header' and normalize-space(.)='Release $($Update.CandidateState.Version)']")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'ul') {
          $Node
          break
        }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://www.emdb.eu/whats-new.html'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

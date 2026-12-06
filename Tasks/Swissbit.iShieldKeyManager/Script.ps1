param($Context)

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://www.swissbit.com/files/public/ikm2/iShield_Key_Management_Kit_Windows.zip'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  # The server redirects HEAD requests in a loop, so probe and download with GET
  Method      = 'GET'
  ReadVersion = { param($Path)
    $ZipArchive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
      $VersionEntry = $ZipArchive.Entries.Where({ $_.FullName.EndsWith('version.txt') }, 'First')[0]
      $StreamReader = [System.IO.StreamReader]::new($VersionEntry.Open())
      try {
        $StreamReader.ReadToEnd().Trim() -replace '^v'
      } finally {
        $StreamReader.Dispose()
      }
    } finally {
      $ZipArchive.Dispose()
    }
  }
}

if ($Result.NeedsMetadata -and $Result.Artifacts[0].Path) {
  try {
    $ZipArchive = [System.IO.Compression.ZipFile]::OpenRead($Result.Artifacts[0].Path)
    try {
      $ChangeLogEntry = $ZipArchive.Entries.Where({ $_.FullName.EndsWith('CHANGELOG.md') }, 'First')[0]
      $StreamReader = [System.IO.StreamReader]::new($ChangeLogEntry.Open())
      try {
        $ChangeLog = $StreamReader.ReadToEnd()
      } finally {
        $StreamReader.Dispose()
      }
    } finally {
      $ZipArchive.Dispose()
    }

    $ReleaseNotesObject = $ChangeLog | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("//h2[contains(., '$($Result.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      if ($ReleaseNotesTitleNode.InnerText -match '(\d{4}-\d{2}-\d{2})') {
        # ReleaseTime
        $Result.CandidateState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Result.Artifacts[0].Version)"
      }

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

Complete-DumplingsTaskUpdate -Context $Context -Update $Result

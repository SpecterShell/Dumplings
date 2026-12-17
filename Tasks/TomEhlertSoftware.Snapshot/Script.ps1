param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    $Object2 = Invoke-WebRequest -Uri 'http://www.drivesnapshot.de/en/inews.htm' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h4[contains(text(), '$($State.Version.Split('.')[0..1] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h4'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'http://www.drivesnapshot.de/download/setup.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'snapshot.exe' | Out-Host
      (Join-Path $InstallerFileExtracted 'snapshot.exe' | Read-FileVersionRawFromExe).ToString()
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

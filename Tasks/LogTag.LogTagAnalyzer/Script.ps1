param($Context)

$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://logtagrecorders.com/updates/logtagsw.ver' | Join-String -Separator "`n" | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Analyzer_3.Version
$VersionParts = $Context.CurrentState.Version.Split('.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Analyzer_3.FileLnk_URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  $InstallerInfo = Get-AdvancedInstallerMsiInfo -Path $InstallerFile
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerInfo.DisplayVersion

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://logtagrecorders.com/logtag-analyzer-3-release-notes/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//p[contains(./strong, '$($VersionParts[0..1] -join '.') RELEASE $($VersionParts[2])')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not $Node.SelectSingleNode('.//strong'); $Node = $Node.NextSibling) { $Node }
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://mkvtoolnix.download/releases.xml'

# Version
$Context.CurrentState.Version = $Object1.'mkvtoolnix-releases'.release[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://mkvtoolnix.download/windows/releases/$($Context.CurrentState.Version)/mkvtoolnix-32-bit-$($Context.CurrentState.Version)-setup.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://mkvtoolnix.download/windows/releases/$($Context.CurrentState.Version)/mkvtoolnix-64-bit-$($Context.CurrentState.Version)-setup.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://mkvtoolnix.download/windows/releases/$($Context.CurrentState.Version)/mkvtoolnix-32-bit-$($Context.CurrentState.Version).zip"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://mkvtoolnix.download/windows/releases/$($Context.CurrentState.Version)/mkvtoolnix-64-bit-$($Context.CurrentState.Version).zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    # A freshly published release can reach the feed before its date attribute is filled in.
    $ReleaseDate = $Object1.'mkvtoolnix-releases'.release[0].GetAttribute('date')
    if ([string]::IsNullOrWhiteSpace($ReleaseDate)) {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release date for version $($Context.CurrentState.Version)"
    } else {
      $Context.CurrentState.ReleaseTime = $ReleaseDate | Get-Date -Format 'yyyy-MM-dd'
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.'mkvtoolnix-releases'.release[0].changes.change | ForEach-Object -Begin {
        [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
        $ReleaseNotesList = [ordered]@{}
      } -Process {
        $ReleaseNotesList[$_.type] = $ReleaseNotesList[$_.type] + @($_.'#text' | Convert-MarkdownToHtml | Get-TextContent)
      } -End {
        $ReleaseNotesList.GetEnumerator().ForEach({ "$($_.Name)`n$($_.Value | ConvertTo-UnorderedList)" }) -join "`n`n" | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

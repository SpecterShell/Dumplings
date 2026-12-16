param($Context)

$ExportArgenteX86 = Get-DumplingsTaskExport -From '#Argente' -Key 'ArgenteX86'
$ExportArgenteX64 = Get-DumplingsTaskExport -From '#Argente' -Key 'ArgenteX64'
$ExportArgenteARM64 = Get-DumplingsTaskExport -From '#Argente' -Key 'ArgenteARM64'

# x86 EXE
$Object1 = $ExportArgenteX86.data.Where({ $_.name -eq 'Argente Utilities' -and $_.installer -eq 'utilitiesx86' }, 'First')[0]
# x64 EXE
$Object2 = $ExportArgenteX64.data.Where({ $_.name -eq 'Argente Utilities' -and $_.installer -eq 'utilitiesx64' }, 'First')[0]
# arm64 EXE
$Object3 = $ExportArgenteARM64.data.Where({ $_.name -eq 'Argente Utilities' -and $_.installer -eq 'utilitiesarm64' }, 'First')[0]
# x86 Portable
$Object4 = $ExportArgenteX86.data.Where({ $_.name -eq 'Argente Utilities' -and $_.installer -eq 'utilitiesx86portable' }, 'First')[0]
# x64 Portable
$Object5 = $ExportArgenteX64.data.Where({ $_.name -eq 'Argente Utilities' -and $_.installer -eq 'utilitiesx64portable' }, 'First')[0]
# arm64 Portable
$Object6 = $ExportArgenteARM64.data.Where({ $_.name -eq 'Argente Utilities' -and $_.installer -eq 'utilitiesarm64portable' }, 'First')[0]

if (@(@($Object1.version, $Object2.version, $Object3.version, $Object4.version, $Object5.version, $Object6.version) | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86 EXE: $($Object1.version), x64 EXE: $($Object2.version), arm64 EXE: $($Object3.version), x86 Portable: $($Object4.version), x64 Portable: $($Object5.version), arm64 Portable: $($Object6.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = 'https://argenteutilities.com/en/download/utilitiesx86'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = 'https://argenteutilities.com/en/download/utilitiesx64'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = 'https://argenteutilities.com/en/download/utilitiesarm64'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'zip'
  InstallerUrl  = 'https://argenteutilities.com/en/download/utilitiesx86portable'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'zip'
  InstallerUrl  = 'https://argenteutilities.com/en/download/utilitiesx64portable'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'zip'
  InstallerUrl  = 'https://argenteutilities.com/en/download/utilitiesarm64portable'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object7 = Invoke-WebRequest -Uri 'https://argenteutilities.com/en/blog' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object7.SelectSingleNode("//h3[contains(text(), '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::ul').InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # Remove download buttons
      $Object7.SelectNodes('//div[contains(@class, "more")]').ForEach({ $_.Remove() })
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::ul[1]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

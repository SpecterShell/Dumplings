param($Context)

$ExportADInstrumentsApps = Get-DumplingsTaskExport -From '#ADInstruments' -Key 'ADInstrumentsApps'

$Prefix = 'https://cdn.adinstruments.com/'

# en
$Object1 = $ExportADInstrumentsApps.Where({ $_.ID -eq 'LabChart' -and $_.LanguageID -eq '5129' }, 'First')[0]
# ja
# $Object2 = $ExportADInstrumentsApps.Where({ $_.ID -eq 'LabChart' -and $_.LanguageID -eq '1041' }, 'First')[0]
# zh-Hans
# $Object3 = $ExportADInstrumentsApps.Where({ $_.ID -eq 'LabChart' -and $_.LanguageID -eq '2052' }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  # InstallerLocale = 'en'
  InstallerUrl = Join-Uri $Prefix $Object1.DownloadURL
}
$VersionEN = $Object1.Version

# $Context.CurrentState.Installer += [ordered]@{
#   InstallerLocale = 'ja'
#   InstallerUrl    = Join-Uri $Prefix $Object2.DownloadURL
# }
# $VersionJA = $Object2.Version

# $Context.CurrentState.Installer += [ordered]@{
#   InstallerLocale = 'zh-Hans'
#   InstallerUrl    = Join-Uri $Prefix $Object3.DownloadURL
# }
# $VersionSC = $Object3.Version

# if (@(@($VersionEN, $VersionJA, $VersionSC) | Sort-Object -Unique).Count -gt 1) {
#   Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: en-US: ${VersionEN}, ja-JP: ${VersionJA}, zh-CN: ${VersionSC}"
#   return
# }

# Version
$Context.CurrentState.Version = $VersionEN

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.'Release Date' | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.Info | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  # try {
  #   $Object4 = Invoke-WebRequest -Uri 'https://www.adinstruments.com/support/labchart' | ConvertFrom-Html

  #   $ReleaseNotesTitleNode = $Object4.SelectSingleNode("//div[contains(./h2/text(), 'LabChart $($TaskUpdate.CandidateState.Version) (Win)')]")
  #   if ($ReleaseNotesTitleNode) {
  #     # ReleaseNotes (en-US)
  #     $TaskUpdate.CandidateState.Locale += [ordered]@{
  #       Locale = 'en-US'
  #       Key    = 'ReleaseNotes'
  #       Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
  #     }
  #   } else {
  #     Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
  #   }
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

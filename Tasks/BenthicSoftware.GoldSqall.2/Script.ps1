param($Context)

$ExportBenthicSoftwarePrefix = Get-DumplingsTaskExport -From '#BenthicSoftware' -Key 'BenthicSoftwarePrefix'
$ExportBenthicSoftwareApps = Get-DumplingsTaskExport -From '#BenthicSoftware' -Key 'BenthicSoftwareApps'

# x86
# $Object1 = Invoke-WebRequest -Uri 'https://www.benthicsoftware.com/install/goldsqall2.htm' | ConvertFrom-Html
# $VersionX86 = $Object1.SelectSingleNode('.//meta[@http-equiv="fversion"]').Attributes['content'].Value
# x64
$Object2 = Invoke-WebRequest -Uri 'https://www.benthicsoftware.com/install/goldsqall2-64.htm' | ConvertFrom-Html
$VersionX64 = $Object2.SelectSingleNode('.//meta[@http-equiv="fversion"]').Attributes['content'].Value

# if ($VersionX86 -ne $VersionX64) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $ExportBenthicSoftwarePrefix $ExportBenthicSoftwareApps.Links.Where({ $_.href.EndsWith('.exe') -and $_.href -match 'goldsqall2setup' -and $_.href -match '32bit' }, 'First')[0].href
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $ExportBenthicSoftwarePrefix $ExportBenthicSoftwareApps.Links.Where({ $_.href.EndsWith('.exe') -and $_.href -match 'goldsqall2setup' -and $_.href -match '64bit' }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.SelectSingleNode('.//meta[@http-equiv="fdate"]').Attributes['content'].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.benthicsoftware.com/goldsqall.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//*[@id='goldsqall_history_tabpanel']//h2[contains(text(), 'Version $($TaskUpdate.CandidateState.RealVersion.Split('.')[0..1] -join '.') Build $($TaskUpdate.CandidateState.RealVersion.Split('.')[3])')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

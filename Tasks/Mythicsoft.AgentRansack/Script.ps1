param($Context)

$ExportAgentRansack = Get-DumplingsTaskExport -From '#Mythicsoft.AgentRansack' -Key 'AgentRansack'

$Prefix = 'https://www.mythicsoft.com/agentransack/download/'
$Object1 = curl -fSsLA $DumplingsInternetExplorerUserAgent $Prefix | Join-String -Separator "`n" | Get-EmbeddedLinks

# x86
$InstallerUrlX86 = $Object1.Where({ $_.href -match 'agentransack_x86_msi_(\d+)\.zip$' }, 'First')[0].href
$VersionX86 = $Matches[1]

# x64
$InstallerUrlX64 = $Object1.Where({ $_.href -match 'agentransack_x64_msi_(\d+)\.zip$' }, 'First')[0].href
$VersionX64 = $Matches[1]

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $VersionX86, x64: $VersionX64"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerUrl         = Join-Uri $Prefix $InstallerUrlX86
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "agentransack_x86_$($Context.CurrentState.Version).msi"
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = Join-Uri $Prefix $InstallerUrlX64
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "agentransack_x64_$($Context.CurrentState.Version).msi"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted $TaskUpdate.CandidateState.Installer[0].NestedInstallerFiles[0].RelativeFilePath
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromMsi
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $ExportAgentRansack[$TaskUpdate.CandidateState.Version].ReleaseTime | Get-Date -AsUTC

    if (($null -ne $ExportAgentRansack) -and $ExportAgentRansack.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportAgentRansack[$TaskUpdate.CandidateState.Version].ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

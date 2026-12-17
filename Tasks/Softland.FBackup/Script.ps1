param($Context)

$ExportFBackup = Get-DumplingsTaskExport -From '#Softland.FBackup' -Key 'FBackup'

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    if (($null -ne $ExportFBackup) -and $ExportFBackup.Contains($State.Version)) {
      # ReleaseTime
      $State.ReleaseTime = $ExportFBackup[$State.Version].ReleaseTime | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportFBackup[$State.Version].ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.fbackup.com/download/setup/fbsetup-full.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  LegacyBaseline        = @(
    @{
      Validator = 'LastModified'
      Values    = @($Context.LastState['LastModified'])
    }
  )
  ReadVersion           = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
$MajorVersionMismatch = $Result.ShouldSubmit -and ($Result.CandidateState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1])
Complete-DumplingsTaskUpdate -Context $Context -Update $Result -SkipSubmit:$MajorVersionMismatch
if ($MajorVersionMismatch) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
}

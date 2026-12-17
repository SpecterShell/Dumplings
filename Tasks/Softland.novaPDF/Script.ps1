param($Context)

$ExportnovaPDF = Get-DumplingsTaskExport -From '#Softland.novaPDF' -Key 'novaPDF'

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    if (($null -ne $ExportnovaPDF) -and $ExportnovaPDF.Contains($State.Version)) {
      # ReleaseTime
      $State.ReleaseTime = $ExportnovaPDF[$State.Version].ReleaseTime | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportnovaPDF[$State.Version].ReleaseNotes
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
  InstallerUrl = 'https://download.novapdf.com/download/setup/novapdf-11.exe'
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
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

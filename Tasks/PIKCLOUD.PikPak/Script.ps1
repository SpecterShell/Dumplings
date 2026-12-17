param($Context)

$ExportPikPak = Get-DumplingsTaskExport -From '#PIKCLOUD.PikPak' -Key 'PikPak'

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    if (($null -ne $ExportPikPak) -and $ExportPikPak.Contains($State.Version)) {
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportPikPak[$State.Version].ReleaseNotes
      }
      # ReleaseNotes (zh-CN)
      $State.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportPikPak[$State.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.mypikpak.net/desktop/official_PikPak.exe'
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
  ReadVersion           = {
    param($Path)
    @{
      Version     = ($Path | Read-FileVersionFromExe)
      RealVersion = ($Path | Read-ProductVersionFromExe)
    }
  }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

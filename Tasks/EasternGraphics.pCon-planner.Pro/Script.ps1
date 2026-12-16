param($Context)

$ExportpConPlannerMetadata = Get-DumplingsTaskExport -From '#EasternGraphics.pCon-planner' -Key 'pConPlannerMetadata'

# Version
$Context.CurrentState.Version = $ExportpConPlannerMetadata.'pCon.planner Pro64'.GetEnumerator().Where({ $_.Value -eq 'Current' }, 'Last')[0].Name
$ShortVersion = $Context.CurrentState.Version.Split('.')[0..1] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://downloads.pcon-solutions.com/pCon/planner/${ShortVersion}/pCon.planner_Pro_Installer.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://docs.pcon-solutions.com/pCon/planner/${ShortVersion}/pCon.planner_${ShortVersion}_Features_EN.pdf"
    }

    # Documentations
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'Documentations'
      Value = @(
        [ordered]@{
          DocumentLabel = 'Shortcuts'
          DocumentUrl   = "https://docs.pcon-solutions.com/pCon/planner/${ShortVersion}/pCon.planner_${ShortVersion}_Shortcuts_EN.pdf"
        }
        [ordered]@{
          DocumentLabel = 'Editions'
          DocumentUrl   = "https://docs.pcon-solutions.com/pCon/planner/${ShortVersion}/pCon.planner_${ShortVersion}_Editions_EN.pdf"
        }
      )
    }

    # Documentations (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'Documentations'
      Value  = @(
        [ordered]@{
          DocumentLabel = '快捷键'
          DocumentUrl   = "https://docs.pcon-solutions.com/pCon/planner/${ShortVersion}/pCon.planner_${ShortVersion}_Shortcuts_EN.pdf"
        }
        [ordered]@{
          DocumentLabel = '版本'
          DocumentUrl   = "https://docs.pcon-solutions.com/pCon/planner/${ShortVersion}/pCon.planner_${ShortVersion}_Editions_EN.pdf"
        }
      )
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

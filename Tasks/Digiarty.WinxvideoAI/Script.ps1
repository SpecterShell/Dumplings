param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.winxdvd.com/download/winxvideo-ai.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = { param($Path) (Read-FileVersionFromExe -Path $Path).ToString() -replace '(\.0)+$' }
}
if ($Result.NeedsMetadata) {
  try {
    if ($Global:DumplingsStorage.Contains('DigiartyWinxvideoAI') -and $Global:DumplingsStorage.DigiartyWinxvideoAI.Contains($Result.CandidateState.Version)) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = $Global:DumplingsStorage.DigiartyWinxvideoAI[$Result.CandidateState.Version].ReleaseTime

      if (-not [string]::IsNullOrWhiteSpace($Global:DumplingsStorage.DigiartyWinxvideoAI[$Result.CandidateState.Version].ReleaseNotesEn)) {
        # ReleaseNotes (en-US)
        $Result.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Global:DumplingsStorage.DigiartyWinxvideoAI[$Result.CandidateState.Version].ReleaseNotesEn
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
      }

      if (-not [string]::IsNullOrWhiteSpace($Global:DumplingsStorage.DigiartyWinxvideoAI[$Result.CandidateState.Version].ReleaseNotesZh)) {
        # ReleaseNotes (zh-CN)
        $Result.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $Global:DumplingsStorage.DigiartyWinxvideoAI[$Result.CandidateState.Version].ReleaseNotesZh
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Result.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US and zh-CN) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

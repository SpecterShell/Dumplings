param($Context)

$Object1 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://studio.download.bricklink.info/Studio2.0/version_Patch_OpenBeta.txt').RawContentStream)

while (-not $Object1.EndOfStream) {
  $String = $Object1.ReadLine()
  if ($String -match '^0 (.+)$') {
    # Version
    $Context.CurrentState.Version = $Matches[1]
  } elseif ($String -match 'All-In-One Version') {
    break
  }
}

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = "https://studio.download.bricklink.info/Studio2.0/Archive/$($Context.CurrentState.Version)/Studio+2.0_32.exe"
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://studio.download.bricklink.info/Studio2.0/Archive/$($Context.CurrentState.Version)/Studio+2.0.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $null = $Object1.BaseStream.Seek(0, 'Begin')
    while (-not $Object1.EndOfStream) {
      if ($Object1.ReadLine() -match "^0 $([regex]::Escape($Context.CurrentState.Version))$") {
        $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
        while (-not $Object1.EndOfStream) {
          $String = $Object1.ReadLine()
          if ($String -match '^4 (\d+(\.\d+){2})') {
            # ReleaseTime
            $Context.CurrentState.ReleaseTime = "20$($Matches[1])" | Get-Date -Format 'yyyy-MM-dd'
          } elseif ($String -match '^[1-3] (.+)$') {
            $ReleaseNotesObjects.Add($Matches[1])
          } else {
            break
          }
        }
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObjects | Format-Text
        }
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

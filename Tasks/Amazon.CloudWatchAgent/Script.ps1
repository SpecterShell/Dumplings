param($Context)

# Version
$Context.CurrentState.Version = (Invoke-WebRequest -Uri 'https://amazoncloudwatch-agent.s3.amazonaws.com/info/latest/CWAGENT_VERSION' | Read-ResponseContent).Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://amazoncloudwatch-agent.s3.amazonaws.com/windows/amd64/$($Context.CurrentState.Version)/amazon-cloudwatch-agent.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://amazoncloudwatch-agent.s3.amazonaws.com/info/latest/RELEASE_NOTES').RawContentStream)
    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String.Contains([regex]::Match($Context.CurrentState.Version, '^(\d+\.\d+\.\d+)').Groups[1].Value)) {
        if ($String -match '(20\d{2}-\d{1,2}-\d{1,2})') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
        }
        $null = $Object2.ReadLine()
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^=+$') {
          $ReleaseNotesObjects.Add($String)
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
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

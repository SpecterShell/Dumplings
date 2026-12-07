param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://freecommander.com/files/WebVersion32.txt' | Read-ResponseContent | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Public.Build

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://freecommander.com/downloads/FreeCommanderXE-32_setup$($Context.CurrentState.Version).zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'FreeCommanderXE-32_setup.exe' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'FreeCommanderXE-32_setup.exe'
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile2 | Read-ProductVersionFromExe
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://freecommander.com/files/WebVersionHistory.txt' | Read-ResponseContent | ConvertFrom-Ini

    if ($Object2.Contains("Changes_$($TaskUpdate.CandidateState.Version)")) {
      $Object3 = $Object2."Changes_$($TaskUpdate.CandidateState.Version)"

      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Object3.Date, 'dd.MM.yyyy', $null).Tostring('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $ReleaseNotesList = [System.Collections.Generic.List[string]]::new()
      for ($i = 1; $Object3.Contains($i.ToString()); $i++) {
        $ReleaseNotesList.Add($Object3[$i.ToString()])
      }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesList | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

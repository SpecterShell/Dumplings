param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://storage.emcosoftware.com/autoupdate/pingmonitor/MajorUpdate.xml'
$Object2 = Invoke-RestMethod -Uri "https://storage.emcosoftware.com/autoupdate/pingmonitor/v$($Object1.ROOT.UPDATEENTRY.VERSION)/Update.xml"

# Version
$Context.CurrentState.Version = $Object2.ROOT.UPDATEENTRY[0].VERSION

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.ROOT.SETUP
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $ReleaseNotes = [System.Text.StringBuilder]::new()
    if ($Object2.ROOT.UPDATEENTRY[0].CHANGE.TYPE -contains 'NewFeature') {
      $ReleaseNotes = $ReleaseNotes.AppendLine('New features:')
      $ReleaseNotes = $ReleaseNotes.AppendLine(($Object2.ROOT.UPDATEENTRY[0].CHANGE.Where({ $_.TYPE -eq 'NewFeature' }).COMMENT | ConvertTo-UnorderedList))
    }
    if ($Object2.ROOT.UPDATEENTRY[0].CHANGE.TYPE -contains 'Improvement') {
      $ReleaseNotes = $ReleaseNotes.AppendLine('Improvements:')
      $ReleaseNotes = $ReleaseNotes.AppendLine(($Object2.ROOT.UPDATEENTRY[0].CHANGE.Where({ $_.TYPE -eq 'Improvement' }).COMMENT | ConvertTo-UnorderedList))
    }
    if ($Object2.ROOT.UPDATEENTRY[0].CHANGE.TYPE -contains 'BugFix') {
      $ReleaseNotes = $ReleaseNotes.AppendLine('Resolved Issues:')
      $ReleaseNotes = $ReleaseNotes.AppendLine(($Object2.ROOT.UPDATEENTRY[0].CHANGE.Where({ $_.TYPE -eq 'BugFix' }).COMMENT | ConvertTo-UnorderedList))
    }
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes.ToString() | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }


  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd '-t#' -o"${InstallerFileExtracted}" $InstallerFile '6.msi' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted '6.msi'
  # AppsAndFeaturesEntries
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      ProductCode   = $TaskUpdate.CandidateState.Installer[0]['ProductCode'] = $InstallerFile2 | Read-ProductCodeFromMsi
      UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromMsi
      InstallerType = 'wix'
    }
  )
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

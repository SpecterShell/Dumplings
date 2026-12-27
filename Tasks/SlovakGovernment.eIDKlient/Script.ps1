param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
}

function Get-ReleaseNotes {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://eidas.minv.sk/download/files/windows/x64/eID_klient_release_notes.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String -match "verzia $([regex]::Escape($Context.CurrentState.Version))") {
        $null = $Object2.ReadLine()
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -match 'Dátum sprístupnenia verzie: (\d{1,2}\W+\d{1,2}\W+20\d{2})') {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'dd.MM.yyyy', $null).ToString('yyyy-MM-dd')
        } elseif ($String -notmatch 'Kontrolný odtlačok inštalačného balíka') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (sk-SK)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'sk-SK'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (sk-SK) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = 'https://eidas.minv.sk/downloadservice/eidklient/windows/eID_klient.msi'
}
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = 'https://eidas.minv.sk/download/files/windows/x64/eID_klient.msi'
}

# Content Length
$Context.CurrentState.ContentLengthX86 = (Invoke-WebRequest -Uri $InstallerX86.InstallerUrl -Method Head).Headers.'Content-Length'[0]
$Context.CurrentState.ContentLengthX64 = (Invoke-WebRequest -Uri $InstallerX64.InstallerUrl -Method Head).Headers.'Content-Length'[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The Content Length is unchanged
if ($Context.CurrentState.ContentLengthX86 -eq $Context.LastState.ContentLengthX86) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (x86)"
  return
}
if ($Context.CurrentState.ContentLengthX64 -eq $Context.LastState.ContentLengthX64) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (x64)"
  return
}

Read-Installer

# Case 4: The Content Length and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 3: The Content Length has changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Content Length and the SHA256 have changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions

param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-FileVersionFromExe
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
}

function Get-ReleaseNotes {
  try {
    $Object4 = Invoke-RestMethod -Uri 'https://www.sqliteexpert.com/v5/sqliteexpert.version.js'

    if ($Object4.Contains($Context.CurrentState.Version.Split('.')[0..2] -join '.')) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($Object4, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object5 = Invoke-WebRequest -Uri 'https://www.sqliteexpert.com/history.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object5.SelectSingleNode("//h3[contains(text(), '$($Context.CurrentState.Version.Split('.')[0..1] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # Remove unnecessary elements
      $Object5.SelectNodes('//i[@class="ion-android-checkbox"]').ForEach({ $_.Remove() })
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Prefix = 'https://www.sqliteexpert.com/download.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

# x86
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('Pers') -and $_.href.Contains('32') } catch {} }, 'First')[0].href
}
$Object2 = Invoke-WebRequest -Uri $InstallerX86.InstallerUrl -Method Head
# Last Modified
$Context.CurrentState.LastModified = $Object2.Headers.'Last-Modified'[0]

# x64
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('Pers') -and $_.href.Contains('64') } catch {} }, 'First')[0].href
}
$Object3 = Invoke-WebRequest -Uri $InstallerX64.InstallerUrl -Method Head
# Last Modified
$Context.CurrentState.LastModifiedX64 = $Object3.Headers.'Last-Modified'[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  Read-Installer
  Get-ReleaseNotes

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
  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The Last Modified is unchanged
if ([datetime]$Context.CurrentState.LastModified -eq [datetime]$Context.LastState.LastModified) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (x86)"
  return
} elseif ([datetime]$Context.CurrentState.LastModified -lt [datetime]$Context.LastState.LastModified) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The last modified datetime from the current state `"$($Context.CurrentState.LastModified)`" is older than the one from the last state `"$($Context.LastState.LastModified)`" (x86)"
  return
}
if ([datetime]$Context.CurrentState.LastModifiedX64 -eq [datetime]$Context.LastState.LastModifiedX64) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (x64)"
  return
} elseif ([datetime]$Context.CurrentState.LastModifiedX64 -lt [datetime]$Context.LastState.LastModifiedX64) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The last modified datetime from the current state `"$($Context.CurrentState.LastModifiedX64)`" is older than the one from the last state `"$($Context.LastState.LastModifiedX64)`" (x64)"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

Get-ReleaseNotes

# Case 4: The Last Modified has changed, but the SHA256 is not
if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Last Modified has changed, but the SHA256 is not'

  Write-DumplingsTaskState -Context $Context
  return
}

# Case 6: The Last Modified, the SHA256 and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 5: The Last Modified and the SHA256 have changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Last Modified and the SHA256 have changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions

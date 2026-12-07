param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe
}

function Get-ReleaseNotes {
  try {
    # ReleaseNotesUrl
    # $Context.CurrentState.Locale += [ordered]@{
    #   Key   = 'ReleaseNotesUrl'
    #   Value = 'https://support.blastiq.com/hc/sections/360008555173'
    # }

    $Object3 = Invoke-WebRequest -Uri 'https://support.blastiq.com/hc/en-us/sections/360008555173-SHOTPlus-Underground' | ConvertFrom-Html

    $ReleaseNotesUrlNode = $Object3.SelectSingleNode("//ul[contains(@class, 'article-list')]//a[@class='article-list-link' and contains(text(), '$($Context.CurrentState.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesUrlNode) {
      # ReleaseNotesUrl
      # $Context.CurrentState.Locale += [ordered]@{
      #   Key   = 'ReleaseNotesUrl'
      #   Value = $ReleaseNotesUrl = Join-Uri 'https://support.blastiq.com/' ($ReleaseNotesUrlNode.Attributes['href'].Value -replace '/en-us/', '/' -replace '(?<=articles/\d+)-.+')
      # }

      $ReleaseNotesUrl = Join-Uri 'https://support.blastiq.com/' ($ReleaseNotesUrlNode.Attributes['href'].Value -replace '/en-us/', '/' -replace '(?<=articles/\d+)-.+')
      $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      # Remove release notes title
      $Object4.SelectSingleNode("//div[@itemprop='articleBody']//dt[@class='release-notes-title']").Remove()
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object4.SelectSingleNode("//div[@itemprop='articleBody']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.blastiq.com/installers/shotplusug/production/shotplusug.installer.production.exe'
}

$Object1 = Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head
# Hash
$Context.CurrentState.Hash = $Object1.Headers.'Content-MD5'[0]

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

# Case 2: The hash is unchanged
if ($Context.CurrentState.Hash -eq $Context.LastState.Hash) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

Get-ReleaseNotes

# Case 5: The hash and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 4: The hash has changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The hash has changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions

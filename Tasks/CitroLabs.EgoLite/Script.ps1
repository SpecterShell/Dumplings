param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
}

$Object1 = Invoke-RestMethod -Uri 'https://update.citrolabs.ai/service/update2' -Method Post -Body (
  @{
    request = @{
      apps         = @(
        @{
          appid       = '{712b23bf-e734-4038-be42-d5736b6d9570}'
          updatecheck = @{ sameversionupdate = $true }
          version     = '0.0.0.0'
        }
      )
      arch         = 'x64'
      os           = @{
        arch     = 'x86_64'
        platform = 'Windows'
        version  = '10.0.22000'
      }
      protocol     = '4.0'
      acceptformat = 'crx3,download,puff,run,xz,zucc'
    }
  } | ConvertTo-Json -Depth 5 -Compress
) -ContentType 'application/json' | Get-EmbeddedJson -StartsFrom ")]}'" | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.response.apps[0].updatecheck.nextversion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://cdn.ego.app/setup/windows/x64/egoliteSetup.exe'
}

$ETag = (Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head).Headers.ETag[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  # ETag
  $Context.CurrentState.ETag = @($ETag)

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

  # ETag
  $Context.CurrentState.ETag = @($ETag)

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The version has changed
$FallbackUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($FallbackUpdate.StatusFlags -join '|') {
  'Updated|Rollbacked' {
    # ETag
    $Context.CurrentState.ETag = @($ETag)

    Read-Installer

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
    return
  }
}

# Case 3: The version and the ETag have not changed
if ($ETag -in $Context.LastState.ETag) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
}

Read-Installer

# Case 4: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

# Case 5: The ETag has changed, but the hash is not
if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag has changed, but the SHA256 is not'

  # ETag
  $Context.CurrentState.ETag = $Context.LastState.ETag + $ETag

  Write-DumplingsTaskState -Context $Context
  return
}

# ETag
$Context.CurrentState.ETag = @($ETag)

# Case 6: Both the ETag and the hash have changed
Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag and the hash have changed'
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true }

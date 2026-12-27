param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://agents.butler.veeam.com/json-rpc.php' -Method Post -Body (
  @{
    id     = 1
    method = 'CheckForUpdates'
    params = @{
      ProductName = 'AgentWindows'
      Version     = $Context.Status.Contains('New') ? '6.1.2.134' : $Context.LastState.Version
    }
  } | ConvertTo-Json -Compress
)

if ($Object1.result.status -eq 'NoUpdates') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object2 = $Object1.result.data | ConvertFrom-Base64 | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object2.UpdateInfo.VeeamUpdates.AgentWindows.releaseFileVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.UpdateInfo.VeeamUpdates.AgentWindows.Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.UpdateInfo.issuetime | Get-Date -AsUTC

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.UpdateInfo.VeeamUpdates.AgentWindows.Description | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'Endpoint\Endpoint\Veeam_B&R_Endpoint_x64.msi' | Out-Host
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'Veeam_B&R_Endpoint_x64.msi'
  # AppsAndFeaturesEntries + ProductCode
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      ProductCode   = $TaskUpdate.CandidateState.Installer[0]['ProductCode'] = $InstallerFile2 | Read-ProductCodeFromMsi
      UpgradeCode   = $InstallerFile2 | Read-UpgradeCodeFromMsi
      InstallerType = 'msi'
    }
  )
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    $Object3 = Invoke-RestMethod -Uri 'https://www.veeam.com/services/veeam/technical-documents?resourceType=resourcetype:techdoc/releasenotes&productId=41'
    $ReleaseNotesUrl = $Object3.payload.products.Where({ $_.productId -eq 41 }, 'First')[0].documentGroups.Where({ $_.resourceType -eq 'resourcetype:techdoc/releasenotes' }, 'First')[0].documents[0].links.html
    if ($ReleaseNotesUrl.Contains($TaskUpdate.CandidateState.Version.Split('.')[0..2] -join '_')) {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object3.payload.products.Where({ $_.productId -eq 41 }, 'First')[0].documentGroups.Where({ $_.resourceType -eq 'resourcetype:techdoc/releasenotes' }, 'First')[0].documents[0].links.html
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

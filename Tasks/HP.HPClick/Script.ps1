param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://support.hp.com/wcc-services/swd-v2/driverDetails?authState=anonymous&template=documentTemplate' -Method Post -Body (
  @{
    productLineCode  = 'GE'
    lc               = 'en'
    cc               = 'us'
    osTMSId          = '1117042031711110499111149613201312551119131'
    osName           = 'Windows 11'
    productSeriesOid = 15550865
  } | ConvertTo-Json -Compress
) -ContentType 'application/json'

# User installer
$Object2 = $Object1.data.softwareTypes.Where({ $_.accordionName -eq 'Software' }, 'First')[0].softwareDriversList[0].latestVersionDriver
$VersionUser = $Object2.version

# Machine installer
$Object3 = $Object1.data.softwareTypes.Where({ $_.accordionName -eq 'IT Advance Installation Package' }, 'First')[0].softwareDriversList[0].latestVersionDriver
$VersionMachine = $Object3.version

if ($VersionUser -ne $VersionMachine) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: User: ${VersionUser}, Machine: ${VersionMachine}"
  return
}

# Version
$Context.CurrentState.Version = $VersionUser

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'user'
  InstallerUrl = $Object2.fileUrl
}
$Context.CurrentState.Installer += $InstallerMachine = [ordered]@{
  Scope        = 'machine'
  InstallerUrl = $Object3.fileUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.versionUpdatedDate.ToUniversalTime()

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.detailInformation.fixesAndEnhancements | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

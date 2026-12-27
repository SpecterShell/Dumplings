param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://portal.perforce.com/s/sfsites/aura?r=3&other.productDownload.getDownloadProductAndAllReleaeses=1' -Method Post -Body @{
  message        = @{
    actions = @(
      @{
        descriptor = 'apex://productDownloadController/ACTION$getDownloadProductAndAllReleaeses'
        params     = @{
          productName = 'Helix Visual Client (P4V)'
        }
        storable   = $true
      }
    )
  } | ConvertTo-Json -Depth 10
  'aura.context' = @{
    mode = 'PROD'
    app  = 'siteforce:communityApp'
  } | ConvertTo-Json -Depth 10
  'aura.token'   = 'null'
} -Headers @{ Origin = 'https://portal.perforce.com' }

# Installer
$Context.CurrentState.Installer += $InstallerWiX = [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $Object1.actions[0].returnValue.releases.Where({ $_.'Platform__c' -eq 'Windows (x64) (MSI)' -and $_.'current__c' }, 'First')[0].'Download_Link__c'
}
$VersionWiX = [regex]::Match($InstallerWiX.InstallerUrl, 'r(\d+(?:\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += $InstallerBurn = [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = $Object1.actions[0].returnValue.releases.Where({ $_.'Platform__c' -eq 'Windows (x64) (EXE)' -and $_.'current__c' }, 'First')[0].'Download_Link__c'
}
$VersionBurn = [regex]::Match($InstallerBurn.InstallerUrl, 'r(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionWiX -ne $VersionBurn) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Inconsistent versions detected: WiX: $VersionWiX, Burn: $VersionBurn"
}

# Version
$Context.CurrentState.Version = $VersionWiX

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$InstallerWiX.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerWiX.InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

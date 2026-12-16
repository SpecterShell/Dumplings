param($Context)

$ExportAppleProducts = Get-DumplingsTaskExport -From '#Apple' -Key 'AppleProducts'

$Object1 = $ExportAppleProducts

$Object2 = $Object1.Products.GetEnumerator().Where({ $_.Value.Contains('ServerMetadataURL') -and $_.Value.ServerMetadataURL.Contains('WINDOWS64_iTunes.smd') })[-1].Value
$Object3 = Invoke-RestMethod -Uri $Object2.Distributions.English

# Version
$Context.CurrentState.Version = $Object3.'installer-gui-script'.choice.'pkg-ref'.Where({ $_.id -eq 'AppleSoftwareUpdate' }, 'First')[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.Packages.GetEnumerator().Where({ $_.URL.Contains('AppleSoftwareUpdate.msi') }, 'First')[0].URL | ConvertTo-Https
}

# # ReleaseTime
# $Context.CurrentState.ReleaseTime = $Object5.PostDate.ToUniversalTime()

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
}

param($Context)

$Prefix = 'https://productstore.clarity.dexcom.com/'
$Object1 = Invoke-RestMethod -Uri $Prefix
$Object2 = $Object1.ListBucketResult.Contents.Where({ $_.Key.EndsWith('.msi') }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object2.Key
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

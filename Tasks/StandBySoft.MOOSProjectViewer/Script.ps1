param($Context)

$Object1 = Invoke-RestMethod -Uri 'http://www.moosprojectviewer.com/version.xml'
$Object2 = $Object1.products.product.Where({ $_.name -eq 'MOOS' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.'viewer-link-windows' | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

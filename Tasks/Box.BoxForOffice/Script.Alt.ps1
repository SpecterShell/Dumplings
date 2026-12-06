param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cdn07.boxcdn.net/BoxForOfficeAutoupdate3.json'

# Version
$Context.CurrentState.Version = $Object1.versions.default.version_name

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $Object1.versions.default.download_url
  ProductCode          = "Box for Office $($Context.CurrentState.Version)"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $Object1.versions.default.custom_metadata.install_executable
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.teach.nl/pad_file.xml'

# Version
$Context.CurrentState.Version = $Object1.XML_DIZ_INFO.Program_Info.Program_Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = $Object1.XML_DIZ_INFO.Web_Info.Download_URLs.Primary_Download_URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = Get-Date -Year $Object1.XML_DIZ_INFO.Program_Info.Program_Release_Year `
      -Month $Object1.XML_DIZ_INFO.Program_Info.Program_Release_Month `
      -Day $Object1.XML_DIZ_INFO.Program_Info.Program_Release_Day `
      -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

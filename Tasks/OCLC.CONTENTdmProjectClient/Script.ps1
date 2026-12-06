param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://help.oclc.org/Metadata_Services/CONTENTdm/Project_Client/Project_Client_overview/Download_the_Project_Client'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'CONTENTdm \(classic version\) Project Client (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

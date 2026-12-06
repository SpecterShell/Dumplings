param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.smarttech.com/_api/SoftwareDownloadTypes?FolderID=%7B68EC019A-56BC-4E16-8464-6463C51D65D0%7D'

for ($i = 1; $i -lt 5; $i++) {
  if ($Object1[0]."WindowsDescription${i}" -eq 'MSI installer') {
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerUrl = $Object1[0]."WindowsLink${i}"
    }
    break
  }
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){3})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

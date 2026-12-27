param($Context)

# Version
Import-DumplingsPlugin 'Installer.MSI'
$RawVersion = [regex]::Match(
  (Get-TempFile -Uri 'https://armmf.adobe.com/arm-manifests/win/AcrobatDCx64Manifest3.msi' | Read-MsiProperty -Query "SELECT FileSequences FROM ProductUpdatesEx WHERE ProductCode='{AC76BA86-1033-FF00-7760-BC15014EA700}'"), # DESC doesn't work here. Assume the latest version comes first.
  '(\d{10})'
).Groups[1].Value
$Context.CurrentState.Version = $RawVersion.Insert(5, '.').Insert(2, '.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://ardownload2.adobe.com/pub/adobe/acrobat/win/AcrobatDC/${RawVersion}/AcroRdrDCx64${RawVersion}_MUI.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

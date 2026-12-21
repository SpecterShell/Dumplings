param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = Get-RedirectedUrl -Uri 'https://www.xmlblueprint.com/update/download-64bit.exe'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SkipMajorMismatch = $TaskUpdate.ShouldSubmit -and ($TaskUpdate.CandidateState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1])
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SkipSubmit:$SkipMajorMismatch
if ($SkipMajorMismatch) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
}

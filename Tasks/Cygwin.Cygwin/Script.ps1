param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://mirrors.kernel.org/sourceware/cygwin/x86_64/setup.ini'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, '(?s)@ cygwin.+?version: (\S+)').Groups[1].Value

$SetupVersion = [regex]::Match($Object1, '(?m)setup-version: (\S+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://cygwin.com/setup/setup-${SetupVersion}.x86.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://cygwin.com/setup/setup-${SetupVersion}.x86_64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if ('Changed' -in $TaskUpdate.StatusFlags -and 'Updated' -notin $TaskUpdate.StatusFlags) {
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -ForceSubmit:($TaskUpdate.ShouldMessage -and -not $TaskUpdate.ShouldSubmit) -SubmissionOptions $SubmissionOptions

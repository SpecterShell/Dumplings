param($Context)

# x86
# $Object1 = Invoke-WebRequest -Uri 'https://storage.googleapis.com/uc_native/stable/win32/ia32/RELEASES' | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1
# x64
Import-DumplingsPlugin 'Source.SquirrelReleases'
$Object2 = Invoke-WebRequest -Uri 'https://storage.googleapis.com/uc_native/stable/win32/x64/RELEASES' | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

# if ($Object1.Version -ne $Object2.Version) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.Version)"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.Version)"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Object2.Version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture  = 'x86'
#   InstallerType = 'exe'
#   InstallerUrl  = 'https://storage.googleapis.com/uc_native/stable/win32/ia32/DialpadMeetingsSetup.exe'
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = 'https://storage.googleapis.com/uc_native/stable/win32/x64/DialpadMeetingsSetup.exe'
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture  = 'x86'
#   InstallerType = 'wix'
#   InstallerUrl  = 'https://storage.googleapis.com/uc_native/stable/win32/ia32/DialpadMeetingsSetup.msi'
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = 'https://storage.googleapis.com/uc_native/stable/win32/x64/DialpadMeetingsSetup.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

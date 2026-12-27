param($Context)

# x86
# $Object1 = Invoke-WebRequest -Uri 'https://desktop-downloads.asana.com/win32_ia32/prod/RELEASES' | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1
# x64
Import-DumplingsPlugin 'Source.SquirrelReleases'
$Object2 = Invoke-WebRequest -Uri 'https://desktop-downloads.asana.com/win32_x64/prod/RELEASES' | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# if ($Object1.Version -ne $Object2.Version) {
#   Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.Version), x64: $($Object2.Version)"
#   return
# }

# Version
$Context.CurrentState.Version = $Object2.Version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = "https://desktop-downloads.asana.com/win32_is32/prod/v$($Context.CurrentState.Version)/AsanaSetup.exe"
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://desktop-downloads.asana.com/win32_x64/prod/v$($Context.CurrentState.Version)/AsanaSetup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

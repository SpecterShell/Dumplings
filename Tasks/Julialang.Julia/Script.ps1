param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://julialang-s3.julialang.org/bin/versions.json' | Read-ResponseContent | ConvertFrom-Json -AsHashtable).GetEnumerator().Where({ $_.Value.stable }) | Sort-Object -Property { [ChunkVersion]($_.Key) } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Name

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.Value.files.Where({ $_.os -eq 'winnt' -and $_.arch -eq 'i686' }, 'First')[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Value.files.Where({ $_.os -eq 'winnt' -and $_.arch -eq 'x86_64' }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

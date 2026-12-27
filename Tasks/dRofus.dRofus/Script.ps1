param($Context)

Import-DumplingsPlugin 'Source.SquirrelReleases'
$Object1 = Invoke-WebRequest -Uri 'https://deploy.drofus.com/stable/RELEASES' | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object -FilterScript { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

$VersionMatches = [regex]::Match($Object1.Filename, '(\d+(?:\.\d+)+)(?:-stable)?(-(\d+))?')

# Version
$Context.CurrentState.Version = "$($VersionMatches.Groups[1].Value).$($VersionMatches.Groups[2].Success ? $VersionMatches.Groups[2].Value : '0')"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = "https://deploy.drofus.com/stable/drofus-setup-$($VersionMatches.Groups[1].Value).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

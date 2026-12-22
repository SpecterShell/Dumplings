param($Context)

$BaseUrl = 'https://downloads.voxpupuli.org/windows/openvox8/'
$IndexHtml = (Invoke-WebRequest -Uri $BaseUrl).Content

$Latest = [regex]::Matches($IndexHtml, 'href="(openvox-agent-(\d+(?:\.\d+)+)-x64\.msi)"') | ForEach-Object {
  [pscustomobject]@{
    FileName = $_.Groups[1].Value
    Version  = $_.Groups[2].Value
  }
} | Sort-Object -Property { [ChunkVersion]$_.Version } -Descending | Select-Object -First 1

# Version
$Context.CurrentState.Version = $Latest.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "$BaseUrl$($Latest.FileName)"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

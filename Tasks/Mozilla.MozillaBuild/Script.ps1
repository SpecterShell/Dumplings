param($Context)

$BaseUrl = 'https://ftp.mozilla.org/pub/mozilla/libraries/win32/'
$Object1 = Invoke-WebRequest -Uri $BaseUrl
$Latest = [regex]::Matches($Object1.Content, 'href="(?:[^"]*/)?(MozillaBuildSetup-(\d+(?:\.\d+)+)\.exe)"') |
  ForEach-Object { [pscustomobject]@{ FileName = $_.Groups[1].Value; Version = $_.Groups[2].Value } } |
  Sort-Object -Property @{ Expression = { [version]($_.Version + $(if ($_.Version -notmatch '\.') { '.0' } else { '' })) } } -Descending |
  Select-Object -First 1

# Version
$Context.CurrentState.Version = $Latest.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "$BaseUrl$($Latest.FileName)"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

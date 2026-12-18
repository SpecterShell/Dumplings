param($Context)

$Page = Invoke-WebRequest -Uri 'https://acondigital.com/products/acoustica'

$Found = [regex]::Matches($Page.Content, 'https://downloads\.acondigital\.com/Acoustica_Win(64|32)_(\d+)_(\d+)_(\d+)\.exe') |
  ForEach-Object {
    [pscustomobject]@{
      Bit     = $_.Groups[1].Value
      Version = "$($_.Groups[2].Value).$($_.Groups[3].Value).$($_.Groups[4].Value)"
      Url     = $_.Value
    }
  } | Group-Object Url | ForEach-Object { $_.Group[0] }

$X64 = @($Found | Where-Object Bit -EQ '64' | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1)[0]
$X86 = @($Found | Where-Object Bit -EQ '32' | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1)[0]
if (-not $X64 -or -not $X86) { throw 'Expected versioned Acoustica Win64 and Win32 download URLs.' }
if ($X64.Version -ne $X86.Version) {
  throw "Architecture builds differ: x64 $($X64.Version), x86 $($X86.Version)."
}

# Version
$Context.CurrentState.Version = $X64.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64.Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = $X86.Url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

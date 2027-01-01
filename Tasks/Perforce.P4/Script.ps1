param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://ftp.perforce.com/perforce/').Content
$ReleaseDirs = [regex]::Matches($Object1, 'href="(r(\d+)\.(\d+)/)"') |
  Sort-Object -Property { [int]$_.Groups[2].Value }, { [int]$_.Groups[3].Value } -Descending |
  ForEach-Object { $_.Groups[1].Value.TrimEnd('/') }

$InstallerUrl = $null
foreach ($Dir in $ReleaseDirs) {
  $CandidateUrl = "https://ftp.perforce.com/perforce/${Dir}/bin.ntx64/p4.exe"
  try {
    $null = Invoke-WebRequest -Uri $CandidateUrl -Method Head
    $InstallerUrl = $CandidateUrl
    break
  } catch {
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode.value__ -eq 404) {
      continue
    }
    throw
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

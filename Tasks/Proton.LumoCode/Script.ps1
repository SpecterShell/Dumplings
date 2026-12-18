param($Context)

$LatestVersion = (Invoke-RestMethod -Uri 'https://lumo.protondownload.com/code/latest/VERSION').Trim()
$LatestSha256 = ((Invoke-RestMethod -Uri 'https://lumo.protondownload.com/code/latest/lumo-x86_64-pc-windows-msvc.zip.sha256').Trim() -split '\s+')[0]

$ResolvedVersion = $null
$ResolvedUrl = $null
if ($LatestVersion -match '^(\d+\.\d+)\.(\d+)$') {
  $MajorMinor = $Matches[1]
  for ($Patch = [int]$Matches[2]; $Patch -ge 0; $Patch--) {
    $CandidateVersion = "${MajorMinor}.${Patch}"
    $CandidateUrl = "https://lumo.protondownload.com/code/$CandidateVersion/lumo-x86_64-pc-windows-msvc.zip"
    $HeadResponse = Invoke-WebRequest -Uri $CandidateUrl -Method Head -SkipHttpErrorCheck
    if ($HeadResponse.StatusCode -eq 200) {
      $CandidateSha256 = $null
      try {
        $CandidateSha256 = ((Invoke-RestMethod -Uri "$CandidateUrl.sha256").Trim() -split '\s+')[0]
      } catch {
        $CandidateSha256 = $null
      }
      if ($CandidateVersion -eq $LatestVersion -or [string]::IsNullOrWhiteSpace($LatestSha256) -or [string]::IsNullOrWhiteSpace($CandidateSha256) -or $CandidateSha256 -ieq $LatestSha256) {
        $ResolvedVersion = $CandidateVersion
        $ResolvedUrl = $CandidateUrl
        break
      }
    }
  }
} else {
  $CandidateUrl = "https://lumo.protondownload.com/code/$LatestVersion/lumo-x86_64-pc-windows-msvc.zip"
  $HeadResponse = Invoke-WebRequest -Uri $CandidateUrl -Method Head -SkipHttpErrorCheck
  if ($HeadResponse.StatusCode -eq 200) {
    $ResolvedVersion = $LatestVersion
    $ResolvedUrl = $CandidateUrl
  }
}

if (-not $ResolvedVersion) {
  throw "Unable to locate a published Windows x64 archive for Lumo Code (latest VERSION: $LatestVersion)."
}

# Version
$Context.CurrentState.Version = $ResolvedVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $ResolvedUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

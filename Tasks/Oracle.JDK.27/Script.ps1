param($Context)

$Uri = 'https://download.oracle.com/java/27/latest/jdk-27_windows-x64_bin.msi'
$RawLatestSha = (Invoke-RestMethod -Uri "${Uri}.sha256").Trim()
if ($RawLatestSha -cnotmatch '\A[a-fA-F0-9]{64}\z') {
  throw "Oracle checksum sidecar '${Uri}.sha256' did not return a valid 64-hex SHA-256."
}
$InstallerSha256 = $RawLatestSha.ToUpperInvariant()

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Uri
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Key                 = 'installer'
  Validator           = 'Value'
  ValidatorValue      = $InstallerSha256
  Verification        = [ordered]@{
    ExpectedHash      = $InstallerSha256
    ChecksumAlgorithm = 'SHA256'
    Mode              = 'Enforce'
  }
  ReadVersion         = { param($Path, $Installer) Import-DumplingsPlugin 'Installer.MSI'; $Path | Read-ProductVersionFromMsi }
  ResolveInstallerUrl = {
    param($Version, $RealVersion, $Installer, $Path)
    $ShortVersion = $Version -replace '(\.0)+$'
    $ArchiveUrl = "https://download.oracle.com/java/27/archive/jdk-${ShortVersion}_windows-x64_bin.msi"
    try {
      $RawArchiveSha = (Invoke-RestMethod -Uri "${ArchiveUrl}.sha256").Trim()
    } catch {
      $StatusCode = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
      if ($StatusCode -in 404, 410) {
        return [ordered]@{ InstallerUrl = $ArchiveUrl }
      }
      throw
    }
    if ($RawArchiveSha -cnotmatch '\A[a-fA-F0-9]{64}\z') {
      throw "Oracle archive checksum sidecar '${ArchiveUrl}.sha256' did not return a valid 64-hex SHA-256."
    }
    $ArchiveSha256 = $RawArchiveSha.ToUpperInvariant()
    return [ordered]@{
      InstallerUrl                            = $ArchiveUrl
      Verification                            = [ordered]@{
        ExpectedHash      = $ArchiveSha256
        ChecksumAlgorithm = 'SHA256'
        Mode              = 'Enforce'
      }
      ReuseProbeOnMatchingDestinationChecksum = $true
    }
  }
} -AllowRollback
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

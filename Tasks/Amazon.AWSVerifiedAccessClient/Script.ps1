param($Context)

$Uri1 = 'https://d1wo6wuaox5vq3.cloudfront.net/windows-x86_64/latest/ConnectivityClientInstaller.msi'

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Uri1
}

$TrackingOptions = [ordered]@{
  Validator           = 'ETag'
  NotifyOnChanged     = $false
  ReadVersion         = { param($Path, $Installer) Import-DumplingsPlugin 'Installer.MSI'; $Path | Read-ProductVersionFromMsi }
  ResolveInstallerUrl = {
    param($Version, $RealVersion, $Installer, $Path)
    $ArchiveUrl = "https://d1wo6wuaox5vq3.cloudfront.net/windows-x86_64/${Version}/ConnectivityClientInstaller.msi"
    try {
      $null = Invoke-WebRequest -Uri $ArchiveUrl -Method Head
      return $ArchiveUrl
    } catch {
      $StatusCode = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
      if ($StatusCode -in 404, 410) {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${ArchiveUrl} doesn't exist (HTTP $StatusCode), fallback to ${Uri1}"
        return $null
      }
      throw
    }
  }
}

if ($Context.LastState -and -not $Context.LastState.Contains('InstallerTracking')) {
  $Entry = [ordered]@{ Architecture = 'x64' }
  if ($Context.LastState.Contains('ETag') -and @($Context.LastState['ETag']).Count -gt 0) {
    $Entry['Validator'] = 'ETag'
    $Entry['Values'] = @($Context.LastState['ETag'])
  }
  if ($Context.LastState.Contains('InstallerSha256') -and $Context.LastState['InstallerSha256'] -is [string] -and $Context.LastState['InstallerSha256'] -cmatch '\A[a-fA-F0-9]{64}\z') {
    $Entry['Sha256'] = $Context.LastState['InstallerSha256'].ToUpperInvariant()
  }
  if ($Context.LastState.Contains('Mode') -and $Context.LastState['Mode'] -is [bool]) {
    $Entry['Promoted'] = [bool]$Context.LastState['Mode']
  }
  if ($Entry.Count -gt 1) { $TrackingOptions['LegacyBaseline'] = @($Entry) }
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking $TrackingOptions -AllowRollback
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

param($Context)

$Uri1 = 'https://cdn.freedom.to/installers/FreedomSetup.exe'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Uri1
}

$TrackingOptions = [ordered]@{
  Key                   = 'installer'
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  NotifyOnChanged       = $false
  ReadVersion           = { param($Path, $Installer) $Path | Read-ProductVersionFromExe }
  ResolveInstallerUrl   = {
    param($Version, $RealVersion, $Installer, $Path)
    $ArchiveUrl = "https://cdn.freedom.to/installers/win/FreedomSetup-${Version}.exe"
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
  $Entry = [ordered]@{ Key = 'installer' }
  if ($Context.LastState.Contains('LastModified') -and -not [string]::IsNullOrWhiteSpace([string]$Context.LastState['LastModified'])) {
    $Entry['Validator'] = 'LastModified'
    $Entry['Values'] = @($Context.LastState['LastModified'])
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
if ($Result.NeedsMetadata) {
  $Result.CandidateState.Installer[0]['ProductCode'] = "Freedom $($Result.CandidateState.Version)"
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

param($Context)

$LatestVersion = [string]$Context.LastState.Version
$Lookup = @{
  channel        = 'stable'
  platform       = 'windows_arm64'
  currentVersion = $LatestVersion ? $LatestVersion : '10.24.26'
}
$Request = @{
  Uri                = 'https://dl.pstmn.io/update/status'
  Method             = 'Get'
  Body               = $Lookup
  StatusCodeVariable = 'StatusCode'
  ErrorAction        = 'Stop'
}
$Response = Invoke-RestMethod @Request
if ($StatusCode -eq 204) {
  if ($LatestVersion -and (Resume-DumplingsTaskSubmission -Context $Context -SourceVersion $LatestVersion -InstallerUrl "https://dl.pstmn.io/download/version/$LatestVersion/$($Lookup.platform)")) { return }
  if (!$Global:DumplingsPreference.Force) {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "Postman reported no update from $($Lookup.currentVersion)"
    return
  }

  $PreviousCursor = if ($LatestVersion) { Get-DumplingsTaskPreviousCursor -Context $Context }
  if ($PreviousCursor -isnot [string] -or [string]::IsNullOrWhiteSpace($PreviousCursor) -or [ChunkVersion]$PreviousCursor -ge [ChunkVersion]$LatestVersion) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Cannot force Postman discovery without an earlier saved source cursor'
    return
  }

  $Lookup.currentVersion = $PreviousCursor
  $Response = Invoke-RestMethod @Request
  if ($StatusCode -eq 204) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Postman returned no release from the previous cursor $PreviousCursor"
    return
  }
}

$Version = [string]$Response.version
if ([string]::IsNullOrWhiteSpace($Version) -or [string]::IsNullOrWhiteSpace($Response.url)) {
  throw 'The Postman update response did not include a version and installer URL.'
}
# Force bypasses the framework's version comparison, not the accepted source baseline.
if ($LatestVersion -and [ChunkVersion]$Version -lt [ChunkVersion]$LatestVersion) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Ignoring Postman rollback from $LatestVersion to $Version"
  return
}

$Context.CurrentState.Version = $Version
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Response.url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.SourceInputCursor = $Lookup.currentVersion
  $null = Register-DumplingsTaskIce -Context $Context -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion    = $Version
    SourceVersion     = $Version
    PackageLocale     = $Context.Config.Ice.Locale
  } -Lookup $Lookup -Response $Response
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update -CurrentState $Context.CurrentState -RecoverableSubmission

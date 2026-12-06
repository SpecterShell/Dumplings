param($Context)

# x64 user
$Latest = [string]$Context.LastState.Version
$Headers = @{
  'ide-version' = $Latest ? $Latest : '2025.9.5'
  'ide-type'    = 'CatPaw'
  'tenant'      = '5282fa6645'
}
$Request = @{
  Uri                = 'https://catpaw.meituan.com/api/ide/update/api/update/win32-x64-user/stable/latest'
  Headers            = $Headers
  StatusCodeVariable = 'StatusCode'
  ErrorAction        = 'Stop'
}
$Object1 = Invoke-RestMethod @Request

if ($StatusCode -eq 204) {
  if (!$Global:DumplingsPreference['Force']) {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "No CatPaw update from $($Headers['ide-version'])"
    return
  }
  $Previous = if ($Latest) { Get-DumplingsTaskPreviousCursor -Context $Context }
  $ParsedPrevious = $null
  if (![version]::TryParse($Previous, [ref]$ParsedPrevious) -or $ParsedPrevious -ge [version]$Latest) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Cannot force CatPaw discovery without an earlier saved source version'
    return
  }
  $Headers['ide-version'] = $Previous
  $Object1 = Invoke-RestMethod @Request
  if ($StatusCode -eq 204) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No CatPaw release from the previous cursor $Previous"
    return
  }
}

$Version = [string]$Object1.productVersion
$InstallerUrl = [string]$Object1.url
$ParsedVersion = $null
if ($StatusCode -ne 200 -or ![version]::TryParse($Version, [ref]$ParsedVersion)) {
  throw 'CatPaw did not return a valid release version.'
}
if ($Latest -and $ParsedVersion -lt [version]$Latest) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Ignoring CatPaw rollback from $Latest to $Version"
  return
}
if ($InstallerUrl -cnotmatch "^https://s3plus\.meituan\.net/catpaw-external-resources/ide/win32-x64/stable/$([regex]::Escape($Version))/[A-Za-z0-9._-]+\.exe(?:\?[^#]*)?$") {
  throw "CatPaw did not return a stable x64 installer URL for $Version."
}
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.SourceInputCursor = if ([version]$Headers['ide-version'] -lt $ParsedVersion) { $Headers['ide-version'] }
  elseif ($Latest) { Get-DumplingsTaskPreviousCursor -Context $Context }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

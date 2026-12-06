param($Context)

$Latest = [string]$Context.LastState.Version
$LatestCursor = [string]$Context.LastState.VersionHash
$Cursor = $LatestCursor ? $LatestCursor : '507dabb43c68dc48d32ba20158801b2f94aa7c2b'
if ($Cursor -notmatch '^[0-9a-f]{40}$') { throw 'The saved OOMOL Studio build cursor is invalid.' }
$Uri = 'https://update.oomol.com/api/update/win32-x64-user/stable/'
$Object1 = Invoke-RestMethod -Uri "$Uri$Cursor" -StatusCodeVariable 'StatusCode' -ErrorAction Stop

if ($StatusCode -eq 204) {
  if (!$Global:DumplingsPreference['Force']) {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "No OOMOL Studio update from $Cursor"
    return
  }
  $Previous = if ($Latest -and $LatestCursor) { Get-DumplingsTaskPreviousCursor -Context $Context -CursorField VersionHash }
  if (!$Previous -or $Previous -notmatch '^[0-9a-f]{40}$' -or $Previous -ieq $LatestCursor) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Cannot force OOMOL Studio discovery without a distinct saved build cursor'
    return
  }
  $Cursor = $Previous
  $Object1 = Invoke-RestMethod -Uri "$Uri$Cursor" -StatusCodeVariable 'StatusCode' -ErrorAction Stop
  if ($StatusCode -eq 204) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No OOMOL Studio release from the previous cursor $Cursor"
    return
  }
}

$Version = [string]$Object1.productVersion
$ParsedVersion = $null
if ($StatusCode -ne 200 -or ![version]::TryParse($Version, [ref]$ParsedVersion) -or $Object1.version -notmatch '^[0-9a-f]{40}$' -or
    $Object1.sha256hash -notmatch '^[0-9a-f]{64}$' -or [string]::IsNullOrWhiteSpace($Object1.url)) {
  throw 'OOMOL Studio did not return a complete, hashed release.'
}
if ($Latest) {
  $Comparison = $ParsedVersion.CompareTo([version]$Latest)
  $SavedHash = $Context.LastState.Installer[0].InstallerSha256
  if ($Comparison -lt 0 -or ($Comparison -eq 0 -and (($LatestCursor -and $Object1.version -ine $LatestCursor) -or
      ($SavedHash -and $Object1.sha256hash -ine $SavedHash)))) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Ignoring older or inconsistent OOMOL Studio release $Version"
    return
  }
}
$Context.CurrentState.Version = $Version

# VersionHash
$Context.CurrentState.VersionHash = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  Scope           = 'user'
  InstallerUrl    = $Object1.url | ConvertTo-UnescapedUri
  InstallerSha256 = $Object1.sha256hash.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.SourceInputCursor = if ($Cursor -ine $Object1.version) { $Cursor }
  elseif ($LatestCursor) { Get-DumplingsTaskPreviousCursor -Context $Context -CursorField VersionHash }
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.timestamp | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $VersionPattern = "(?<![\d.])$([regex]::Escape($Version))(?![\d.])"
    $Object2 = Invoke-RestMethod -Uri 'https://oomol.com/updates/rss.xml' | Where-Object -FilterScript { $_.title.'#cdata-section' -match $VersionPattern } | Select-Object -First 1

    if ($Object2) {
      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2.link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

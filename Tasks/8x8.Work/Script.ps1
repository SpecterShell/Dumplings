param($Context)

$Latest = [string]$Context.LastState.Version
$LatestCursor = [string]$Context.LastState.FullVersion
$Cursor = $LatestCursor ? $LatestCursor : 'v0.0.0-0-0'
$Uri = 'https://cloud8.8x8.com/vos-update/public/api/v2/asset?application=work&channel=GA&platform=win32_x64&version='
$CursorPattern = '^v((\d+\.\d+)(?:\.\d+)+)-(\d+)-(?:g[0-9a-f]+|0)$'
if ($Cursor -cnotmatch $CursorPattern) { throw 'The saved 8x8 Work build cursor is invalid.' }
$Object1 = Invoke-RestMethod -Uri "$Uri$Cursor" -StatusCodeVariable 'StatusCode' -ErrorAction Stop

if ($StatusCode -eq 204) {
  if (!$Global:DumplingsPreference['Force']) {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "No 8x8 Work update from $Cursor"
    return
  }
  $Previous = if ($Latest -and $LatestCursor) { Get-DumplingsTaskPreviousCursor -Context $Context -CursorField FullVersion }
  if (!$Previous -or $Previous -cnotmatch $CursorPattern -or $Previous -ceq $LatestCursor) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Cannot force 8x8 Work discovery without a distinct saved build cursor'
    return
  }
  $Cursor = $Previous
  $Object1 = Invoke-RestMethod -Uri "$Uri$Cursor" -StatusCodeVariable 'StatusCode' -ErrorAction Stop
  if ($StatusCode -eq 204) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No 8x8 Work release from the previous cursor $Cursor"
    return
  }
}

$VersionMatches = [regex]::Match([string]$Object1.version, $CursorPattern)
if ($StatusCode -ne 200 -or !$VersionMatches.Success) { throw '8x8 Work did not return a valid build version.' }
$Version = "$($VersionMatches.Groups[1].Value).$($VersionMatches.Groups[3].Value)"
if ($Latest) {
  $Comparison = ([ChunkVersion]$Version).CompareTo([ChunkVersion]$Latest)
  if ($Comparison -lt 0 -or ($Comparison -eq 0 -and $LatestCursor -and $Object1.version -cne $LatestCursor)) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Ignoring older or inconsistent 8x8 Work build $($Object1.version) for $Latest"
    return
  }
}

# Version
$Context.CurrentState.Version = $Version

# RealVersion
$Context.CurrentState.RealVersion = $VersionMatches.Groups[1].Value

# FullVersion
$Context.CurrentState.FullVersion = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = "https://work-desktop-assets.8x8.com/prod-publish/ga/work-64-exe-v$($VersionMatches.Groups[1].Value)-$($VersionMatches.Groups[3].Value).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = "https://work-desktop-assets.8x8.com/prod-publish/ga/work-64-msi-v$($VersionMatches.Groups[1].Value)-$($VersionMatches.Groups[3].Value).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.SourceInputCursor = if ($Cursor -cne $Object1.version) { $Cursor }
  elseif ($LatestCursor) { Get-DumplingsTaskPreviousCursor -Context $Context -CursorField FullVersion }
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.pub_date, 'M/d/y, h:m tt', (Get-Culture -Name 'en-US')) | ConvertTo-UtcDateTime -Id 'UTC'

    # Only parse version for major updates
    if (-not $Context.Status.Contains('New') -or $VersionMatches.Groups[2].Value -ne ($Context.LastState.Version.Split('.')[0..1] -join '.')) {
      $Object2 = Invoke-WebRequest -Uri 'https://docs.8x8.com/8x8WebHelp/8x8-work-for-desktop/Content/workd/what-is-new.htm' | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@id='mc-main-content']/h1[contains(., '$($VersionMatches.Groups[2].Value)')]")
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'hr'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'Eudic' -Value $OldReleases

$Latest = [string]$Context.LastState.Version
$Cursor = $Latest ? $Latest : '13.0.0'
if ($Cursor -notmatch '^\d+(?:\.\d+){2,3}$') { throw 'The saved Eudic release cursor is invalid.' }
$Headers = @{ EudicUserAgent = "/eusoft_eudic_en_win32/$Cursor//" }
$Request = @{
  Uri                = 'https://api.frdic.com/api/v2/appsupport/checkversion'
  Headers            = $Headers
  StatusCodeVariable = 'StatusCode'
  ErrorAction        = 'Stop'
}
$Object1 = Invoke-RestMethod @Request

$Force = [bool]$Global:DumplingsPreference['Force']
if ($StatusCode -eq 204) {
  if (!$Force) {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "No Eudic update from $Cursor"
    return
  }
  $Previous = if ($Latest) { Get-DumplingsTaskPreviousCursor -Context $Context }
  $ParsedPrevious = $null
  if (![version]::TryParse($Previous, [ref]$ParsedPrevious) -or $ParsedPrevious -ge [version]$Latest) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Cannot force Eudic discovery without an earlier saved source version'
    return
  }
  $Cursor = $Previous
  $Headers.EudicUserAgent = "/eusoft_eudic_en_win32/$Cursor//"
  $Object1 = Invoke-RestMethod @Request
  if ($StatusCode -eq 204) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No Eudic release from the previous cursor $Cursor"
    return
  }
}

$Version = [string]$Object1.version
$ParsedVersion = $null
$Installer = $null
if ($StatusCode -ne 200 -or ![version]::TryParse($Version, [ref]$ParsedVersion) -or
    ![uri]::TryCreate([string]$Object1.url, [UriKind]::Absolute, [ref]$Installer) -or
    $Installer.Scheme -ne 'https' -or $Installer.Host -notin 'static.frdic.com', 'static.eudic.net' -or
    $Installer.AbsolutePath -cnotmatch '^/pkg/update_en_win32(?:_[a-zA-Z0-9]+)?\.exe$' -or
    $Installer.Query -cnotmatch "(?:\?|&)v=$([regex]::Escape($Version))(?:&|$)") {
  throw 'Eudic did not return a matching Windows release object.'
}
if ($Force -and $Latest -and $ParsedVersion -lt [version]$Latest) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Ignoring Eudic rollback from $Latest to $Version in force mode"
  return
}
if ($Force -and $Version -ceq $Latest -and $OldReleases.Contains($Version)) {
  # The catalog already has the consumer's exact key. Do not rewrite its metadata from a replay.
  return
}

# Installer
$Context.CurrentState.Version = $Version
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck -Force:$false
if ($HistoryUpdate.NeedsMetadata -or 'Rollbacked' -in $HistoryUpdate.StatusFlags -or ($Force -and $Version -ceq $Latest)) {
  if ($HistoryUpdate.NeedsMetadata) {
    $Context.SourceInputCursor = if ([version]$Cursor -lt $ParsedVersion) { $Cursor }
    elseif ($Latest) { Get-DumplingsTaskPreviousCursor -Context $Context }
  }
  # ReleaseTime
  $Context.CurrentState.ReleaseTime = $Object1.publish_date | Get-Date -Format 'yyyy-MM-dd'

  # ReleaseNotes (zh-CN)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'zh-CN'
    Key    = 'ReleaseNotes'
    Value  = $ReleaseNotesCN = $Object1.info | Split-LineEndings | Select-Object -Skip 1 | Format-Text
  }
  $OldReleases[$Version] = [ordered]@{
    ReleaseTime    = $Context.CurrentState.ReleaseTime
    ReleaseNotesCN = $ReleaseNotesCN
  }
  if ($Global:DumplingsPreference['EnableWrite'] -and !$Global:DumplingsPreference['Dry']) {
    $OldReleases | ConvertTo-Yaml -OutFile $OldReleasesPath -Force
  }
}
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  { $_ -match 'Changed' -and $_ -notmatch 'Updated|Rollbacked' } {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    if (-not $OldReleases.Contains($Context.CurrentState.Version)) {
      Send-DumplingsTaskMessage -Context $Context -FollowLog
    }
  }
  { $_ -match 'Rollbacked' -and -not $OldReleases.Contains($Context.CurrentState.Version) } {
    Show-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
}

Publish-DumplingsTaskExport -Key 'Eudic' -Value $OldReleases
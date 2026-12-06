param($Context)

$Latest = [string]$Context.LastState.Version
$Query = @{
  apiv       = '1'
  v          = $Latest ? $Latest : '3.4.748'
  BUILD_TYPE = 'FULL'
  LICENSE_ID = '0'
  INSTALL_ID = ''
  PARTNER_ID = ''
  user_agent = ''
}
$Request = @{
  Uri         = 'https://api-eu-north-1.protect.glasswire.com/api/v1.1/agent/update/check'
  Body        = $Query
  ErrorAction = 'Stop'
}
$Object1 = Invoke-RestMethod @Request

if ($Object1.update.status -eq 0) {
  if (!$Global:DumplingsPreference['Force']) {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "No GlassWire update from $($Query.v)"
    return
  }
  $Previous = if ($Latest) { Get-DumplingsTaskPreviousCursor -Context $Context }
  $ParsedPrevious = $null
  if (![version]::TryParse($Previous, [ref]$ParsedPrevious) -or $ParsedPrevious -ge [version]$Latest) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'Cannot force GlassWire discovery without an earlier saved source version'
    return
  }
  $Query.v = $Previous
  $Object1 = Invoke-RestMethod @Request
  if ($Object1.update.status -eq 0) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No GlassWire release from the previous cursor $Previous"
    return
  }
}

# Version
$Version = $Object1.update.version -join '.'
$ParsedVersion = $null
if (![version]::TryParse($Version, [ref]$ParsedVersion)) { throw 'GlassWire did not return a valid release version.' }
if ($Latest -and $ParsedVersion -lt [version]$Latest) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Ignoring GlassWire rollback from $Latest to $Version"
  return
}
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://download.glasswire.com/f/glasswire-setup-$($Context.CurrentState.Version)-full.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.SourceInputCursor = if ([version]$Query.v -lt $ParsedVersion) { $Query.v }
  elseif ($Latest) { Get-DumplingsTaskPreviousCursor -Context $Context }
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl -UserAgent $DumplingsBrowserUserAgent

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.glasswire.com/changes/' | ConvertFrom-Html

    $VersionPattern = "(?<![\d.])$([regex]::Escape($Version))(?![\d.])"
    $ReleaseNotesTitleNode = $Object2.SelectNodes('//h3').Where({ $_.InnerText -match $VersionPattern }, 'First')[0]
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) {
        if (-not $Node.HasClass('download-link') -and -not $Node.HasClass('hash')) {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

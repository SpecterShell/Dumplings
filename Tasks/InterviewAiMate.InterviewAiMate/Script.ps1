param($Context)

function Get-InterviewAiMateReleaseNote {
  param([string]$Uri, [string]$Version)

  $Document = Invoke-WebRequest -Uri $Uri | ConvertFrom-Html
  $Article = $Document.SelectSingleNode('//article[@data-current-release-entry]')
  if (-not $Article) { return $null }

  $Marker = $Article.SelectSingleNode('./header/p')
  if (-not $Marker -or $Marker.InnerText.Trim() -ne "v$Version") { return $null }

  $Body = $Article.SelectSingleNode('./div')
  $Lines = @(
    $Body.SelectSingleNode('./h3') | Get-TextContent
    $Body.SelectSingleNode('./p[1]') | Get-TextContent
    $Body.SelectSingleNode('./p[2]') | Get-TextContent
  )
  $ListNode = $Body.SelectSingleNode('./ol')
  if ($ListNode) {
    for ($Item = $ListNode.ChildNodes[0]; $Item; $Item = $Item.NextSibling) {
      if ($Item.Name -ne 'li') { continue }
      $Category = $Item.SelectSingleNode('./span[2]') | Get-TextContent
      $Text = $Item.SelectSingleNode('./span[3]') | Get-TextContent
      $Lines += "- ${Category}: ${Text}"
    }
  }

  return (($Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n") | Format-Text
}

$Feed = Invoke-DumplingsTaskSource
$FeedPrefix = $Context.Config.Source.Options.Uri -replace 'latest\.yml$', ''

# Version
$Version = $Feed.Version
$Context.CurrentState.Version = $Version

# Installer
$SetupFile = $Feed.Files.Where({ $_.Url -like '*.exe' }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri $FeedPrefix $SetupFile.Url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    if ($Feed.ReleaseDate) {
      $Update.CandidateState.ReleaseTime = if ($Feed.ReleaseDate -is [datetime]) {
        $Feed.ReleaseDate.ToUniversalTime()
      } else {
        [datetime]::Parse([string]$Feed.ReleaseDate, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Target in @(
    [ordered]@{ Locale = 'en-US'; Uri = 'https://interviewaimate.com/releases' }
    [ordered]@{ Locale = 'zh-CN'; Uri = 'https://interviewaimate.com/zh/releases' }
  )) {
    try {
      # ReleaseNotesUrl
      $Update.CandidateState.Locale += [ordered]@{
        Locale = $Target.Locale
        Key    = 'ReleaseNotesUrl'
        Value  = $Target.Uri
      }

      # ReleaseNotes
      $ReleaseNotes = Get-InterviewAiMateReleaseNote -Uri $Target.Uri -Version $Version
      if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($($Target.Locale)) for version $Version"
        continue
      }
      $Update.CandidateState.Locale += [ordered]@{
        Locale = $Target.Locale
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

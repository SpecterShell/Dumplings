param($Context)

# ByteDance.Feishu
#
# The download API states the installers the publisher serves for each architecture, and the
# changelog article keeps one tab per year whose monthly sections carry the notes of the release
# lines that shipped that month. A note that merely mentions the version is not a title, so the
# entry of a line is read from the block that links the article of its line to the line that dates
# it rather than from a lookup of the text that names the version.

function ConvertTo-FeishuReleaseTag {
  <#
  .SYNOPSIS
    Convert a version to the tag the changelog article titles a release line with
  .DESCRIPTION
    The article titles the entry of a line with V and the major and minor numbers of the version, so
    a version converts to that tag before the article is read.
  .PARAMETER Version
    The version to convert
  .OUTPUTS
    The V prefix and the major and minor numbers of the version, joined by dots.
  #>
  param (
    [Parameter(Position = 0, Mandatory)]
    [string]$Version
  )

  $ParsedVersion = [version]$Version
  # Version.ToString(2) states the major and minor numbers rather than the whole version.
  'V{0}' -f $ParsedVersion.ToString(2)
}

function Get-FeishuReleaseNote {
  <#
  .SYNOPSIS
    Read the notes of one release line from the changelog article
  .DESCRIPTION
    The article keeps one tab per year, and a tab is split into the section of each month. A section
    can carry several entries, so the entry of a release line starts at the block that titles the
    line and ends at the line that dates the entry. The title links the article that documents the
    line, so Href keeps the address the publisher gives that article and Url states the canonical
    address of it, because the publisher's own address carries a locale that changes with the
    language the article is read in.
  .PARAMETER Locale
    The locale of the article to read
  .PARAMETER Version
    The version whose release line to read
  .OUTPUTS
    An object with Notes, Url and Href, or nothing when the article documents no such line.
  #>
  param (
    [Parameter(Position = 0, Mandatory)]
    [string]$Locale,
    [Parameter(Position = 1, Mandatory)]
    [string]$Version
  )

  $ReleaseTag = ConvertTo-FeishuReleaseTag $Version
  $TabSet = ((Invoke-WebRequest -Uri "https://www.feishu.cn/hc/${Locale}/articles/360043073734" -OperationTimeoutSeconds 45 -ErrorAction Stop).Content | Get-EmbeddedJson -StartsFrom 'window._templateValue = ' | ConvertFrom-Json -AsHashtable).GetEnumerator().Where({ $_.Value -is [array] -and $_.Value.Where({ $_ -is [hashtable] -and $_.Contains('tabName') }) }, 'First')
  if (-not $TabSet) { return }

  foreach ($Tab in $TabSet[0].Value) {
    if (-not ($Tab.Contains('html') -and $Tab.html.Contains('html') -and $Tab.html.html.Contains($ReleaseTag))) { continue }
    # The article renders a node for each line, and the list of an entry is a node of its own beside
    # the lines rather than inside one of them, so the entry is read from the rendered nodes.
    $Nodes = @(($Tab.html.html | ConvertFrom-Html).SelectNodes('//div[contains(@class, "heraAdit-renderContainer")]/div/*'))
    if ($Nodes.Count -eq 0) { continue }

    # A note that merely mentions the version is not a title, so the title is the link the publisher
    # gives the line.
    $TitleIndex = -1
    $Title = $null
    for ($Index = 0; $Index -lt $Nodes.Count; $Index++) {
      $Title = @($Nodes[$Index].SelectNodes('.//a[@href]') | Where-Object -FilterScript { $_ -and ($_.InnerText -replace '\s+', ' ').Trim() -match "^[^\w]*$([regex]::Escape($ReleaseTag))(?![0-9.])" }) | Select-Object -First 1
      if ($Title) {
        $TitleIndex = $Index
        break
      }
    }
    if ($TitleIndex -lt 0) { continue }

    $NoteNodes = @(
      for ($Index = $TitleIndex + 1; $Index -lt $Nodes.Count; $Index++) {
        $Text = ($Nodes[$Index].InnerText -replace '\s+', ' ').Trim()
        if ([string]::IsNullOrWhiteSpace($Text)) { continue }
        # An entry closes with the line that dates it, the rule that follows it, or the title of the
        # next one.
        if ($Text -match '^(?:发布于|更新于|Updated|Released)(?=[\s\d]|$)' -or $Text -match "^[^\w]*V\d+\.\d+(?![0-9.])") { break }
        # The page dates an entry by month or day, and the date may carry the 更新 suffix.
        $DateText = $Text -replace '\s*更新$', ''
        $EntryDate = [datetime]::MinValue
        if ([datetime]::TryParseExact($DateText, [string]'yyyy.MM', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$EntryDate) -or [datetime]::TryParseExact($DateText, [string]'yyyy.MM.dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$EntryDate)) { break }
        if ($Nodes[$Index].SelectSingleNode('.//hr')) { break }
        $Nodes[$Index]
      }
    )
    if ($NoteNodes.Count -eq 0) { continue }

    $Href = $Title.Attributes['href'].Value
    $ArticleId = [regex]::Match($Href, '/articles/(?<Id>\d+)').Groups['Id'].Value
    return [pscustomobject]@{
      Notes = $NoteNodes | Get-TextContent | Format-Text
      Url   = $ArticleId ? "https://www.feishu.cn/hc/articles/${ArticleId}" : $Href
      Href  = $Href
    }
  }
}

$Object1 = Invoke-RestMethod -Uri 'https://www.feishu.cn/api/downloads' -Headers @{ cookie = '__tea__ug__uid=1' }
# x86
$Object2 = $Object1.versions.Windows
$VersionX86 = [regex]::Match($Object2.version_number, 'V([\d\.]+)').Groups[1].Value
# x64
$Object3 = $Object1.versions.Windows_x64
$VersionX64 = [regex]::Match($Object3.version_number, 'V([\d\.]+)').Groups[1].Value

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Inconsistent versions: x86: ${VersionX86}, x64: ${VersionX64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerType = 'exe'
  InstallerUrl = $Object2.download_link
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerType = 'exe'
  InstallerUrl = $Object3.download_link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.versions.Windows.release_time | ConvertFrom-UnixTimeSeconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # Release notes
  # The article documents the release line in each language it is written in, so both locales the
  # package states are read.
  foreach ($Locale in 'en-US', 'zh-CN') {
    try {
      $Note = Get-FeishuReleaseNote -Locale $Locale -Version $TaskUpdate.CandidateState.Version
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
      $Note = $null
    }

    if ($Note) {
      $TaskUpdate.CandidateState.Locale += @(
        # ReleaseNotes ($Locale)
        [ordered]@{ Locale = $Locale; Key = 'ReleaseNotes'; Value = $Note.Notes }
        # ReleaseNotesUrl ($Locale)
        [ordered]@{ Locale = $Locale; Key = 'ReleaseNotesUrl'; Value = $Note.Href }
      )
    } else {
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = $Locale
        Key    = 'ReleaseNotesUrl'
        Value  = "https://www.feishu.cn/hc/${Locale}/articles/360043073734"
      }
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (${Locale}) and ReleaseNotesUrl (${Locale}) for version $($TaskUpdate.CandidateState.Version)"
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
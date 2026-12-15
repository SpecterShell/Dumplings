param($Context)

$PageUri = 'https://www.xp-pen.jp/download/magic-pro-13.html'
$Document = Invoke-WebRequest -Uri $PageUri | ConvertFrom-Html
$Panels = $Document.SelectNodes('//div[@data-tab-group="windows"]//div[contains(@class, "driver_item_top")]')
if ($Panels.Count -ne 1) { throw 'Expected one current Windows release.' }
$Panel = $Panels[0]

# Version
$Title = $Panel.SelectSingleNode('.//h3').InnerText.Trim()
if ($Title -notmatch '^XPPenWin_(\d+(?:\.\d+){3})$') { throw "Unrecognized title: $Title" }
$Context.CurrentState.Version = $Matches[1]

# Installer
$Link = $Panel.SelectSingleNode('.//a[@data-ext="zip"]')
$FileId = $Link.GetAttributeValue('data-id', '')
$ProductId = $Link.GetAttributeValue('data-pid', '')
if ($FileId -notmatch '^\d+$' -or $ProductId -notmatch '^\d+$') { throw 'Invalid Windows download link.' }
$InstallerUrl = Get-RedirectedUrl -Uri "https://www.xp-pen.jp/download/file.html?id=$FileId&pid=$ProductId&ext=zip"
if ($InstallerUrl -notmatch '^https://[\w.-]+\.xp-pen\.com/' -or -not $InstallerUrl.EndsWith("/$Title.zip")) {
  throw "Unexpected archive for ${Title}: $InstallerUrl"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = $InstallerUrl
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = "$Title.exe" })
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Time = $Panel.SelectSingleNode('.//p[contains(@class, "driver_item_time")]').InnerText.Trim()
    $Date = $Time -replace '\s+[AP]M.*$', ''
    $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Date, 'MMM d,yyyy', [cultureinfo]::InvariantCulture).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

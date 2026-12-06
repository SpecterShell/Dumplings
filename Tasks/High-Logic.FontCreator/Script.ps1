param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://www.high-logic.com/process.php' -Body @{
  plt = 'win'
  tar = 'x86'
  app = 'fc'
  ver = $Context.Status.Contains('New') ? '15.0.0.1000' : $Context.LastState.Version
  lid = '0'
  mod = '0'
}

if ($Object1.versioninfo.haveupdate -eq 'false') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# x64
$Object2 = Invoke-RestMethod -Uri 'https://www.high-logic.com/process.php' -Body @{
  plt = 'win'
  tar = 'x64'
  app = 'fc'
  ver = $Context.Status.Contains('New') ? '15.0.0.1000' : $Context.LastState.Version
  lid = '0'
  mod = '0'
}

if ($Object2.versioninfo.haveupdate -eq 'false') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

if ($Object1.versioninfo.installer.version -ne $Object2.versioninfo.installer.version) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.versioninfo.installer.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.versioninfo.installer.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.versioninfo.installer.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.versioninfo.installer.url | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.versioninfo.installer.url | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.high-logic.com/font-editor/fontcreator/changelog' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//li[@class='el-item' and contains(.//h3[contains(@class, 'el-title')], 'FontCreator $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('.//h3[contains(@class, "el-title")]').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('.//div[contains(@class, "el-content")]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

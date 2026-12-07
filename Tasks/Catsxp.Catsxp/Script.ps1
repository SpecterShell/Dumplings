param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.catsxp.com/api/service/Update?cup2key=:' -Method Post -Body @"
<?xml version="1.0" encoding="UTF-8"?>
<request>
  <app appid="{485AC8F6-31A4-3283-B765-92E31A816C51}" version="$($Context.CurrentState.Contains('Version') ? $Context.CurrentState.Version : '132.4.12.1')" ap="x86-release" />
  <app appid="{485AC8F6-31A4-3283-B765-92E31A816C51}" version="$($Context.CurrentState.Contains('Version') ? $Context.CurrentState.Version : '132.4.12.1')" ap="x64-release" />
</request>
"@

if ($Object1.response.app.updatecheck.status -contains 'noupdate') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.response.app[1].updatecheck.manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://b2.catsxp.com/catsxp_update/win_x86/catsxp_installer_$($Context.CurrentState.Version.Replace('.', '_')).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://b2.catsxp.com/catsxp_update/win_x64/catsxp_installer_$($Context.CurrentState.Version.Replace('.', '_')).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.catsxp.com/history?lang=en' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//*[@class='accordion-item' and contains(./*[@id='heading0'], '$([regex]::Match($TaskUpdate.CandidateState.Version, '\d+\.(\d+\.\d+\.\d+)').Groups[1].Value)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
        $ReleaseNotesNode.SelectSingleNode('./*[@id="heading0"]').InnerText,
        '(\d{4}-\d{1,2}-\d{1,2} \d{2}:\d{2}:\d{2})'
      ).Groups[1].Value | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectNodes('./*[@id="heading0"][1]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.catsxp.com/history?lang=zh-CN' | ConvertFrom-Html

    $ReleaseNotesCNNode = $Object3.SelectSingleNode("//*[@class='accordion-item' and contains(./*[@id='heading0'], '$([regex]::Match($TaskUpdate.CandidateState.Version, '\d+\.(\d+\.\d+\.\d+)').Groups[1].Value)')]")
    if ($ReleaseNotesCNNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= [regex]::Match(
        $ReleaseNotesNode.SelectSingleNode('./*[@id="heading0"]').InnerText,
        '(\d{4}-\d{1,2}-\d{1,2} \d{2}:\d{2}:\d{2})'
      ).Groups[1].Value | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'

      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNNode.SelectNodes('./*[@id="heading0"][1]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

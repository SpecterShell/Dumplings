param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.mirillis.com/liveupdate/liveupdate_action.xml'

# Version
$Context.CurrentState.Version = $Object1.splash.update.version1

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://downloads.mirillis.com/files/action_$($Context.CurrentState.RealVersion.Replace('.', '_'))_setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://updates.mirillis.com/liveupdate/news/0804/news.html' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//table[@class='news_table']/tr[contains(.//div[@class='itemHeader'], 'Action! $($Context.CurrentState.RealVersion)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesNode.SelectSingleNode('./td[1]//div[@class="itemDate2"]').InnerText, '(\d{1,2}/\d{1,2}/\d{4})').Groups[1].Value,
        'MM/dd/yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectNodes('.//div[@class="itemText"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

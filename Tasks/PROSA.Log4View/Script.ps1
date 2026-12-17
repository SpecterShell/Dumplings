param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.log4view.com/fileadmin/redaktion/log4view/Log4ViewV2.pad.xml'

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.XML_DIZ_INFO.Web_Info.Download_URLs.Primary_Download_URL | ConvertTo-Https
}

$TrackingOptions = @{
  Validator                  = 'LastModified'
  SkipOlderLastModified      = $true
  SkipOlderLastModifiedScope = 'AnyUrl'
  ReadVersion                = {
    param($Path)
    $Path | Read-ProductVersionFromExe
  }
}
if ($Context.LastState -and -not [string]::IsNullOrWhiteSpace([string]$Context.LastState['LastModified'])) {
  $TrackingOptions['LegacyBaseline'] = @(@{ Validator = 'LastModified'; Values = @($Context.LastState['LastModified']) })
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking $TrackingOptions
if ($Result.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.log4view.com/download-en' | ConvertFrom-Html
    $VersionPrefix = $Result.CandidateState.Version.Split('.')[0..2] -join '.'

    if ($ReleaseNotesTitleNode = $Object2.SelectSingleNode("//main[@id='main-content']/section[@class='download-hero']//div[@class='download-meta' and contains(., '${VersionPrefix}')]")) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('//main[@id="main-content"]/section[@class="r-section"]//div[@class="version-changes"]') | Get-TextContent | Format-Text
      }
    } elseif ($ReleaseNotesTitleNode = $Object2.SelectSingleNode("//main[@id='main-content']/section[contains(@class, 'structured-release-history')]//details[@class='version-history-entry' and contains(./summary, '${VersionPrefix}')]")) {
      # ReleaseTime
      $Result.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Result.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./div[@class="version-changes"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Result.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

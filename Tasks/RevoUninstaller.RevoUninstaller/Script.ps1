param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.revouninstaller.com/update.xml'

# Version
$Context.CurrentState.Version = $Object1.UNINSTALLER.INFO.VERSION

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = "https://revouninstaller.b-cdn.net/ruf$($Context.CurrentState.RealVersion.Replace('.', ''))/revosetup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.revouninstaller.com/version-history/' | ConvertFrom-Html
    $ReleaseNotesObject = $Object2.SelectSingleNode("//article[@class='version' and contains(./h4, '$($Context.CurrentState.RealVersion)')]")
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesObject.SelectSingleNode('.//time').Attributes['datetime'].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject.SelectNodes('.//ul[@class="dlist"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

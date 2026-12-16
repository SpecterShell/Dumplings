param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.ldapadministrator.com/support/update/info41.php' -Body @{
  version = $Context.Status.Contains('New') ? '4.22.27007.0' : $Context.LastState.Version
}

# Version
$Context.CurrentState.Version = $Object1.latestversion.buildnumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture    = 'x86'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapadmin-$($Context.CurrentState.Version)-x86-eng.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture    = 'x64'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapadmin-$($Context.CurrentState.Version)-x64-eng.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de-DE'
  Architecture    = 'x86'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapadmin-$($Context.CurrentState.Version)-x86-deu.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de-DE'
  Architecture    = 'x64'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapadmin-$($Context.CurrentState.Version)-x64-deu.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.latestversion.releasedate | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object1.latestversion.releasenotesurl | ConvertTo-Https
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    if ($Object1.latestversion.productversion -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
}

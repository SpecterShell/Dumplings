param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.viber.com/viber/viber.php?function=ClientUpdate' -Method Post -Body @{
  XMLDOC = @"
<?xml version="1.0" encoding="UTF-8"?>
<ClientUpdateRequest>
    <ClientInfo>
        <ViberVersion>$(($Context.Status.Contains('New') -or $Global:DumplingsPreference.Force) ? '22.4.1.0' : $Context.LastState.Version)</ViberVersion>
        <Is64>1</Is64>
    </ClientInfo>
    <SystemInfo>
        <System>Windows</System>
        <SystemVersion>10.0.22000</SystemVersion>
        <Arch>x86_64</Arch>
    </SystemInfo>
</ClientUpdateRequest>
"@
}

if ($Object1.ClientUpdateResponse -is [string]) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.ClientUpdateResponse.ViberVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://download.cdn.viber.com/desktop/windows/$($Context.CurrentState.Version.Split('.')[0..2] -join '.')/ViberSetup.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated|Rollbacked' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated|Rollbacked' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}

param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates.bravesoftware.com/service/update2' -Method Post -Body @"
<?xml version="1.0" encoding="UTF-8"?>
<request protocol="3.0" updaterversion="1.3.361.137" ismachine="0" sessionid="{$((New-Guid).Guid)}" testsource="auto" requestid="{$((New-Guid).Guid)}">
    <os platform="win" version="10" sp="" arch="x64" />
    <app appid="{CB2150F2-595F-4633-891A-E39720CE0531}" ap="x86-dev" version="" nextversion="" lang="" brand="" client="">
        <updatecheck />
    </app>
    <app appid="{CB2150F2-595F-4633-891A-E39720CE0531}" ap="x64-dev" version="" nextversion="" lang="" brand="" client="">
        <updatecheck />
    </app>
    <app appid="{CB2150F2-595F-4633-891A-E39720CE0531}" ap="arm64-dev" version="" nextversion="" lang="" brand="" client="">
        <updatecheck />
    </app>
</request>
"@

if (@($Object1.response.app.updatecheck.manifest.version | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.response.app[0].updatecheck.manifest.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.response.app[1].updatecheck.manifest.version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object1.response.app[2].updatecheck.manifest.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.response.app[1].updatecheck.manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.response.app[0].updatecheck.urls.url.Where({ $_.codebase.Contains('//updates-cdn.bravesoftware.com/') }, 'First')[0].codebase + $Object1.response.app[0].updatecheck.manifest.packages.package.name
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.response.app[1].updatecheck.urls.url.Where({ $_.codebase.Contains('//updates-cdn.bravesoftware.com/') }, 'First')[0].codebase + $Object1.response.app[1].updatecheck.manifest.packages.package.name
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.response.app[2].updatecheck.urls.url.Where({ $_.codebase.Contains('//updates-cdn.bravesoftware.com/') }, 'First')[0].codebase + $Object1.response.app[2].updatecheck.manifest.packages.package.name
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

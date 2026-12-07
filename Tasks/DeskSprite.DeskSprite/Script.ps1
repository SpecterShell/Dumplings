param($Context)

$Response = Invoke-WebRequest -Uri 'https://desksprite.com/client/latest/download'
$InstallerUrl = $Response.BaseResponse.RequestMessage.RequestUri.AbsoluteUri

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'DeskSprite-(.+)-windows\.exe').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

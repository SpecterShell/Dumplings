param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.ipu.dk/refrigeration-software/coolpack'
$InstallerLink = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerLink.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = '{0}.{1}{2}' -f $Context.CurrentState.Version.Split('.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerLink.href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/aws/aws-cli/tags'

# Version
$Context.CurrentState.Version = $Object1.Where({ $_.name -match '^v?\d+(?:\.\d+)+$' }, 'First')[0].name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'user'
  InstallerUrl = "https://awscli.amazonaws.com/AWSCLIV2-User-$($Context.CurrentState.Version).msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'machine'
  InstallerUrl = "https://awscli.amazonaws.com/AWSCLIV2-$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/aws/aws-cli/tags'

# Version
$Context.CurrentState.Version = $Object1[0].name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://awscli.amazonaws.com/AWSCLIV2-$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

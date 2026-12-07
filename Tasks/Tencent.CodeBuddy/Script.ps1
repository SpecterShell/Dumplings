param($Context)

# User
$Object1 = Invoke-RestMethod -Uri 'https://www.codebuddy.ai/v2/update?platform=ide-win32-x64-user'
# Machine
$Object2 = Invoke-RestMethod -Uri 'https://www.codebuddy.ai/v2/update?platform=ide-win32-x64-system'

if ($Object1.productVersion -ne $Object2.productVersion) {
  Write-DumplingsTaskLog -Context $Context -Message "User version: $($Object1.productVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "Machine version: $($Object2.productVersion)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.productVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'machine'
  InstallerUrl = $Object2.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.timestamp | ConvertFrom-UnixTimeSeconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

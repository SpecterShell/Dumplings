param($Context)

$Prefix = 'https://download.ej-technologies.com/jprofiler/'
$MajorVersion = [int]$Context.Config.WinGetIdentifier.Split('.')[2]
$SubmissionOptions = [ordered]@{}
if ((Invoke-WebRequest -Uri "${Prefix}updates${MajorVersion}.xml.nextAvailable" -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -eq 200) {
  $SubmissionOptions['WinGetIdentifier'] = $Context.Config.WinGetIdentifier -replace $MajorVersion, (++$MajorVersion)
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "Next major version ${MajorVersion} available"
}
$Object1 = Invoke-RestMethod -Uri "${Prefix}updates${MajorVersion}.xml"
# x86
$Object2 = $Object1.updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '8219' }, 'First')[0]
# x64
$Object3 = $Object1.updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '8601' }, 'First')[0]

if ($Object2.newVersion -ne $Object3.newVersion) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object2.newVersion)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object3.newVersion)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x86'
  InstallerUrl    = Join-Uri $Prefix $Object2.fileName
  InstallerSha256 = $Object2.sha256sum.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerUrl    = Join-Uri $Prefix $Object3.fileName
  InstallerSha256 = $Object3.sha256sum.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SubmissionOptions $SubmissionOptions

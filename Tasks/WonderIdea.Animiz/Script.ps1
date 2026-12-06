param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://animiz.com/update/animiz-update-info.php' -Body @{
  version = $Context.Status.Contains('New') ? '4.0.2' : $Context.LastState.Version
  os      = 'Windows 10'
  digit   = '32'
}
# x64
$Object2 = Invoke-RestMethod -Uri 'https://animiz.com/update/animiz-update-info.php' -Body @{
  version = $Context.Status.Contains('New') ? '4.0.2' : $Context.LastState.Version
  os      = 'Windows 10'
  digit   = '64'
}

if ($Object1.CurrentVersionNumber -ne $Object2.CurrentVersionNumber) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.CurrentVersionNumber)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.CurrentVersionNumber)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.CurrentVersionNumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.FileURL | Split-Uri -LeftPart Path | ConvertTo-Https
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.FileURL | Split-Uri -LeftPart Path | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $Object2.DescriptionURL.Replace('www.animiz.com', 'animiz.com') | ConvertTo-Https
    }

    $Object3 = Invoke-RestMethod -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object3.SelectNodes('//ul[@class="productFeatures"]/li/node()') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

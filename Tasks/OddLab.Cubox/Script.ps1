param($Context)

# Global
$Object1 = Invoke-RestMethod -Uri 'https://cubox-official-resource.s3.us-west-1.amazonaws.com/desktop/update.json'
# China
$Object2 = Invoke-RestMethod -Uri 'https://update.cubox.pro/update.json'

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Message "Global version: $($Object1.version)"
  Write-DumplingsTaskLog -Context $Context -Message "China version: $($Object2.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale      = 'en-US'
  InstallerUrl         = $Object1.platforms.'windows-x86_64'.url
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "Cubox_$($Context.CurrentState.Version)_x64_en-US.msi"
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale      = 'zh-CN'
  InstallerUrl         = $Object2.platforms.'windows-x86_64'.url | ConvertTo-Https
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "Cubox_$($Context.CurrentState.Version)_x64_zh-CN.msi"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.pub_date.ToUniversalTime() ?? $Object2.pub_date.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

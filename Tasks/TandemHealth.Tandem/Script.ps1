param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://tandemhealth.blob.core.windows.net/tandem-public/native/releases.win.json' | Read-ResponseContent | ConvertFrom-Json).Assets | Where-Object -FilterScript { $_.Type -eq 'Full' } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Version

# RealVerison
$Context.CurrentState.RealVersion = $Object1.Version.Split('-')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://tandemhealth.blob.core.windows.net/tandem-public/native/Tandem-win-Setup.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # Patches
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'PrivacyUrl'
    Value = $null
  }
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'LicenseUrl'
    Value = $null
  }
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'CopyrightUrl'
    Value = $null
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

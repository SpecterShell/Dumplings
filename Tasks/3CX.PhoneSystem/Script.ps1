param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads-global.3cx.com/downloads/3CXPhoneSystem20.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  LegacyBaseline        = @(
    @{
      Validator = 'LastModified'
      Values    = @($Context.LastState['LastModified'])
    }
  )
  ReadVersion           = { param($Path) Read-ProductVersionFromExe -Path $Path }
}
if ($Result.NeedsMetadata) {
  # ProductCode
  $Result.CandidateState.Installer[0]['ProductCode'] = "3CX Phone System $($Result.CandidateState.Version)"
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

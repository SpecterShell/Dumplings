param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://altec.nl/wp-json/ecs-altec/download?category=139&selected[facet_146]=term_148&selected[facet_182]=term_184').downloads.Where({ $_.url -match 'QlickPrint' -and $_.url.EndsWith('.exe') }, 'First')[0]

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate

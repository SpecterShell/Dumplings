param($Context)

function Get-ReleaseTime {
  param([Collections.IDictionary]$CandidateState)
  try {
    # ReleaseTime
    $CandidateState.ReleaseTime = [regex]::Match($Object2.InnerText, '发布日期：(\d{4}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://www.hst.com/pages/download/tools/' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[@class="list-date-dark-right" and contains(., "好视通启动助手")]')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.SelectSingleNode('.//a[contains(@href, ".exe")]').Attributes['href'].Value
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseTime -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate

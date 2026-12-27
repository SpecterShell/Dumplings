param($Context)

$Prefix = 'https://www.wibu.com/support/user/user-software.html'
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[@class="media__body" and ./h3[contains(text(), "CodeMeter User Runtime for Windows")]]')
$Object3 = $Object2.SelectSingleNode('.//optgroup[@label="Windows 64-bit"]/option')

# Version
$Context.CurrentState.Version = [regex]::Match($Object3.InnerText, 'Version (\S+)').Groups[1].Value

$InstallerPageUrl = Join-Uri $Prefix $Object2.SelectSingleNode(".//div[contains(@class, 'tx-wibuDownloads-download-list-selection-content-$($Object3.Attributes['value'].Value)')]//a").Attributes['href'].Value
$Object4 = Invoke-WebRequest -Uri $InstallerPageUrl | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = (Join-Uri $InstallerPageUrl $Object4.SelectSingleNode('//a[@id="tx-wibuDownloads-downloadNotice-directLink"]').Attributes['href'].Value | ConvertTo-UnescapedUri) -replace '&?tx_wibudownloads_downloadlist\[useAwsS3\]=0'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object3.InnerText, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Rename-Item -NewName { "${_}.exe" } -PassThru | Select-Object -ExpandProperty 'FullName'
  Import-DumplingsPlugin 'Installer.DotNetInstaller'
  $DotNetInstallerInfo = Get-DotNetInstallerInfo -Path $InstallerFile
  $MsiPayloads = @($DotNetInstallerInfo.ExecutedPayloads | Where-Object { [System.IO.Path]::GetExtension($_) -ieq '.msi' })
  if ($MsiPayloads.Count -ne 1) { throw "Expected one dotNetInstaller MSI payload, but found $($MsiPayloads.Count)" }
  $InstallerFileExtracted = New-TempFolder
  try {
    $ExtractedMsiFiles = @(Expand-DotNetInstaller -Path $InstallerFile -DestinationPath $InstallerFileExtracted -Name $MsiPayloads[0] -CollisionAction Rename)
    if ($ExtractedMsiFiles.Count -ne 1) { throw "Expected one extracted dotNetInstaller MSI, but found $($ExtractedMsiFiles.Count)" }
    Import-DumplingsPlugin 'Installer.MSI'
    $MsiInfo = Get-MsiInstallerInfo -Path $ExtractedMsiFiles[0]
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $MsiInfo.DisplayVersion
    # ProductCode
    $TaskUpdate.CandidateState.Installer[0]['ProductCode'] = $MsiInfo.ProductCode
    # AppsAndFeaturesEntries
    $TaskUpdate.CandidateState.Installer[0]['AppsAndFeaturesEntries'] = @(
      [ordered]@{
        UpgradeCode   = $MsiInfo.UpgradeCode
        InstallerType = 'msi'
      }
    )
  } finally {
    Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

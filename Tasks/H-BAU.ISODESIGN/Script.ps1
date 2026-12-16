param($Context)

$ExportPohlConDownloadPage = Get-DumplingsTaskExport -From '#PohlCon' -Key 'PohlConDownloadPage' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = Join-Uri 'https://pohlcon.com/fileadmin/crossbase/SOF/PRO/' $ExportPohlConDownloadPage.SelectSingleNode('//a[@class="figure__cover-link"][contains(@href,"SOF_PRO_ISODESIGN_")]').Attributes['href'].Value
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = 'IsoDesign.msi'
    }
  )
}

# The server re-stamps every file nightly while the bytes stay identical, so no fast validator is reliable here.
$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'Hash'
  LegacyState = @{ ValidatorField = 'LastModified'; InstallerIndex = 0 }
  ReadVersion = {
    param($Path)
    $Extracted = Expand-TempArchive -Path $Path -Name 'IsoDesign.msi'
    try {
      Read-ProductVersionFromMsi -Path (Join-Path $Extracted 'IsoDesign.msi')
    } finally {
      Remove-Item -LiteralPath $Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.cryptotech.com.pl/pomoc-techniczna/oprogramowanie/' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[contains(@class, "entry-content")]/div/section[contains(@class, "vc_section")]/div[contains(@class, "vc_row ") and contains(.//h2, "CryptoCard Suite Graphite (32bit MSI)")]')
$VersionX86 = [regex]::Match($Object2.InnerText, 'wersja (\d+(?:\.\d+)+)').Groups[1].Value
$Object3 = $Object1.SelectSingleNode('//div[contains(@class, "entry-content")]/div/section[contains(@class, "vc_section")]/div[contains(@class, "vc_row ") and contains(.//h2, "CryptoCard Suite Graphite (64bit MSI)")]')
$VersionX64 = [regex]::Match($Object3.InnerText, 'wersja (\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: ${VersionX86}, x64: ${VersionX64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://www.cryptotech.com.pl/?wpdmdl=$($Object2.SelectSingleNode('.//a[contains(@class, "wpdm-download-link")]').Attributes['data-package'].Value)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://www.cryptotech.com.pl/?wpdmdl=$($Object3.SelectSingleNode('.//a[contains(@class, "wpdm-download-link")]').Attributes['data-package'].Value)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::Parse(
      [regex]::Match($Object3.InnerText, '(\d{1,2}\W+\w+\W+20\d{2})').Groups[1].Value,
      (Get-Culture -Name 'pl-PL')
    ).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

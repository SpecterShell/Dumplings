param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://fathom.video/download' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//*[@id="app"]').Attributes['data-page'].Value | ConvertTo-HtmlDecodedText | ConvertFrom-Json

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.props.appDownloadUrls.exe | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

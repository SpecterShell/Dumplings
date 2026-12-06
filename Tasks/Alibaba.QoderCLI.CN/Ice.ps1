param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ('ReleaseNotes' -cnotin $Fields -or $Target.PackageIdentifier -cne 'Alibaba.QoderCLI.CN' -or
  $Target.PackageLocale -cne 'zh-CN' -or $Target.PackageVersion -cne $Target.SourceVersion) {
  return $Found
}

$Page = (Invoke-WebRequest -Uri 'https://changelog.qoder.cn/cli' -MaximumRedirection 0 -ErrorAction Stop).Content | ConvertFrom-Html -ErrorAction Stop
$Html = $Page.SelectSingleNode('/html')
if (!$Html -or $Html.GetAttributeValue('lang', '') -cne 'zh') { return $Found }

$Title = $Page.SelectNodes("//div[@data-component-part='update-description']") |
  Where-Object { $_ -and $_.InnerText.Trim() -ceq "CLI $($Target.SourceVersion)" } | Select-Object -First 1
if ($Title) {
  $Content = $Title.SelectSingleNode("ancestor::div[contains(concat(' ', normalize-space(@class), ' '), ' update-container ')][1]//div[@data-component-part='update-content']")
  $Text = $Content | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop
  if (![string]::IsNullOrWhiteSpace($Text)) { $Found.ReleaseNotes = $Text }
}
return $Found

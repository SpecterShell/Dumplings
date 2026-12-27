Import-DumplingsPlugin 'Browser.Playwright'
$Export_DYMOApps = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.dymo.com/dymo-compatibility-chart.html' -WaitUntil NetworkIdle
  Read-PlaywrightLocator -Page $Page -Selector 'xpath=//script[@data-dymo-v2-data and @type="application/json"]'
} | ConvertFrom-Json -AsHashtable
Publish-DumplingsTaskExport -Key 'DYMOApps' -Value $Export_DYMOApps
$Export_SeewoApps = [ordered]@{}

[regex]::Match(
  (Invoke-WebRequest -Uri 'https://e.seewo.com/').Content,
  "var apps_str = '(.+?)';"
).Groups[1].Value | ConvertTo-HtmlDecodedText | ConvertFrom-Json | ForEach-Object -Process {
  $Export_SeewoApps[$_.packageCode] = $_
}

Publish-DumplingsTaskExport -Key 'SeewoApps' -Value $Export_SeewoApps
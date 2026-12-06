param($Target, $Lookup, [string[]]$Fields, $Response)

$Found = @{}
if ($null -eq $Response) {
  $Response = Invoke-RestMethod -Uri 'https://dl.pstmn.io/update/status' -Method Get -Body $Lookup -StatusCodeVariable StatusCode -ErrorAction Stop
  if ($StatusCode -eq 204) { return $Found }
}
if ($Response.version -cne $Target.SourceVersion) { return $Found }

if ('ReleaseTime' -in $Fields -and $Response.pub_date) {
  $Found.ReleaseTime = $Response.pub_date
}
if ('ReleaseNotes' -in $Fields -and $Target.PackageLocale -eq 'en-US' -and $Response.notes) {
  try {
    $Markdown = ($Response.notes | ConvertFrom-Json -ErrorAction Stop).'Release Notes'
    if (![string]::IsNullOrWhiteSpace($Markdown)) {
      $Text = $Markdown | Convert-MarkdownToHtml -ErrorAction Stop | Get-TextContent -ErrorAction Stop | Format-Text -ErrorAction Stop
      if (![string]::IsNullOrWhiteSpace($Text)) { $Found.ReleaseNotes = $Text }
    }
  } catch {
    Write-Warning 'Could not decode the Postman release notes.'
  }
}
return $Found

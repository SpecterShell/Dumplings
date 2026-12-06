param($Context)

# The hash part of the URL is the SHA256 hash of the machine GUID from HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography\MachineGuid
# Use a random hash here
$Hash = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes([guid]::NewGuid().Guid))).ToLower()
# x64 user
$Object1 = Invoke-RestMethod -Uri "https://api2.cursor.sh/updates/api/update/win32-x64-user/cursor/$($Context.Status.Contains('New') ? '0.46.10' : $Context.LastState.Version)/${Hash}/stable" -StatusCodeVariable 'StatusCodeX64User'
if ($StatusCodeX64User -eq 204) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# x64 machine
$Object2 = Invoke-RestMethod -Uri "https://api2.cursor.sh/updates/api/update/win32-x64/cursor/$($Context.Status.Contains('New') ? '0.46.10' : $Context.LastState.Version)/${Hash}/stable" -StatusCodeVariable 'StatusCodeX64Machine'
if ($StatusCodeX64Machine -eq 204) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# arm64 user
$Object3 = Invoke-RestMethod -Uri "https://api2.cursor.sh/updates/api/update/win32-arm64-user/cursor/$($Context.Status.Contains('New') ? '0.46.10' : $Context.LastState.Version)/${Hash}/stable" -StatusCodeVariable 'StatusCodeARM64User'
if ($StatusCodeARM64User -eq 204) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# arm64 machine
$Object4 = Invoke-RestMethod -Uri "https://api2.cursor.sh/updates/api/update/win32-arm64/cursor/$($Context.Status.Contains('New') ? '0.46.10' : $Context.LastState.Version)/${Hash}/stable" -StatusCodeVariable 'StatusCodeARM64Machine'
if ($StatusCodeARM64Machine -eq 204) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

if (@(@($Object1, $Object2, $Object3, $Object4) | Sort-Object -Property { $_.productVersion } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64 user: $($Object1.productVersion), x64 machine: $($Object2.productVersion), arm64 user: $($Object3.productVersion), arm64 machine: $($Object4.productVersion)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.productVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'machine'
  InstallerUrl = $Object2.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'user'
  InstallerUrl = $Object3.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'machine'
  InstallerUrl = $Object4.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # try {
  #   $ReleaseNotesObject = Use-PlaywrightPage -Stealth -Headless {
  #     param($Page)

  #     $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.cursor.com/changelog'
  #     $ArticleSelector = "xpath=//main//article[contains(.//span[@class='label'], '$($Context.CurrentState.Version.Split('.')[0..1] -join '.')')]"
  #     $Article = $Page.Locator($ArticleSelector).First
  #     $null = Wait-PlaywrightTask -Task $Article.WaitForAsync()
  #     [string](Wait-PlaywrightTask -Task $Article.InnerHTMLAsync())
  #   } | ConvertFrom-Html

  #   if ($ReleaseNotesObject) {
  #     # # ReleaseTime
  #     $Context.CurrentState.ReleaseTime = $ReleaseNotesObject.SelectSingleNode('.//time').Attributes['datetime'].Value | Get-Date -AsUTC

  #     # Remove video players
  #     $ReleaseNotesObject.SelectNodes('.//*[contains(@aria-label, "Video player container")]').ForEach({ $_.Remove() })
  #     # Remove accordion buttons
  #     $ReleaseNotesObject.SelectNodes('.//span[contains(@class, "group-data-[state=open]:")]').ForEach({ $_.Remove() })
  #     # Remove anchor icons
  #     $ReleaseNotesObject.SelectNodes('.//*[contains(@class, "anchor-icon")]').ForEach({ $_.Remove() })
  #     # ReleaseNotes (en-US)
  #     $Context.CurrentState.Locale += [ordered]@{
  #       Locale = 'en-US'
  #       Key    = 'ReleaseNotes'
  #       Value  = $ReleaseNotesObject.SelectNodes('.//div[contains(@class, "prose")]') | Get-TextContent | Format-Text
  #     }
  #   } else {
  #     Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
  #   }
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

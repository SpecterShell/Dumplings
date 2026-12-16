param($Context)

$NoMachineWebSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
$NoMachineCookies = Get-DumplingsTaskExport -From '#NoMachine.NoMachine' -Key 'NoMachineSessionCookies'
foreach ($CookieData in $NoMachineCookies) {
  if ($null -eq $CookieData) { continue }
  $Cookie = [System.Net.Cookie]::new([string]$CookieData.Name, [string]$CookieData.Value, [string]$CookieData.Path, [string]$CookieData.Domain)
  $Cookie.Secure = [bool]$CookieData.Secure
  $Cookie.HttpOnly = [bool]$CookieData.HttpOnly
  if ($null -ne $CookieData.Expires) { $Cookie.Expires = [datetime]$CookieData.Expires }
  $NoMachineWebSession.Cookies.Add($Cookie)
}

$Object1 = Invoke-WebRequest -Uri 'https://downloads.nomachine.com/download/?id=41&platform=windows' -WebSession $NoMachineWebSession

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrlX86 = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x86') } catch {} }, 'First')[0].href
}
$VersionX86 = [regex]::Match($InstallerUrlX86, '(\d+(\.\d+)+_\d+)').Groups[1].Value

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrlX64 = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x64') } catch {} }, 'First')[0].href
}
$VersionX64 = [regex]::Match($InstallerUrlX64, '(\d+(\.\d+)+_\d+)').Groups[1].Value

# The build suffix can differ when the vendor republishes only one architecture
# for the same product version. Compare the product version and keep the highest
# build suffix so the republished installer is still submitted.
if (($VersionX86 -split '_')[0] -ne ($VersionX64 -split '_')[0]) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}
if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "x64 version: ${VersionX64}"
}

# Version
$Context.CurrentState.Version = [int](($VersionX86 -split '_')[-1]) -ge [int](($VersionX64 -split '_')[-1]) ? $VersionX86 : $VersionX64

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('_')[0]

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://kb.nomachine.com/software-updates' -WebSession $NoMachineWebSession
    $ReleaseNotesLink = $Object2.Links.Where({ try { $_.outerHTML.Contains($TaskUpdate.CandidateState.RealVersion) } catch {} }, 'First')
    if ($ReleaseNotesLink) {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = $ReleaseNotesLink[0].href
      }

      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl -WebSession $NoMachineWebSession | ConvertFrom-Html
      $ReleaseNotesNode = $Object3.SelectSingleNode('//*[@id="kb-content"]')
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesNode.ChildNodes[0]; $Node -and -not $Node.InnerText.Contains('Supported Platforms'); $Node = $Node.NextSibling) {
        if ($Node.InnerText -match '([a-zA-Z]+\W+\d{1,2}[a-zA-Z]+\W+20\d{2})') {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact(
            $Matches[1],
            [string[]]@(
              "MMM d'st', yyyy", "MMMM d'st', yyyy",
              "MMM d'nd', yyyy", "MMMM d'nd', yyyy",
              "MMM d'rd', yyyy", "MMMM d'rd', yyyy",
              "MMM d'th', yyyy", "MMMM d'th', yyyy"
            ),
            (Get-Culture -Name 'en-US'),
            [System.Globalization.DateTimeStyles]::None
          ).ToString('yyyy-MM-dd')
        } else {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

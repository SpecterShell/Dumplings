param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updater.techsmith.com/TSCUpdate_deploy/Updates.asmx' -Method Post -Body @"
<soap:Envelope xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/">
  <soap:Body>
    <CheckForUpdates xmlns="http://localhost/TSCUpdater">
      <product>Camtasia</product>
      <currentVersion>$($Context.Status.Contains('New') ? '27.0.0' : $Context.LastState.Version)</currentVersion>
      <language>ENU</language>
      <os>10.0.22000.0</os>
      <dotNet>4.8.9037</dotNet>
      <bitness>64</bitness>
    </CheckForUpdates>
  </soap:Body>
</soap:Envelope>
"@ -ContentType 'text/xml; charset=utf-8'

if ($Object1.Envelope.Body.CheckForUpdatesResponse.CheckForUpdatesResult -is [string]) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.Envelope.Body.CheckForUpdatesResponse.CheckForUpdatesResult.NextVersion

# Installer
# Since 27.x the bundled MSI aborts in LaunchConditions when the .NET 10 Desktop Runtime or ASP.NET Core Runtime is missing
$Context.CurrentState.Installer += $Installer = [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = $Object1.Envelope.Body.CheckForUpdatesResponse.CheckForUpdatesResult.DownloadLink
  Dependencies  = [ordered]@{
    PackageDependencies = @(
      # The MSI LaunchConditions require 10.0.12 or later; without a MinimumVersion the dependency check passes on a preinstalled older .NET 10 and the runtime is not upgraded
      [ordered]@{
        PackageIdentifier = 'Microsoft.DotNet.AspNetCore.10'
        MinimumVersion    = '10.0.12'
      }
      [ordered]@{
        PackageIdentifier = 'Microsoft.DotNet.DesktopRuntime.10'
        MinimumVersion    = '10.0.12'
      }
    )
  }
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $Object1.Envelope.Body.CheckForUpdatesResponse.CheckForUpdatesResult.DownloadLink -replace '\.exe$', '.msi'
  # The MSI is not self-contained, unlike the burn bundle
  Dependencies  = [ordered]@{
    PackageDependencies = @(
      [ordered]@{
        PackageIdentifier = 'Microsoft.DotNet.AspNetCore.10'
        MinimumVersion    = '10.0.12'
      }
      [ordered]@{
        PackageIdentifier = 'Microsoft.DotNet.DesktopRuntime.10'
        MinimumVersion    = '10.0.12'
      }
      [ordered]@{
        PackageIdentifier = 'Microsoft.EdgeWebView2Runtime'
      }
      [ordered]@{
        PackageIdentifier = 'Microsoft.VCRedist.2015+.x64'
      }
    )
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

    try {
      $Object2 = Invoke-WebRequest -Uri ($ReleaseNotesUrl = 'https://support.techsmith.com/hc/en-us/articles/50283063534989-Camtasia-Windows-2027-Version-History') | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), '20$($Context.CurrentState.Version)')]")
      if ($ReleaseNotesTitleNode) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $ReleaseNotesUrl
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'New|Updated' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}

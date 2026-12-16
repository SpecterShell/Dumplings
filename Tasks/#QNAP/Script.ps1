$QNAPXml = Invoke-RestMethod -Uri 'https://update.qnap.com/SoftwareReleaseS.xml'
$Applications = @(
  foreach ($App in @($QNAPXml.docRoot.utility.application)) {
    if ($null -eq $App) { continue }
    $Platforms = @(
      foreach ($Platform in @($App.platform)) {
        if ($null -eq $Platform) { continue }
        $Software = $Platform.software
        [ordered]@{
          platformName = [string]$Platform.platformName
          software     = if ($null -ne $Software) {
            [ordered]@{
              version     = [string]$Software.version
              buildNumber = [string]$Software.buildNumber
              releaseDate = [string]$Software.releaseDate
              downloadURL = @($Software.downloadURL | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
            }
          } else {
            $null
          }
        }
      }
    )
    [ordered]@{
      applicationName = [string]$App.applicationName
      platform        = $Platforms
    }
  }
)

Publish-DumplingsTaskExport -Key 'QNAPApps' -Value ([ordered]@{
  docRoot = [ordered]@{
    utility = [ordered]@{
      application = $Applications
    }
  }
})

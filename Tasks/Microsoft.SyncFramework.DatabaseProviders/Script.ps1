param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://www.microsoft.com/en-us/download/details.aspx?id=19502').Content | Get-EmbeddedJson -StartsFrom 'window.__DLCDetails__=' | ConvertFrom-Json
# x86
$Object2 = $Object1.dlcDetailsView.downloadFile.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'DatabaseProviders' -and $_.name -match 'x86' }, 'First')[0]
# x64
$Object3 = $Object1.dlcDetailsView.downloadFile.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'DatabaseProviders' -and $_.name -match 'x64' }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture    = 'x86'
  InstallerUrl    = $Object2.url
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture    = 'x64'
  InstallerUrl    = $Object3.url
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object3.datePublished | Get-Date | ConvertTo-UtcDateTime -Id 'UTC'
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
    # RealVersion
    Import-DumplingsPlugin 'Installer.MSI'
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    foreach ($Locale in @('de-DE', 'es-ES', 'fr-FR', 'it-IT', 'ja-JP', 'ko-KR', 'pt-BR', 'ru-RU', 'zh-CN', 'zh-TW')) {
      $Object4 = (Invoke-WebRequest -Uri "https://www.microsoft.com/$Locale/download/details.aspx?id=19502").Content | Get-EmbeddedJson -StartsFrom 'window.__DLCDetails__=' | ConvertFrom-Json

      # Installer
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = $Locale
        Architecture    = 'x86'
        InstallerUrl    = $Object4.dlcDetailsView.downloadFile.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'DatabaseProviders' -and $_.name -match 'x86' }, 'First')[0].url
      }
      $Context.CurrentState.Installer += [ordered]@{
        InstallerLocale = $Locale
        Architecture    = 'x64'
        InstallerUrl    = $Object4.dlcDetailsView.downloadFile.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'DatabaseProviders' -and $_.name -match 'x64' }, 'First')[0].url
      }
    }

    Show-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}

param($Context)

$LocaleMap = [ordered]@{
  'en-US' = '0x409'
  'cs-CZ' = '0x405'
  'de-DE' = '0x407'
  'es-ES' = '0x40A' # 0xC0A
  'fr-FR' = '0x40C'
  'it-IT' = '0x410'
  'ja-JP' = '0x411'
  'ko-KR' = '0x412'
  'pl-PL' = '0x415'
  'pt-BR' = '0x416'
  'ru-RU' = '0x419'
  'tr-TR' = '0x41f'
  'zh-CN' = '0x804'
  'zh-TW' = '0x404'
}
$ArchMap = [ordered]@{
  'x86' = 'x86'
  'x64' = 'x64'
}

$Object1 = Invoke-WebRequest -Uri 'https://learn.microsoft.com/en-us/sql/connect/oledb/release-notes-for-oledb-driver-for-sql-server' | ConvertFrom-Html
$Object2 = $Object1.SelectNodes('//div[contains(@class, "content")]/h2').Where({ $_.InnerText.StartsWith('19.') }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
foreach ($Arch in $ArchMap.Keys) {
  $InstallerUrl = $Object2.SelectSingleNode("./following::a[contains(@href, 'linkid') and contains(text(), '$($ArchMap[$Arch])')][1]").Attributes['href'].Value
  foreach ($Locale in $LocaleMap.Keys) {
    $Context.CurrentState.Installer += [ordered]@{
      InstallerLocale = $Locale
      Architecture    = $Arch
      InstallerUrl    = "${InstallerUrl}&clcid=$($LocaleMap[$Locale])"
    }
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($Object2.SelectSingleNode('./following::text()[contains(., "Released:")]').InnerText, 'Released:\s+([a-zA-Z]+\W+\d{1,2}\W+\d{4})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode('./following::h3')
      if ($ReleaseNotesTitleNode) {
        # ReleaseNotes (en-US)
        $ReleaseNotesNodes = @($ReleaseNotesTitleNode)
        $ReleaseNotesNodes += for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notin @('h1', 'h2'); $Node = $Node.NextSibling) { $Node }
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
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
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    # There are too many installers to check, so we defer it to the submit phase to save time
    foreach ($Installer in $Context.CurrentState.Installer) {
      $Installer.InstallerUrl = Get-RedirectedUrl -Uri $Installer.InstallerUrl
    }

    Submit-DumplingsTaskManifest -Context $Context
  }
}

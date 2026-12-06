param($Context)

$LastVersionParts = $Context.Status.Contains('New') ? $null : $Context.LastState.Version.Split('.')

$Object1 = Invoke-RestMethod -Uri 'https://www.scootersoftware.com/checkupdates.php' -Body @{
  product  = 'bc5'
  minor    = $Context.Status.Contains('New') ? '2' : $LastVersionParts[1]
  maint    = $Context.Status.Contains('New') ? '2' : $LastVersionParts[2]
  build    = $Context.Status.Contains('New') ? '32209' : $LastVersionParts[3]
  platform = 'win32'
  lang     = 'silent'
}

# Version
$Context.CurrentState.Version = $Object1.Update.latestversion -replace '\s+build\s+', '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-de-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'fr'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-fr-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ja'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-jp-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-zh-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'cs'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-cs-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'es'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-es-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ga'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-ga-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'id'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-id-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'it'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-it-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ko'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-kr-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'nl'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-nl-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'pt'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-pt-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ru'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-ru-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'sl'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-sl-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'sv'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-se-$($Context.CurrentState.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-TW'
  InstallerUrl    = "https://www.scootersoftware.com/files/BCompare-cn-$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.scootersoftware.com/download/v5changelog' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='changelog']/h2[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+\d{1,4})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

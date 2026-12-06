param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://typora.io/releases/windows_32.json'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://typora.io/releases/windows_64.json'
# arm64
$Object3 = Invoke-RestMethod -Uri 'https://typora.io/releases/windows_arm.json'

# Version
$Context.CurrentState.Version = @($Object1, $Object2, $Object3) | Select-Object -ExpandProperty version |
  Select-String -Pattern '^\d+(?:\.\d+)+$' -Raw |
  Sort-Object -Property { [ChunkVersion]($_) } | Select-Object -Last 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.download.Replace('update', 'setup')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.download.Replace('update', 'setup')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object3.download.Replace('update', 'setup')
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  Architecture    = 'x86'
  InstallerUrl    = $Object1.downloadCN.Replace('update', 'setup')
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  Architecture    = 'x64'
  InstallerUrl    = $Object2.downloadCN.Replace('update', 'setup')
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  Architecture    = 'arm64'
  InstallerUrl    = $Object3.downloadCN.Replace('update', 'setup')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://typora.io/releases/stable'
    }

    $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object4.SelectSingleNode("//*[@id='write']/h2[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = @()
      switch ($ReleaseNotesTitleNode.SelectNodes('./following-sibling::*')) {
        ({ $_.Name -eq 'h2' }) { break }
        ({ $_.InnerText.Contains('See detail') }) {
          # ReleaseNotesUrl (en-US)
          $Context.CurrentState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotesUrl'
            Value  = $_.SelectSingleNode('./a').Attributes['href'].Value
          }

          continue
        }
        ({ $_.Name -eq 'a' }) { continue }
        default {
          $ReleaseNotesNodes += $_
          continue
        }
      }
      # ReleaseNotes (en-US)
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

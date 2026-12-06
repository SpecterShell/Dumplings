param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://lcdn.icons8.com/setup/version.win.json' | Read-ResponseContent | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  # InstallerUrl = "https://lcdn.icons8.com/setup/LunacySetup_$($Context.CurrentState.Version).exe"
  InstallerUrl = 'https://lcdn.icons8.com/setup/LunacySetup.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = 'https://lcdn.icons8.com/setup/LunacySetup_arm64.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://lunacy.docs.icons8.com/release-notes/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@id='content']/*[(self::h1 or self::h2) and contains(., '$($Context.CurrentState.Version -replace '(\.0+)+$')')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notin @('h1', 'h2'); $Node = $Node.NextSibling) {
        if ($Node.InnerText.Contains('Release date')) {
          # ReleaseTime
          $Context.CurrentState.ReleaseTime = [regex]::Match($Node.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+\d{1,4})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
        } elseif (-not $Node.SelectSingleNode('.//a[contains(@href, "lcdn.icons8.com") or contains(@href, "snapcraft.io") or contains(@href, "9pnlmkkpcljj") or contains(@href, "id1582493835")]')) {
          $Node
        }
      }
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

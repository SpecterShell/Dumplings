param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://3dflow.net/zephyr-network/networkMessage.php' -Method Post -Body @{
  action       = 'getInstaller'
  architecture = 'x64'
  product      = '3DF Zephyr Free'
  ver          = $Context.Status.Contains('New') ? '7.529' : $Context.LastState.Version
}

if ($Object1.Contains('NO_UPDATE_AVAILABLE')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = [regex]::Match($Object1, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Trim() | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-RestMethod -Uri 'https://3dflow.net/zephyr-network/networkMessage.php' -Method Post -Body @{
      action       = 'checkUpdates'
      architecture = 'x64'
      product      = '3DF Zephyr Free'
      ver          = $Context.Status.Contains('New') ? '7.529' : $Context.LastState.Version
    }

    if (-not $Object2.Contains('NO_UPDATE_AVAILABLE')) {
      $Object3 = [System.IO.StringReader]::new($Object2.Split('|')[2])

      while ($Object3.Peek() -ne -1) {
        $String = $Object3.ReadLine()
        if ($String.StartsWith('Version') -and $String.Contains($Context.CurrentState.Version)) {
          break
        }
      }
      if ($Object3.Peek() -ne -1) {
        $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
        while ($Object3.Peek() -ne -1) {
          $String = $Object3.ReadLine()
          if (-not $String.StartsWith('Version')) {
            $ReleaseNotesObjects.Add($String)
          } else {
            break
          }
        }
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObjects | Format-Text
        }
      } else {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Object2.Split('|')[2] | Format-Text
        }
      }

      $Object3.Close()
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.LastState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

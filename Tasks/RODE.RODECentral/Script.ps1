param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.rode.com/rode-devices-manifest.json'

# Version
$Context.CurrentState.Version = $Object1.'rode-central-manifest'.windows.'main-version'.'update-version'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://' + $Object1.'rode-central-manifest'.windows.'main-version'.'download-URL'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $Context.CurrentState.Installer[0]['NestedInstallerFiles'] = @(7z.exe l -ba -slt $InstallerFile 'RODE*Central*.msi' | Where-Object -FilterScript { $_ -match '^Path = ' } | ForEach-Object -Process { [ordered]@{ RelativeFilePath = [regex]::Match($_, '^Path = (.+)').Groups[1].Value } } | Select-Object -First 1)

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://rode.com/en/release-notes/rode-central' | ConvertFrom-Html
    $Object3 = $Object2.SelectSingleNode('//rode-release-notes').Attributes[':release-notes-data'].DeEntitizeValue | ConvertFrom-Json

    $ReleaseNotesObject = $Object3.Where({ $_.version.Contains($Context.CurrentState.Version) }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesObject[0].text, '([a-zA-Z]+\W+\d{1,2}\W+20\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($ReleaseNotesObject[0].note | ConvertFrom-Json) | ForEach-Object -Process {
          $Type = switch ($_.type) {
            'improvement' { '[Improvement] ' }
            'bug-fix' { '[Bug Fix] ' }
            'new-feature' { '[New Feature] ' }
          }
          "${Type}$($_.note)"
        } | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

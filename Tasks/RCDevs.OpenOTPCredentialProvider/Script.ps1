param($Context)

$IndexUrl = 'https://repos.rcdevs.com/direct/Plugins/'
$Object1 = Invoke-WebRequest -Uri $IndexUrl | Read-ResponseContent | ConvertFrom-Html
$AssetName = $Object1.SelectNodes('//a[@href]').Where({ $_.Attributes['href'].Value -match '^OpenOTP_CredentialProvider-[0-9.]+-x64\.zip$' }, 'First')[0].Attributes['href'].Value

# Version
$Context.CurrentState.Version = [regex]::Match($AssetName, '^OpenOTP_CredentialProvider-([0-9.]+)-x64\.zip$').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $IndexUrl $AssetName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
  # NestedInstallerFiles
  $Context.CurrentState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.FullName.EndsWith('.msi') }, 'First')[0].FullName.Replace('/', '\') })
  $ChangeLogStream = $ZipFile.Entries.Where({ $_.FullName -eq 'CHANGELOG.txt' }, 'First')[0].Open()
  $ChangeLogReader = [System.IO.StreamReader]::new($ChangeLogStream)
  $ChangeLog = $ChangeLogReader.ReadToEnd()
  $ChangeLogReader.Dispose()
  $ZipFile.Dispose()

  try {
    # ReleaseNotes (en-US)
    $ReleaseNotesMatch = [regex]::Match($ChangeLog, '(?ms)^' + [regex]::Escape($Context.CurrentState.Version) + ' - [^\n]*\n(.*?)(?=^\d+\.\d+\.\d+\.\d+ - |\z)')
    if ($ReleaseNotesMatch.Success) {
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesMatch.Groups[1].Value | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://abaclient-prod.app.abasky.net/release/currentVersion.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en'
  InstallerUrl    = $Object1.msi_en
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de'
  InstallerUrl    = $Object1.msi_de
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'fr'
  InstallerUrl    = $Object1.msi_fr
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'it'
  InstallerUrl    = $Object1.msi_it
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releaseNotes.en | Format-Text
    }

    # ReleaseNotes (de-DE)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'de-DE'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releaseNotes.de | Format-Text
    }

    # ReleaseNotes (fr-FR)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'fr-FR'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releaseNotes.fr | Format-Text
    }

    # ReleaseNotes (it-IT)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'it-IT'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releaseNotes.it | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

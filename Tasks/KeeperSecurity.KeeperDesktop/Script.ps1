param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.keepersecurity.com/desktop_electron/packages/KeeperPasswordManager.appinstaller'

# Version
$Context.CurrentState.Version = $Object1.AppInstaller.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msix'
  InstallerUrl  = $Object1.AppInstaller.MainBundle.Uri
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture  = 'x86'
#   InstallerType = 'wix'
#   InstallerUrl  = Join-Uri $Object1.AppInstaller.MainBundle.Uri '../Win32/KeeperSetup32.msi'
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck -AllowRollback
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://docs.keeper.io/en/release-notes/desktop/web-vault-+-desktop-app'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl
    $ReleaseNotesUrl = Join-Uri $ReleaseNotesUrl $Object2.Links.Where({ try { $_.href.Contains($TaskUpdate.CandidateState.Version -replace '(\.0+)+$') } catch {} }, 'First')[0].href
    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl
    }

    # Remove psuedo bullet points
    $Object3.SelectNodes('//div[contains(./div/@style, "•")]').ForEach({ $_.Remove() })
    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object3.SelectSingleNode('//main//div[contains(@class, "whitespace-pre-wrap")]') | Get-TextContent | Format-Text
    }

    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object3.SelectSingleNode('//main//header/p').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

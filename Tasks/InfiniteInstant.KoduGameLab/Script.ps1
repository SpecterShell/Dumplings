param($Context)

# $Object1 = Invoke-RestMethod -Uri 'https://www.kodugamelab.com/API/LatestVersion.xml'

$Object1 = Invoke-WebRequest -Uri 'https://www.kodugamelab.com/downloads/'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = 'https://www.kodugamelab.com/blog/'
    }

    $Object2 = Invoke-RestMethod -Uri 'https://www.kodugamelab.com/API/GetLatestNews'
    if ($ReleaseNotesUrlObject = $Object2.Where({ try { $_.Title.Contains($TaskUpdate.CandidateState.Version) } catch {} }, 'First')) {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = $ReleaseNotesUrlObject.URL
      }

      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($ReleaseNotesUrlObject.Date, 'M/d/yyyy', $null).ToString('yyyy-MM-dd')

      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3.SelectNodes('//div[@class="content"]/h2[1]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl, ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

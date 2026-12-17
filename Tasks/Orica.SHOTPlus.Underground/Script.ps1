param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    # ReleaseNotesUrl
    # $State.Locale += [ordered]@{
    #   Key   = 'ReleaseNotesUrl'
    #   Value = 'https://support.blastiq.com/hc/sections/360008555173'
    # }

    $Object3 = Invoke-WebRequest -Uri 'https://support.blastiq.com/hc/en-us/sections/360008555173-SHOTPlus-Underground' | ConvertFrom-Html

    $ReleaseNotesUrlNode = $Object3.SelectSingleNode("//ul[contains(@class, 'article-list')]//a[@class='article-list-link' and contains(text(), '$($State.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesUrlNode) {
      # ReleaseNotesUrl
      # $State.Locale += [ordered]@{
      #   Key   = 'ReleaseNotesUrl'
      #   Value = $ReleaseNotesUrl = Join-Uri 'https://support.blastiq.com/' ($ReleaseNotesUrlNode.Attributes['href'].Value -replace '/en-us/', '/' -replace '(?<=articles/\d+)-.+')
      # }

      $ReleaseNotesUrl = Join-Uri 'https://support.blastiq.com/' ($ReleaseNotesUrlNode.Attributes['href'].Value -replace '/en-us/', '/' -replace '(?<=articles/\d+)-.+')
      $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      # Remove release notes title
      $Object4.SelectSingleNode("//div[@itemprop='articleBody']//dt[@class='release-notes-title']").Remove()
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object4.SelectSingleNode("//div[@itemprop='articleBody']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl and ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.blastiq.com/installers/shotplusug/production/shotplusug.installer.production.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'Header'
  HeaderName     = 'Content-MD5'
  ReadVersion    = { param($Path) Read-ProductVersionFromExe -Path $Path }
  LegacyBaseline = @(
    @{
      Validator  = 'Header'
      HeaderName = 'Content-MD5'
      Values     = @($Context.LastState['Hash'])
    }
  )
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

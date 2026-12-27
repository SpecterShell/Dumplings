param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://sval.app/download/' | Read-ResponseContent | ConvertFrom-Html

# Installer
$InstallerHref = ($Object1.SelectNodes('//a[contains(@href, "sval-")][contains(@href, "-windows-x86_64-setup.exe")]') | Select-Object -First 1).GetAttributeValue('href', '')

# The download page links to a release tag, which is not the version the product reports for itself
$ReleaseTag = [regex]::Match($InstallerHref, '/releases/([^/]+)/').Groups[1].Value

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://download.sval.app/releases/$ReleaseTag/sval-$ReleaseTag-windows-x86_64-setup.exe"
}

# Version: taken from the payload's application.ini, because that is the value the installer writes into ARP.
# The 7-Zip SFX wrapper reports its own ProductVersion (18.05) and the release tag is a marketing tag, so neither matches.
$Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
Import-DumplingsPlugin 'Installer.SevenZipSfx'
$ApplicationIni = Expand-SevenZipSfx -Path $InstallerFile -Name 'core/application.ini' -CollisionAction Rename | Select-Object -First 1
$Context.CurrentState.Version = [regex]::Match((Get-Content -LiteralPath $ApplicationIni -Raw), '(?m)^Version=(.+?)\s*$').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Article = $Object1.SelectSingleNode('//section[@id="release-notes"]//article[@id="' + $ReleaseTag + '" or .//*[contains(@class,"note-version") and normalize-space(.)="' + $ReleaseTag + '"]]')
    if ($Article) {
      # ReleaseTime
      $NoteDate = $Article.SelectSingleNode('.//div[contains(@class,"note-date")]').InnerText.Trim()
      $TaskUpdate.CandidateState.ReleaseTime = [DateTime]::Parse($NoteDate, [System.Globalization.CultureInfo]::GetCultureInfo('en-US'))

      # ReleaseNotes (en-US): the What's-new items are badge spans followed by text spans.
      $Groups = [ordered]@{
        New      = [System.Collections.Generic.List[string]]::new()
        Fixed    = [System.Collections.Generic.List[string]]::new()
        Security = [System.Collections.Generic.List[string]]::new()
      }
      $CurrentGroup = $null
      foreach ($Span in $Article.SelectSingleNode('.//div[contains(@class,"changes")]').SelectNodes('./span')) {
        $Class = $Span.GetAttributeValue('class', '')
        if ($Class -match '(^|\s)badge\s+new(\s|$)') { $CurrentGroup = 'New'; continue }
        if ($Class -match '(^|\s)badge\s+fixed(\s|$)') { $CurrentGroup = 'Fixed'; continue }
        if ($Class -match '(^|\s)badge\s+security(\s|$)') { $CurrentGroup = 'Security'; continue }
        $Text = [System.Net.WebUtility]::HtmlDecode($Span.InnerText.Trim())
        if ($CurrentGroup -and $Text) { $Groups[$CurrentGroup].Add($Text) }
      }
      $Lines = [System.Collections.Generic.List[string]]::new()
      foreach ($GroupName in 'New', 'Fixed', 'Security') {
        if ($Groups[$GroupName].Count -gt 0) {
          $Lines.Add($GroupName)
          foreach ($Item in $Groups[$GroupName]) { $Lines.Add("- $Item") }
          $Lines.Add('')
        }
      }
      while ($Lines.Count -gt 0 -and -not $Lines[$Lines.Count - 1]) { $Lines.RemoveAt($Lines.Count - 1) }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($Lines -join "`n") | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://sval.app/download/#$ReleaseTag"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

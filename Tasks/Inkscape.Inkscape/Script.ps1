param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://inkscape.org/release/all/windows/?pre=0'
  Read-PlaywrightPageContent -Page $Page
} | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[@id="content"]/div/table/tbody/tr[not(contains(./td[2], "dev"))][last()]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.SelectSingleNode('./td[1]').InnerText, 'Inkscape (\d+(?:\.\d+)+)').Groups[1].Value

$Prefix = 'https://inkscape.org'
$Object3 = $Object2.SelectNodes('.//a[@href]') | ForEach-Object -Process { $_.Attributes['href'].Value }

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = Get-RedirectedUrl -Uri (Join-Uri $Prefix $Object3.Where({ $_.EndsWith('.msi') }, 'First')[0])
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Get-RedirectedUrl -Uri (Join-Uri $Prefix $Object3.Where({ $_.EndsWith('.exe') }, 'First')[0])
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    $Object4 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)
      $null = Open-PlaywrightPage -Page $Page -Uri "https://inkscape.org/release/inkscape-$($TaskUpdate.CandidateState.Version)/"
      Read-PlaywrightPageContent -Page $Page
    } | ConvertFrom-Html

    # Remove release date
    $Object4.SelectNodes('//div[@class="notes"]//*[contains(text(), "Released on")]').ForEach({ $_.Remove() })
    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object4.SelectNodes('//div[@class="notes"]/h1[1]/following-sibling::node()') | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://inkscape.org/release/inkscape-$($TaskUpdate.CandidateState.Version)/"
    }
    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://inkscape.org/zh-hans/release/inkscape-$($TaskUpdate.CandidateState.Version)/"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

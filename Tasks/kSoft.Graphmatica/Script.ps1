param($Context)

$Prefix = 'http://www.graphmatica.com/home.html'
$Object1 = Invoke-WebRequest -Uri $Prefix

$InstallerUrlLink = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrlLink.outerHTML, 'Graphmatica (\d+(?:\.[a-zA-Z0-9]+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en'
  InstallerUrl    = $InstallerUrl = Join-Uri $Prefix $InstallerUrlLink.href
}
$Filename = $InstallerUrl | Split-Path -LeafBase
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'da'
  InstallerUrl    = Join-Uri $InstallerUrl "dansk/${Filename}-dk.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'el'
  InstallerUrl    = Join-Uri $InstallerUrl "greek/${Filename}-gr.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'es'
  InstallerUrl    = Join-Uri $InstallerUrl "espanol/${Filename}-es.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'fa'
  InstallerUrl    = Join-Uri $InstallerUrl "farsi/${Filename}-fa.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'fr'
  InstallerUrl    = Join-Uri $InstallerUrl "francais/${Filename}-fr.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'it'
  InstallerUrl    = Join-Uri $InstallerUrl "italiano/${Filename}-it.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'pl'
  InstallerUrl    = Join-Uri $InstallerUrl "polski/${Filename}-pl.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'pt-BR'
  InstallerUrl    = Join-Uri $InstallerUrl "pt-br/${Filename}-pt-BR.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'sv'
  InstallerUrl    = Join-Uri $InstallerUrl "swedish/${Filename}-sv.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'http://www.graphmatica.com/whatsnew.html'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//tr[contains(./td[2], '$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($ReleaseNotesNode.SelectSingleNode('./td[1]').InnerText, 'M/d/yy', $null).ToString('yyyy-MM-dd')

      $ReleaseNotesUrlNode = $ReleaseNotesNode.SelectSingleNode('./td[3]//a')
      if ($ReleaseNotesUrlNode) {
        # ReleaseNotesUrl (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $ReleaseNotesUrl = Join-Uri $ReleaseNotesUrl = $ReleaseNotesUrlNode.Attributes['href'].Value
        }

        $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
        $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h2[contains(text(), `"What's new`") and contains(text(), '$($TaskUpdate.CandidateState.Version)')]")
        if ($ReleaseNotesTitleNode) {
          # ReleaseNotes (en-US)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::div[@class="boxed"]') | Get-TextContent | Format-Text
          }
        } else {
          # ReleaseNotes (en-US)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesNode.SelectSingleNode('./td[3]') | Get-TextContent | Format-Text
          }
        }
      } else {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNode.SelectSingleNode('./td[3]') | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

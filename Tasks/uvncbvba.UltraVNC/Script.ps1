param($Context)

$Prefix = 'https://uvnc.com/downloads/ultravnc.html'
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//th[@class="list-title"]/a[not(contains(., "dev"))]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.InnerText, 'UltraVNC (\d+(?:\.\d+){3})').Groups[1].Value

$Object3 = Invoke-WebRequest -Uri ($Prefix = Join-Uri $Prefix $Object2.Attributes['href'].Value) | ConvertFrom-Html
$Object4 = Invoke-WebRequest -Uri (Join-Uri $Prefix $Object3.SelectSingleNode("//div[contains(@class, 'jd_content') and contains(./div[contains(@class, 'jd_download_title')], '$($Context.CurrentState.Version)') and contains(./div[contains(@class, 'jd_download_title')], 'x86') and not(contains(./div[contains(@class, 'jd_download_title')], 'msi'))]//div[contains(@class, 'jd_url_download_right')]//a").Attributes['href'].Value).Replace('/summary/', '/send/0/')
$Object5 = Invoke-WebRequest -Uri (Join-Uri $Prefix $Object3.SelectSingleNode("//div[contains(@class, 'jd_content') and contains(./div[contains(@class, 'jd_download_title')], '$($Context.CurrentState.Version)') and contains(./div[contains(@class, 'jd_download_title')], 'x64') and not(contains(./div[contains(@class, 'jd_download_title')], 'msi'))]//div[contains(@class, 'jd_url_download_right')]//a").Attributes['href'].Value).Replace('/summary/', '/send/0/')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = [regex]::Match($Object4.Content, "document.location.href='([^']+?)'").Groups[1].Value
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = [regex]::Match($Object5.Content, "document.location.href='([^']+?)'").Groups[1].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    if ($ReleaseNotesUrlLink = $Object1.SelectSingleNode('//a[contains(@href, "//forum.uvnc.com/viewtopic.php")]')) {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = $ReleaseNotesUrlLink.Attributes['href'].Value
      }

      $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='content']/node()[contains(., 'Changelog')]/following-sibling::node()[contains(., '$($Context.CurrentState.Version)')]")
      if ($ReleaseNotesTitleNode) {
        # ReleaseNotes (en-US)
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.InnerText -notmatch '^\s*(?:Version)?\s*\d+(?:\.\d+)+' -and -not ($Node.Name -eq 'br' -and $Node.NextSibling.Name -eq 'br'); $Node = $Node.NextSibling) { $Node }
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (en-US) and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }


  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

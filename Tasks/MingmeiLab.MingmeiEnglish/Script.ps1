param($Context)

# Version and installer come from the official download page, which lists one current timestamp build.
$Page = Invoke-WebRequest -Uri 'https://english.mingmeilab.com/download/'
if ($Page.Content -notmatch 'Mingmei-English-(\d{12})\.windows-x64\.exe\.zip') {
  throw 'No Windows x64 download link found on the official download page'
}

# Version
$Context.CurrentState.Version = $Matches[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'nullsoft'
  InstallerUrl        = "https://mingmei-english-downloads.pages.dev/releases/Mingmei-English-$($Context.CurrentState.Version).windows-x64.exe.zip"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # The archive wraps the versioned NSIS setup executable at its root.
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{
    RelativeFilePath = @($Archive.Entries | Where-Object { $_.FullName -match '\.exe$' })[0].FullName
  })
  $Archive.Dispose()

  try {
    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://english.mingmeilab.com/download/#release-notes'
    }

    $PageHtml = $Page | ConvertFrom-Html
    $ReleaseItem = $PageHtml.SelectSingleNode("//details[@id='release-$($Update.CandidateState.Version)']")
    if ($ReleaseItem) {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = $ReleaseItem.SelectSingleNode('.//time').GetAttributeValue('datetime', '') | Get-Date -Format 'yyyy-MM-dd'

      $ListNode = $ReleaseItem.SelectSingleNode('./ul')
      $ReleaseNotes = for ($Item = $ListNode.ChildNodes[0]; $Item; $Item = $Item.NextSibling) {
        if ($Item.Name -eq 'li') { "$($Item.SelectSingleNode('./strong').InnerText.Trim())：$($Item.SelectSingleNode('./span').InnerText.Trim())" }
      }
      # ReleaseNotes (zh-CN)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes | ConvertTo-UnorderedList | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release notes entry for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

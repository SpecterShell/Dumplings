param($Context)

# x64
$Object1 = (Invoke-WebRequest -Uri 'https://updates.emeditor.com/emed64_updates5u.txt' | Read-ResponseContent | ConvertFrom-Ini).GetEnumerator().Where({ $_.Name.StartsWith('update64') }, 'First')[0].Value

# Version
$Context.CurrentState.Version = $Object1.Version

# RealVersion
$Context.CurrentState.RealVersion = $Object1.ProductVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Object1.ReleaseDate, 'dd/MM/yyyy', $null).Tostring('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = 'https://www.emeditor.com/blog/'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # Blog posts cover one minor release and keep each patch version in its own section.
    $MinorVersion = $TaskUpdate.CandidateState.RealVersion -replace '^(\d+\.\d+).*$', '$1'
    $VersionAnchor = 'v' + ($TaskUpdate.CandidateState.RealVersion -replace '\.', '')
    $ReleaseNotesLinkNode = $Object2.SelectSingleNode("//a[contains(@href, '/emeditor-core/') and contains(normalize-space(.), '$MinorVersion')]")
    if ($ReleaseNotesLinkNode) {
      $ReleaseNotesPostUrl = Join-Uri $ReleaseNotesUrl $ReleaseNotesLinkNode.Attributes['href'].Value
      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesPostUrl | ConvertFrom-Html
      $ReleaseNotesNode = $Object3.SelectSingleNode("//div[contains(concat(' ', normalize-space(@class), ' '), ' page-content ')]")
      $ReleaseNotesTitleNode = if ($ReleaseNotesNode) { $ReleaseNotesNode.SelectSingleNode("./h2[starts-with(@id, '$VersionAnchor')]") }
    }
    if (-not $ReleaseNotesLinkNode) {
      $ReleaseNotesPostUrl = $ReleaseNotesUrl
      $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[starts-with(@id, '$VersionAnchor')]")
    }
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = @($ReleaseNotesTitleNode)
      for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
        $ReleaseNotesNodes += $Node
      }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesPostUrl
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrlCN = 'https://zh-cn.emeditor.com/blog/'
    }

    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrlCN | ConvertFrom-Html

    $ReleaseNotesLinkNode = $Object3.SelectSingleNode("//a[contains(@href, '/emeditor-core/') and contains(normalize-space(.), '$MinorVersion')]")
    if ($ReleaseNotesLinkNode) {
      $ReleaseNotesPostUrl = Join-Uri $ReleaseNotesUrlCN $ReleaseNotesLinkNode.Attributes['href'].Value
      $Object4 = Invoke-WebRequest -Uri $ReleaseNotesPostUrl | ConvertFrom-Html
      $ReleaseNotesCNNode = $Object4.SelectSingleNode("//div[contains(concat(' ', normalize-space(@class), ' '), ' page-content ')]")
      $ReleaseNotesCNTitleNode = if ($ReleaseNotesCNNode) { $ReleaseNotesCNNode.SelectSingleNode("./h2[starts-with(@id, '$VersionAnchor')]") }
    }
    if (-not $ReleaseNotesLinkNode) {
      $ReleaseNotesPostUrl = $ReleaseNotesUrlCN
      $ReleaseNotesCNTitleNode = $Object3.SelectSingleNode("//h2[starts-with(@id, '$VersionAnchor')]")
    }
    if ($ReleaseNotesCNTitleNode) {
      # ReleaseNotes (zh-CN)
      $ReleaseNotesCNNodes = @($ReleaseNotesCNTitleNode)
      for ($Node = $ReleaseNotesCNTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
        $ReleaseNotesCNNodes += $Node
      }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNNodes | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesPostUrl
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) and ReleaseNotesUrl (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

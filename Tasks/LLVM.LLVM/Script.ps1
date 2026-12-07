param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/llvm/llvm-project/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^llvmorg-'

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture  = 'x86'
#   InstallerType = 'wix'
#   InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name.Contains('win32') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name.Contains('win64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
if ($Asset = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name.Contains('woa64') }, 'First')) {
  $Context.CurrentState.Installer += [ordered]@{
    Architecture  = 'arm64'
    InstallerType = 'wix'
    InstallerUrl  = $Asset[0].browser_download_url | ConvertTo-UnescapedUri
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }

    $Object2 = Invoke-RestMethod -Uri 'https://discourse.llvm.org/c/announce/46.json'

    if ($ReleaseNotesUrlObject = $Object2.topic_list.topics.Where({ $_.title.Contains($Context.CurrentState.Version) }, 'First')) {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = "https://discourse.llvm.org/t/$($ReleaseNotesUrlObject[0].slug)/$($ReleaseNotesUrlObject[0].id)"
      }

      $Object3 = Invoke-RestMethod -Uri "https://discourse.llvm.org/t/$($ReleaseNotesUrlObject[0].slug)/$($ReleaseNotesUrlObject[0].id).json"
      $ReleaseNotesObject = $Object3.post_stream.posts[0].cooked | ConvertFrom-Html
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode('/*[(self::h1 or self::h2) and text()="Changes" or contains(text(), "Release Notes")]')
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h1' -and $Node.Name -ne $ReleaseNotesTitleNode.Name; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
}
$SubmissionOptions = [ordered]@{}
if ('Changed' -in $TaskUpdate.StatusFlags -and 'Updated' -notin $TaskUpdate.StatusFlags) {
  $SubmissionOptions['IgnorePRCheck'] = $true
}
if ($TaskUpdate.ShouldMessage) {
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
}

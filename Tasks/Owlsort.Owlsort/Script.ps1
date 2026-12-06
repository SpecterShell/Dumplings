param($Context)

$Feed = Invoke-RestMethod -Uri 'https://dl.owlsort.com/windows/releases.win.json'
$Full = @($Feed.Assets) | Where-Object { $_.Type -eq 'Full' -and $_.PackageId -eq 'OwlsortApp' } | Select-Object -First 1

# Version
$Context.CurrentState.Version = $Full.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://dl.owlsort.com/windows/Owlsort-$($Context.CurrentState.Version)-win-Setup.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesObject = $Full.NotesMarkdown | Convert-MarkdownToHtml -Extensions 'advanced', 'hardlinebreak'
    $ZhNodes = [Collections.Generic.List[object]]::new()
    $EnNodes = [Collections.Generic.List[object]]::new()
    $InEnglish = $false
    foreach ($Node in $ReleaseNotesObject.ChildNodes) {
      if ($Node.Name -eq 'hr') {
        $InEnglish = $true
        continue
      }
      if ($InEnglish) { $EnNodes.Add($Node) } else { $ZhNodes.Add($Node) }
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $EnNodes | Get-TextContent | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ZhNodes | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

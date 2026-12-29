param($Context)

$Session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
$null = Invoke-WebRequest -Uri 'https://shurufa.sogou.com/windows' -UserAgent $DumplingsBrowserUserAgent -WebSession $Session
$Object1 = Invoke-WebRequest -Uri 'https://shurufa.sogou.com/windows' -UserAgent $DumplingsBrowserUserAgent -WebSession $Session | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//script[contains(., "window.IFE")]').InnerHtml | Get-EmbeddedJson -StartsFrom 'window.IFE = ' | ConvertFrom-Json
$Object3 = $Object2.data.downloadConfig | ConvertFrom-Json

# Version
$Context.CurrentState.Version = [regex]::Match($Object3.windows.normal, '(\d+(?:\.\d+)+[a-zA-Z]?)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    $InstallerFile = Get-TempFile -Uri $Object3.windows.normal
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerUrl = "https://ime.gtimg.com/pc/build/_sogou_pinyin_$($Context.CurrentState.RealVersion)_0.exe"
    }
    Remove-Item -Path $InstallerFile -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

    try {
      $Object3 = Invoke-WebRequest -Uri 'https://pinyin.sogou.com/changelog.php' | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//*[@class='changebox']/h2[contains(text(), '$($Context.CurrentState.Version -creplace 'a$', '')')]")
      if (-not $ReleaseNotesTitleNode -and $Context.CurrentState.Version -match '^(\d+\.\d+)\.') {
        $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//*[@class='changebox']/h2[contains(text(), '$($Matches[1])')]")
      }
      if ($ReleaseNotesTitleNode) {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '(20\d{2}\W+\d{1,2}\W+\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (zh-CN)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}

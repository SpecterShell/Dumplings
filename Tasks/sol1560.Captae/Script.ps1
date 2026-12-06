param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/sol1560/Captae/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      foreach ($Locale in 'zh-CN', 'en-US') {
        $Document = $ReleaseNotesObject.CloneNode($true)
        foreach ($Node in $Document.SelectNodes('./p|./ul/li')) {
          if (($Node.InnerText -match '[\u4e00-\u9fff]') -ne ($Locale -eq 'zh-CN')) {
            $Node.Remove()
          }
        }

        $Skip = $false
        $SkippedHeadingLevel = 0
        $ReleaseNotesNodes = for ($Node = $Document.FirstChild; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match '从 .+ 升级 / Upgrading|下载 / Downloads|许可证 / License'
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
            $Labels = $Node.InnerText -split ' / ', 2
            if ($Labels.Count -eq 2) {
              $Node.InnerHtml = [System.Net.WebUtility]::HtmlEncode($Labels[$Locale -eq 'en-US' ? 1 : 0])
            }
          }
          if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA256|setup\.exe')) { $Node }
        }

        # ReleaseNotes ($Locale)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = $Locale
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

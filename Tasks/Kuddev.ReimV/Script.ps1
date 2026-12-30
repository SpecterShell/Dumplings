param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') -and $_.name -match '^reimv-\d' -and $_.name -match 'windows' -and $_.name -match 'amd64|x64' } -Label 'Windows x64 launcher zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $SectionList = [System.Collections.Generic.List[object]]::new()
      $CurrentHeading = ''
      $CurrentNodes = [System.Collections.Generic.List[object]]::new()
      for ($Node = $ReleaseNotesObject.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'hr' -or $Node.Name -match '^h[1-3]$') {
          if ($CurrentNodes.Count -gt 0) {
            $SectionList.Add([pscustomobject]@{ Heading = $CurrentHeading; Nodes = $CurrentNodes.ToArray() })
            $CurrentNodes = [System.Collections.Generic.List[object]]::new()
          }
          if ($Node.Name -match '^h[1-3]$') {
            $CurrentHeading = $Node.InnerText.Trim()
            $CurrentNodes.Add($Node)
          } else {
            $CurrentHeading = ''
          }
        } else {
          $CurrentNodes.Add($Node)
        }
      }
      if ($CurrentNodes.Count -gt 0) {
        $SectionList.Add([pscustomobject]@{ Heading = $CurrentHeading; Nodes = $CurrentNodes.ToArray() })
      }

      $ZhNodes = [System.Collections.Generic.List[object]]::new()
      $EnNodes = [System.Collections.Generic.List[object]]::new()
      foreach ($Section in $SectionList) {
        if ($Section.Heading -match '下载哪个文件|下载说明|Which file should I download|Downloads?|校验') { continue }
        $Text = ($Section.Nodes | Get-TextContent | Format-Text)
        if ([string]::IsNullOrWhiteSpace($Text)) { continue }
        $CjkCount = ([regex]::Matches($Text, '[\p{IsCJKUnifiedIdeographs}]')).Count
        $LatinCount = ([regex]::Matches($Text, '[A-Za-z]')).Count
        if ($CjkCount -gt 0 -and ($CjkCount * 3 -ge $LatinCount -or $Section.Heading -match '[\p{IsCJKUnifiedIdeographs}]')) {
          foreach ($N in $Section.Nodes) { $ZhNodes.Add($N) }
        } else {
          foreach ($N in $Section.Nodes) { $EnNodes.Add($N) }
        }
      }

      if ($ZhNodes.Count -gt 0) {
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhNodes | Get-TextContent | Format-Text
        }
      }
      if ($EnNodes.Count -gt 0) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnNodes | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
    # ReleaseNotesUrl (zh-CN)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

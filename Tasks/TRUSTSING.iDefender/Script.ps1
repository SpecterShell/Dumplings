param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    # ReleaseNotesUrl (zh-CN)
    $State.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://idefender.trustsing.com/changelog'
    }

    Import-DumplingsPlugin 'Browser.Playwright'
    $Object2 = Invoke-PlaywrightFetch -Uri $ReleaseNotesUrl -Stealth -Headless -WaitMilliseconds 2000 | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='markdown-body']/h3[contains(., '$($State.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) {
        if (-not $Node.Attributes.Contains('data-v-app')) {
          $Node
        }
      }
      # ReleaseNotes (zh-CN)
      $State.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (zh-CN)
      $State.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + $ReleaseNotesTitleNode.Attributes['id'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) and ReleaseNotesUrl (zh-CN) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://trustsing.com/publish/iDefender.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  LegacyBaseline        = @(
    @{
      Validator = 'LastModified'
      Values    = @($Context.LastState['LastModified'])
    }
  )
  ReadVersion           = { param($Path) Read-FileVersionFromExe -Path $Path }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

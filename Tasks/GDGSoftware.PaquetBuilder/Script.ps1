param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    $Object4 = Invoke-WebRequest -Uri 'https://www.installpackbuilder.com/download/changelog' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object4.SelectSingleNode("//div[contains(./h2, '$($State.Version.Split('.')[0..1] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $State.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value,
        [string[]]@(
          "MMMM d, yyyy"
          "MMMM d, yyyy"
          "MMMM d, yyyy"
          "MMMM d, yyyy"
        ),
        (Get-Culture -Name 'en-US'),
        [System.Globalization.DateTimeStyles]::None
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.installpackbuilder.com/pbinst.exe'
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

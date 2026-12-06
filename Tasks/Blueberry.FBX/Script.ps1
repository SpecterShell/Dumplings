param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://fbx.gg/change-history/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@data-widget_type='button.default' and contains(., 'V$($CandidateState.Version.Split('.')[0..1] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseTimeNode = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::div[@data-widget_type="heading.default"]')
      if ($ReleaseTimeNode) {
        # ReleaseTime
        $CandidateState.ReleaseTime = [datetime]::ParseExact(
          [regex]::Match(
            $ReleaseTimeNode.InnerText,
            '(\d{1,2}(?:st|nd|rd|th)\W+[a-zA-Z]+\W+20\d{2})'
          ).Groups[1].Value,
          [string[]]@(
            "d'st' MMMM yyyy"
            "d'nd' MMMM yyyy"
            "d'rd' MMMM yyyy"
            "d'th' MMMM yyyy"
          ),
          (Get-Culture -Name 'en-US'),
          [System.Globalization.DateTimeStyles]::None
        ).ToString('yyyy-MM-dd')

        $ReleaseNotesNodes = for ($Node = $ReleaseTimeNode.NextSibling; $Node -and -not ($Node.Attributes.Contains('data-widget_type') -and $Node.Attributes['data-widget_type'].Value -eq 'divider.default'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($CandidateState.Version)"
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Attributes.Contains('data-widget_type') -and $Node.Attributes['data-widget_type'].Value -eq 'divider.default'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://files.flashbackrecorder.com/bbfbx.exe'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  Method        = 'GET'
  RequestKey    = "browser-ua-get-v1:$DumplingsBrowserUserAgent"
  Probe         = { param($Uri, $Options) Get-WebResponseHeader -Uri $Uri -Method $Options.Method -UserAgent $DumplingsBrowserUserAgent }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate

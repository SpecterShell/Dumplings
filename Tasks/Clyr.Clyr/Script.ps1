param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = 'https://clyr-privacy.vercel.app/ClyrSetup.exe'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = {
    param($Path)
    $Version = Read-ProductVersionFromExe -Path $Path
    if ([string]::IsNullOrWhiteSpace($Version)) {
      throw 'The installer did not provide a ProductVersion.'
    }
    $Version.Trim()
  }
}
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://clyr-privacy.vercel.app/release-notes'
    }

    $ReleaseNotesPage = Invoke-WebRequest -Uri $ReleaseNotesUrl
    if ($ReleaseNotesPage.Content -match 'src="(/assets/index-[^"]+\.js)"') {
      $Bundle = (Invoke-WebRequest -Uri "https://clyr-privacy.vercel.app$($Matches[1])").Content
      $EscapedVersion = [regex]::Escape($Update.CandidateState.Version)
      $ObjectMatch = [regex]::Match($Bundle, "\{version:``v?${EscapedVersion}``,dateLabel:``([^``]+)``,intro:``([^``]+)``,highlights:\[(.*?)\],added:\[(.*?)\](?:,installing:``[^``]*``)?,limitations:\[(.*?)\]\}")
      if ($ObjectMatch.Success) {
        # ReleaseTime
        $Update.CandidateState.ReleaseTime = [datetime]::Parse($ObjectMatch.Groups[1].Value, [cultureinfo]::InvariantCulture)

        $Lines = [System.Collections.Generic.List[string]]::new()
        $Lines.Add($ObjectMatch.Groups[2].Value)

        $Highlights = [regex]::Matches($ObjectMatch.Groups[3].Value, '\{h:`([^`]+)`,p:`([^`]+)`\}')
        if ($Highlights.Count -gt 0) {
          $Lines.Add('Highlights')
          foreach ($Item in $Highlights) {
            $Lines.Add("- $($Item.Groups[1].Value): $($Item.Groups[2].Value)")
          }
        }

        $Added = [regex]::Matches($ObjectMatch.Groups[4].Value, '`([^`]+)`')
        if ($Added.Count -gt 0) {
          $Lines.Add('Added')
          foreach ($Item in $Added) {
            $Lines.Add("- $($Item.Groups[1].Value)")
          }
        }

        $Limitations = [regex]::Matches($ObjectMatch.Groups[5].Value, '`([^`]+)`')
        if ($Limitations.Count -gt 0) {
          $Lines.Add('Known Limitations')
          foreach ($Item in $Limitations) {
            $Lines.Add("- $($Item.Groups[1].Value)")
          }
        }

        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = ($Lines -join "`n") | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

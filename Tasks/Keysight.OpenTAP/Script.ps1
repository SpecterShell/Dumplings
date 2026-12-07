param($Context)

$Query = @'
query Query {
  objects(
    name: "OpenTAP",
    version: "",
    os: "Windows",
    architecture: "x64",
    directory: "/Packages/"
  ) {
    date
    version
  }
}
'@

$Object1 = (Invoke-RestMethod -Uri 'https://packages.opentap.io/4.0/Query' -Method Post -Body (@{ query = $Query } | ConvertTo-Json -Compress) -ContentType 'application/json')

# Version
$Context.CurrentState.Version = $Object1.data.objects[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://packages.opentap.io/4.0/Objects/www/OpenTAP.exe?format=full&version=$($Context.CurrentState.Version.Split('+')[0])"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.data.objects[0].date.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://github.com/opentap/opentap/releases'
    }

    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/opentap/opentap/releases/tags/v$($TaskUpdate.CandidateState.Version.Split('+')[0])"

    if ($Object2) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= $Object2.published_at.ToUniversalTime()

      if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
        $ReleaseNotesObject = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and -not $Node.InnerText.Contains('Binaries are available from SourceForge'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2.html_url
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

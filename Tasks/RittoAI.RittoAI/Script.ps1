param($Context)

$Response = Invoke-RestMethod -Uri 'https://api.ritto.ai/releases/latest'
$Data = $Response.data

# Version
$Context.CurrentState.Version = $Data.version -replace '^v'

# Installer
$DownloadUri = [System.Uri]$Data.platforms.'windows-x86_64'.url
$Token = [System.Web.HttpUtility]::ParseQueryString($DownloadUri.Query)['id'].Split('.')[0]
$Payload = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($Token.Replace('-', '+').Replace('_', '/').PadRight(($Token.Length + 3) -band -bnot 3, '='))) | ConvertFrom-Json
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Payload.sourceUrl | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = [datetime]::Parse($Data.pub_date).ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Data.notes) {
      $ReleaseNotesDocument = $Data.notes | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node -eq $ReleaseNotesDocument.ChildNodes[0] -and $Node.Name -match '^h[1-6]$') {
          continue
        }
        $Node
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update

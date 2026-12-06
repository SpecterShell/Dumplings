param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$CandidateState)
  try {
    $Query = @'
{
  product(
    id: "ca479cc2-0fb8-4ebf-8131-dcac2bfdc485"
    productType: application
    productVariant: release
  ) {
    ... on ProductApplication {
      latestVersion
      releaseDate
      whatIsNew
      assets(os: win) {
        packageFileRefreshUrl
        version
      }
    }
  }
}
'@

    $Object2 = Invoke-RestMethod -Uri 'https://cosmos-customer-webservice.azurewebsites.net/graphql' -Method Post -Body (
      @{ query = $Query } | ConvertTo-Json -Compress
    ) -ContentType 'application/json'

    if ($Object2.data.product.whatIsNew.Contains($CandidateState.Version.Split('.')[0..2] -join '.')) {
      # ReleaseTime
      $CandidateState.ReleaseTime = $Object2.data.product.releaseDate.ToUniversalTime()

      # ReleaseNotes (en-US)
      $CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2.data.product.whatIsNew | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://muse-cdn.com/Muse_Hub.exe'
}

$DirectETagUpdate = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator     = 'ETag'
  LegacyState   = @{ ValidatorField = 'ETag' }
  ReadVersion   = { param($InstallerFile) $InstallerFile | Read-ProductVersionFromExe }
  AllowRollback = $true
}
if ($DirectETagUpdate.NeedsMetadata) { Get-ReleaseNotes -CandidateState $DirectETagUpdate.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $DirectETagUpdate

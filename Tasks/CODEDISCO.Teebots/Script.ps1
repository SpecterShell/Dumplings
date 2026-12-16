param($Context)

$Endpoints = @(
  [ordered]@{
    Architecture = 'x64'
    SourceUrl    = 'https://teebots.ai/download/windows'
    UrlPattern   = '^https://release\.teebots\.ai/(\d+(?:\.\d+)+)/teebots-setup-\1-amd64\.exe$'
  }
  [ordered]@{
    Architecture = 'arm64'
    SourceUrl    = 'https://teebots.ai/download/windows-arm'
    UrlPattern   = '^https://release\.teebots\.ai/(\d+(?:\.\d+)+)/teebots-setup-\1-arm64\.exe$'
  }
)

$Versions = [ordered]@{}

# Installer
foreach ($Endpoint in $Endpoints) {
  $Response = Invoke-WebRequest -Method Head -Uri $Endpoint.SourceUrl
  $InstallerUrl = $Response.BaseResponse?.RequestMessage?.RequestUri?.AbsoluteUri
  if ([string]::IsNullOrWhiteSpace($InstallerUrl)) {
    throw "Failed to resolve redirected URL for $($Endpoint.Architecture) from '$($Endpoint.SourceUrl)'."
  }

  $Match = [regex]::Match($InstallerUrl, $Endpoint.UrlPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
  if (-not $Match.Success) {
    throw "Unexpected redirected URL for $($Endpoint.Architecture): '$InstallerUrl'."
  }

  $Versions[$Endpoint.Architecture] = $Match.Groups[1].Value
  $Context.CurrentState.Installer += [ordered]@{
    Architecture  = $Endpoint.Architecture
    InstallerType = 'nullsoft'
    InstallerUrl  = $InstallerUrl
  }
}

if ($Versions['x64'] -cne $Versions['arm64']) {
  throw "Inconsistent versions between architectures: x64 ($($Versions['x64'])) and arm64 ($($Versions['arm64']))."
}

# Version
$Context.CurrentState.Version = $Versions['x64']

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate

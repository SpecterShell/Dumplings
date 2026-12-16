#Requires -Version 7.6
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Preference.Dry -or !$Context.Preference.EnableSubmit -or $Context.RootPath -cne $env:DUMPLINGS_ICE_PUBLISHER_ROOT) {
  throw 'Publisher replay requires an isolated Dry runner.'
}
$global:PublisherIceReplay = @{
  Fixture    = Get-Content -LiteralPath (Join-Path $Context.RootPath 'responses.json') -Raw | ConvertFrom-Json -AsHashtable
  Requests   = [Collections.Generic.List[string]]::new()
  Denied     = [Collections.Generic.List[string]]::new()
  Deliveries = [Collections.Generic.List[object]]::new()
  Submit     = Get-Command Submit-DumplingsIceMetadata -ErrorAction Stop
}

function global:Invoke-WebRequest {
  [CmdletBinding()]
  param ([uri]$Uri)

  $replay = $global:PublisherIceReplay
  $replay.Requests.Add($Uri.AbsoluteUri)
  switch -CaseSensitive ($Uri.AbsoluteUri) {
    'https://www.drumlinsecurity.com/javelindownloads.php' {
      @{ Links = @(@{ href = 'kits/windows/javelinpro3.1.0.48setup.exe' }, @{ href = $replay.Fixture.Installer }) }
    }
    'https://www.drumlinsecurity.com/releasenotes.php' { @{ Content = $replay.Fixture.Html } }
    default { $replay.Denied.Add("HTTP $Uri"); throw "Unexpected publisher replay request: $Uri" }
  }
}

function Set-PublisherReplayBoundary ($Owner, $Name, [scriptblock]$Implementation) {
  $module = (Get-Command $Owner -ErrorAction Stop).Module
  & $module {
    param ($Name, $Implementation)
    Set-Item -Path "Function:script:$Name" -Value $Implementation
  } $Name $Implementation
}

$github = {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$Method = 'Get', $Body, $Token, $MaximumRetryCount)
  if ($Uri.AbsoluteUri -ceq 'https://api.github.com/user' -and $Method -ieq 'Get') { return @{ login = 'offline' } }
  $global:PublisherIceReplay.Denied.Add("GitHub $Method $Uri")
  throw "Unexpected GitHub request: $Method $Uri"
}
foreach ($command in 'Get-WinGetGitHubApiTokenUser', 'Submit-DumplingsIceMetadata') {
  Set-PublisherReplayBoundary $command Invoke-GitHubApi $github
}
$legacyHandlers = @{}
$existingLegacy = Get-DumplingsTaskDeliveryProvider -Kind 'Legacy'
if ($existingLegacy) { foreach ($k in $existingLegacy.Keys) { $legacyHandlers[$k] = $existingLegacy[$k] } }
$legacyHandlers['SubmitIceMetadata'] = {
  param ($Context, $Item, [Collections.IDictionary]$Values)
  $delivery = [ordered]@{ Target = $Item.Target; Values = $Values; Outcome = $null }
  $global:PublisherIceReplay.Deliveries.Add($delivery)
  $delivery.Outcome = & $global:PublisherIceReplay.Submit -Context $Context -Item $Item -Values $Values
  $delivery.Outcome
}
Register-DumplingsTaskDeliveryProvider -Kind 'Legacy' -Handlers $legacyHandlers
Set-PublisherReplayBoundary Send-DumplingsTaskMessage Send-QueuedTelegramMessage {
  [CmdletBinding()]
  param ($Message, [switch]$AsMarkdown, $QueueKey, $SessionKey)
  $global:PublisherIceReplay.Denied.Add('Telegram queue')
  throw 'The Dry replay attempted to queue a message.'
}
Set-PublisherReplayBoundary Update-WinGetManifest Invoke-WinGetInstallerDownload {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$DestinationPath)
  if ($Uri.AbsoluteUri -cne $global:PublisherIceReplay.Fixture.Installer) {
    $global:PublisherIceReplay.Denied.Add("Installer $Uri")
    throw "Unexpected installer: $Uri"
  }
  [IO.File]::WriteAllText($DestinationPath, "fixture:$Uri")
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-PublisherReplayBoundary Update-WinGetManifest Get-WebResponseHeader {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$Method, [int]$ConnectionTimeoutSeconds)
  if ($Uri.AbsoluteUri -cne $global:PublisherIceReplay.Fixture.Installer) {
    $global:PublisherIceReplay.Denied.Add("Installer headers $Uri")
    throw "Unexpected installer header request: $Uri"
  }
  @{ Headers = @{} }
}

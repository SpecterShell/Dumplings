#Requires -Version 7.6
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Preference.Dry -or !$Context.Preference.EnableSubmit -or $Context.RootPath -cne $env:DUMPLINGS_ICE_FEED_ROOT) {
  throw 'Feed fixtures can only run in the isolated Dry project.'
}
$global:IceFeedReplay = @{
  Plan   = Get-Content -LiteralPath "$($Context.RootPath)/http.json" -Raw | ConvertFrom-Json -AsHashtable
  Requests = [Collections.Generic.List[string]]::new(); Denied = [Collections.Generic.List[string]]::new(); Deliveries = [Collections.Generic.List[object]]::new()
  Submit = Get-Command Submit-DumplingsIceMetadata -ErrorAction Stop
}

function global:Get-IceFeedFixture ([uri]$Uri) {
  $replay = $global:IceFeedReplay
  $replay.Requests.Add($Uri.AbsoluteUri)
  if (!$replay.Plan.Http.Contains($Uri.AbsoluteUri)) {
    $replay.Denied.Add("HTTP $Uri")
    throw "Unexpected feed fixture request: $Uri"
  }
  $body = $replay.Plan.Http[$Uri.AbsoluteUri]
  if ($body -is [string] -and $body.StartsWith('<fixture ')) { ([xml]$body).DocumentElement.ChildNodes }
  elseif ($body -is [string] -and $body.StartsWith('<updateDescriptor>')) { [xml]$body }
  else { $body }
}

function global:Invoke-RestMethod {
  [CmdletBinding()]
  param ([uri]$Uri)
  Get-IceFeedFixture $Uri
}
function global:Invoke-WebRequest {
  [CmdletBinding()]
  param ([uri]$Uri, [int]$MaximumRetryCount, [switch]$SkipHttpErrorCheck)
  Get-IceFeedFixture $Uri
}

function Set-FeedBoundary ($Owner, $Name, [scriptblock]$Implementation) {
  $module = (Get-Command $Owner -ErrorAction Stop).Module
  & $module {
    param ($Name, $Implementation)
    Set-Item -Path "Function:script:$Name" -Value $Implementation
  } $Name $Implementation
}

$github = {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$Method = 'Get', $Body, $Token, $MaximumRetryCount)
  if ($Method -ieq 'Get' -and $Uri.AbsoluteUri -ceq 'https://api.github.com/user') { return @{ login = 'offline' } }
  $global:IceFeedReplay.Denied.Add("GitHub $Method $Uri")
  throw "Unexpected GitHub request: $Method $Uri"
}
foreach ($owner in 'Get-WinGetGitHubApiTokenUser', 'Submit-DumplingsIceMetadata') { Set-FeedBoundary $owner Invoke-GitHubApi $github }
$legacyHandlers = @{}
$existingLegacy = Get-DumplingsTaskDeliveryProvider -Kind 'Legacy'
if ($existingLegacy) { foreach ($k in $existingLegacy.Keys) { $legacyHandlers[$k] = $existingLegacy[$k] } }
$legacyHandlers['SubmitIceMetadata'] = {
  param ($Context, $Item, [Collections.IDictionary]$Values)
  $delivery = [ordered]@{ Target = $Item.Target; Values = $Values; Outcome = $null }
  $global:IceFeedReplay.Deliveries.Add($delivery)
  $delivery.Outcome = & $global:IceFeedReplay.Submit -Context $Context -Item $Item -Values $Values
  $delivery.Outcome
}
Register-DumplingsTaskDeliveryProvider -Kind 'Legacy' -Handlers $legacyHandlers
Set-FeedBoundary Send-DumplingsTaskMessage Send-QueuedTelegramMessage {
  [CmdletBinding()]
  param ($Message, [switch]$AsMarkdown, $QueueKey, $SessionKey)
  $global:IceFeedReplay.Denied.Add('Telegram queue')
  throw 'The Dry replay attempted to queue a message.'
}
Set-FeedBoundary Update-WinGetManifest Invoke-WinGetInstallerDownload {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$DestinationPath)
  if ($Uri.AbsoluteUri -cnotin $global:IceFeedReplay.Plan.Installers) {
    $global:IceFeedReplay.Denied.Add("Installer $Uri")
    throw "Unexpected installer: $Uri"
  }
  [IO.File]::WriteAllText($DestinationPath, "fixture:$Uri")
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-FeedBoundary Update-WinGetManifest Get-WebResponseHeader {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$Method, [int]$ConnectionTimeoutSeconds)
  if ($Uri.AbsoluteUri -cnotin $global:IceFeedReplay.Plan.Installers) {
    $global:IceFeedReplay.Denied.Add("Installer headers $Uri")
    throw "Unexpected installer header request: $Uri"
  }
  @{ Headers = @{} }
}

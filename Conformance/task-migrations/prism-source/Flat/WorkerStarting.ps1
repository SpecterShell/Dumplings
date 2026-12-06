#Requires -Version 7.4
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

function Assert-FlatModules {
  param ([Collections.IDictionary]$Hook)
  $legacyRoot = (Join-Path $Hook.Preference['PrismRepository'] 'Modules/Dumplings.Plugins') + [IO.Path]::DirectorySeparatorChar
  foreach ($module in Get-Module -All) {
    if ($module.Name -eq 'PackageModule' -or ($module.Path -and $module.Path.StartsWith($legacyRoot, [StringComparison]::OrdinalIgnoreCase))) {
      throw "Flat Prism replay loaded the PackageModule umbrella or checkout source: $($module.Path)"
    }
  }
}

Assert-FlatModules $Context
$stageModules = [IO.Path]::GetFullPath($Context.Preference['PrismStageModules']) + [IO.Path]::DirectorySeparatorChar
$commands = [ordered]@{}
foreach ($name in @(
    'Invoke-GitHubApi', 'New-DumplingsPackageTaskContext', 'Get-DumplingsTaskUpdate', 'Complete-DumplingsTaskUpdate',
    'Write-DumplingsTaskState', 'Send-QueuedTelegramMessage', 'Send-WinGetManifest', 'Update-WinGetManifest',
    'Test-WinGetManifest', 'Convert-MarkdownToHtml', 'Get-TextContent', 'Format-Text', 'ConvertTo-UnescapedUri'
  )) {
  $command = Get-Command -Name $name -ErrorAction Stop
  if (!$command.Module.Path -or !$command.Module.Path.StartsWith($stageModules, [StringComparison]::OrdinalIgnoreCase)) {
    throw "$name is not owned by the flat Prism installation: $($command.Module.Path)"
  }
  $commands[$name] = $command.Module.Path
}

$global:PrismFlatReplay = @{
  Release        = Get-Content -LiteralPath (Join-Path $Context.RootPath 'release-input.json') -Raw | ConvertFrom-Json
  Events         = [Collections.Generic.List[string]]::new()
  Printed        = [Collections.Generic.List[string]]::new()
  Messages       = [Collections.Generic.List[object]]::new()
  Variant        = $Context.Preference['PrismVariant']
  ExpectedCaller = if ($Context.Preference['PrismVariant'] -eq 'Frozen') {
    [IO.Path]::GetFullPath((Join-Path $Context.RootPath 'Tasks/qyzhg.Prism/Frozen.ps1'))
  } else {
    [IO.Path]::GetFullPath((Join-Path $stageModules 'Source.GitHubRelease/Libraries/Read-GitHubRelease.ps1'))
  }
}

# These overrides are installed separately in each worker, at the I/O boundary.
function Set-FlatCommandDouble ($ModuleCommand, $Name, [scriptblock]$Implementation) {
  $module = (Get-Command -Name $ModuleCommand -ErrorAction Stop).Module
  & $module {
    param ($Name, $Implementation)
    Set-Item -Path "Function:script:$Name" -Value $Implementation
  } $Name $Implementation
}

Set-FlatCommandDouble Invoke-GitHubApi Invoke-GitHubApi {
  [CmdletBinding()]
  param ([uri]$Uri)
  if ($Uri.AbsoluteUri -cne 'https://api.github.com/repos/qyzhg/prism/releases/latest') {
    throw "Unexpected GitHub request: $Uri"
  }
  $caller = @(Get-PSCallStack | Where-Object ScriptName | ForEach-Object { [IO.Path]::GetFullPath($_.ScriptName) })
  if ($global:PrismFlatReplay.ExpectedCaller -notin $caller) {
    throw "Expected release caller $($global:PrismFlatReplay.ExpectedCaller); got $($caller -join ', ')"
  }
  $global:PrismFlatReplay.Events.Add('Release')
  $global:PrismFlatReplay.Release
}
Set-FlatCommandDouble Send-WinGetManifest Get-WinGetGitHubApiTokenUser { @{ login = 'offline' } }
Set-FlatCommandDouble Send-WinGetManifest Get-WinGetGitHubBranch { throw 'Offline replay requires local reference manifests.' }
Set-FlatCommandDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  if ($Uri.AbsoluteUri -cnotin 'https://cdn.test/setup.exe', 'https://cdn.test/setup.msi') {
    throw "Unexpected fixture download: $Uri"
  }
  $global:PrismFlatReplay.Events.Add("ManifestDownload:$Uri")
  [IO.File]::WriteAllText($DestinationPath, "fixture:$Uri")
  @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-FlatCommandDouble Update-WinGetManifest Get-WebResponseHeader {
  param ([uri]$Uri)
  if ($Uri.AbsoluteUri -cnotin 'https://cdn.test/setup.exe', 'https://cdn.test/setup.msi') {
    throw "Unexpected fixture header request: $Uri"
  }
  $global:PrismFlatReplay.Events.Add("Date:$Uri")
  @{ Headers = @{ 'Last-Modified' = 'Thu, 15 Jan 2026 12:00:00 GMT' } }
}
Set-FlatCommandDouble Update-WinGetManifest Get-Date { [datetime]'2026-01-15' }
Set-FlatCommandDouble Register-PackageTaskCachedInstallerSignature Get-InstallerSignatureObservation {
  [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
}
Set-FlatCommandDouble Write-DumplingsTaskLog Write-Log {
  param ($Object, $Level)
  if ($Object -like 'Writing current state to log file *') { $global:PrismFlatReplay.Events.Add('Write') }
  if ($Object -ceq 'Submitting WinGet manifests') { $global:PrismFlatReplay.Events.Add('Submit') }
  if ($Object -ceq 'Running in dry mode. Exiting...') { $global:PrismFlatReplay.Events.Add('DryReturn') }
}
Set-FlatCommandDouble Show-DumplingsTaskState Show-Markdown {
  param ([Parameter(ValueFromPipeline)]$InputObject)
  process {
    $global:PrismFlatReplay.Events.Add('Print')
    $global:PrismFlatReplay.Printed.Add($InputObject)
  }
}
Set-FlatCommandDouble Send-DumplingsTaskMessage Send-QueuedTelegramMessage {
  param ($Message, [switch]$AsMarkdown, $QueueKey, $SessionKey)
  $global:PrismFlatReplay.Events.Add('Queue')
  $global:PrismFlatReplay.Messages.Add([ordered]@{ text = $Message; markdown = [bool]$AsMarkdown; queue = $QueueKey; session = $SessionKey })
  @{ State = 'Queued' }
}

[ordered]@{
  worker = $Context.WorkerName; pid = $PID; runspace = [runspace]::DefaultRunspace.InstanceId.ToString()
  commands = $commands
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $Context.RootPath "$($Context.WorkerName).json")

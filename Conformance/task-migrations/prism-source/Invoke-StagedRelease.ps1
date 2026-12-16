#Requires -Version 7.6
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$StageRoot,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$Evidence
)

$ErrorActionPreference = 'Stop'
$env:GH_DUMPLINGS_TOKEN = ''
$root = (Resolve-Path "$PSScriptRoot/../../..").ProviderPath
. "$PSScriptRoot/ReleaseObservation.ps1"
$StageRoot = (Get-Item -LiteralPath $StageRoot -ErrorAction Stop).FullName
$framework = Import-Module "$root/Core/Libraries/Framework.psm1" -PassThru
$null = Import-Module "$root/Core/Libraries/PluginRuntime.psm1" -ErrorAction Stop
$null = Import-Module (Join-Path $StageRoot 'Plugins/Source.Core/Libraries/Source/SourceProvider.psm1') -Global -ErrorAction Stop
$provider = (Get-Item -LiteralPath (Join-Path $StageRoot 'Plugins/Source.GitHubRelease') -ErrorAction Stop).FullName
$runtimePath = (Get-Item -LiteralPath (Join-Path $provider 'Runtime.ps1') -ErrorAction Stop).FullName
$clientSource = (Get-Item -LiteralPath (Join-Path $StageRoot 'Plugins/Network.GitHub/Network.GitHub.psm1') -ErrorAction Stop).FullName
$null = Import-Module -Name $clientSource -Global -ErrorAction Stop
$null = Import-Module -Name (Get-Item -LiteralPath (Join-Path $provider 'Source.GitHubRelease.psm1') -ErrorAction Stop).FullName -Global -ErrorAction Stop
$registry = [Dumplings.Core.ProviderRegistry]::new()
$scope = [Dumplings.Core.ResourceScope]::new('staged Prism lookup')
$scope.Own($registry)
try {
  $ghDef = & $runtimePath
  $ghDef.Id = 'Source.GitHubRelease'
  $ghRuntime = Start-DumplingsPluginRuntime -Plugin @($ghDef) -Scope $scope
  try {
    Invoke-DumplingsPluginHook -Runtime $ghRuntime -Name 'providers:register' -Context @{ Registry = $registry; Scope = $scope }
  } finally {
    $ghRuntime.Dispose()
  }
  $registry.Seal()
  $descriptor = $registry.Resolve('source', 'github-release')
  $source = Get-Content -LiteralPath "$Evidence/source-config.json" -Raw | ConvertFrom-Json -AsHashtable
  $binding = Resolve-DumplingsTaskSource -Registry $registry -TaskName 'qyzhg.Prism' -Source $source
  $expectedReader = [IO.Path]::GetFullPath((Join-Path $provider 'Libraries/Read-GitHubRelease.ps1'))
  $expectedValidator = [IO.Path]::GetFullPath((Join-Path $provider 'Libraries/Test-GitHubReleaseOptions.ps1'))
  if ([IO.Path]::GetFullPath($binding.ScriptPath) -cne $expectedReader -or
    [IO.Path]::GetFullPath($descriptor.ValidateOptionsPath) -cne $expectedValidator -or
    $binding.Services.Count -ne 1 -or [IO.Path]::GetFullPath($binding.Services['github-api']) -cne [IO.Path]::GetFullPath($clientSource)) {
    throw 'Core did not bind the staged GitHub reader, validator and client.'
  }
  $release = Get-Content -LiteralPath $Fixture -Raw | ConvertFrom-Json
  $calls = [Collections.Generic.List[string]]::new()
  $client = Import-Module -Name $binding.Services['github-api'] -PassThru
  $command = $client.ExportedFunctions['Invoke-GitHubApi']
  if ([IO.Path]::GetFullPath($command.ScriptBlock.File) -cne [IO.Path]::GetFullPath($clientSource)) { throw 'The GitHub client is not the staged implementation.' }
  $fixtureCommand = {
    [CmdletBinding()]
    param ([uri]$Uri)
    if ($Uri.AbsoluteUri -cne 'https://api.github.com/repos/qyzhg/prism/releases/latest') {
      throw "Unexpected offline GitHub URI: $Uri"
    }
    $stackPaths = @((Get-PSCallStack).ScriptName | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFullPath($_) })
    if ($stackPaths -cnotcontains $expectedReader) {
      throw "Fixture was not requested by $expectedReader. Stack: $($stackPaths -join ', ')"
    }
    $calls.Add($Uri.AbsoluteUri)
    $release
  }.GetNewClosure()
  & $command.Module {
    param ([scriptblock]$FixtureCommand)
    Set-Item -Path Function:script:Invoke-GitHubApi -Value $FixtureCommand
  } $fixtureCommand
  $actual = @(Invoke-DumplingsTaskSource -Binding $binding -Scope $scope)
  if ($calls.Count -ne 1 -or $actual.Count -ne 1 -or ![object]::ReferenceEquals($actual[0], $release)) {
    throw 'Expected the real staged reader to return the one client response unchanged.'
  }
  $umbrella = Join-Path $root 'Modules/Dumplings.Plugins'
  foreach ($module in Get-Module -All) {
    if (!$module.Path) { continue }
    $relative = [IO.Path]::GetRelativePath($umbrella, $module.Path)
    if (![IO.Path]::IsPathRooted($relative) -and $relative.Split([IO.Path]::DirectorySeparatorChar)[0] -ne '..') {
      throw "PackageModule code was loaded in the isolated source worker: $($module.Path)"
    }
  }
  [ordered]@{
    pid                 = $PID
    framework           = $framework.Path
    registration        = $runtimePath
    validator           = $descriptor.ValidateOptionsPath
    reader              = $binding.ScriptPath
    githubClient        = $clientSource
    requests            = $calls.ToArray()
    sameObject          = $true
    packageModuleLoaded = $false
    release             = Get-PrismReleaseObservation $actual[0]
  } | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath "$Evidence/source-proof.json"
} finally {
  $scope.Dispose()
}

#Requires -Version 7.4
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
$framework = Import-Module "$root/Core/Libraries/Framework.psm1" -PassThru
$null = Import-Module "$root/Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1" -ErrorAction Stop
$provider = Join-Path $StageRoot 'Modules/Source.GitHubRelease'
$hook = Join-Path $provider 'Hooks/RunnerStarting.ps1'
$clientSource = Join-Path $StageRoot 'Modules/Network.GitHub/Network.GitHub.psm1'
$registry = [Dumplings.Core.ProviderRegistry]::new()
$scope = [Dumplings.Core.ResourceScope]::new('staged Prism lookup')
$scope.Own($registry)
try {
  $null = & $hook -Context @{ Registry = $registry }
  $registry.Seal()
  $descriptor = $registry.Resolve('source', 'github-release')
  $source = Get-Content -LiteralPath "$Evidence/source-config.json" -Raw | ConvertFrom-Json -AsHashtable
  $binding = Resolve-DumplingsTaskSource -Registry $registry -TaskName 'qyzhg.Prism' -Source $source
  if ($binding.ScriptPath -cne (Join-Path $provider 'Read.ps1') -or
    $descriptor.ValidateOptionsPath -cne (Join-Path $provider 'Validate.ps1') -or
    $binding.Services.Count -ne 1 -or $binding.Services['github-api'] -cne $clientSource) {
    throw 'Core did not bind the staged GitHub reader, validator and client.'
  }
  $release = Get-Content -LiteralPath $Fixture -Raw | ConvertFrom-Json
  $calls = [Collections.Generic.List[string]]::new()
  $client = Import-Module -Name $binding.Services['github-api'] -PassThru
  $command = $client.ExportedFunctions['Invoke-GitHubApi']
  if ($command.ScriptBlock.File -cne $clientSource) { throw 'The GitHub client is not the staged implementation.' }
  $expectedReader = [IO.Path]::GetFullPath((Join-Path $provider 'ReadRelease.ps1'))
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
    registration        = $hook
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

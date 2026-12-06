#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param([Parameter(Mandatory)][string]$Root)

$ErrorActionPreference = 'Stop'
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE = '1'
$env:DOTNET_GENERATE_ASPNET_CERTIFICATE = 'false'
$Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
$Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
$Stock = Join-Path $Root 'inprocess-stock/Plugins'
$Nsis = Join-Path $Stock 'Installer.NSIS.InProcess'
$Toolkit = Join-Path $Stock 'Installer.Toolkit'
$null = & $Build -Destination (Join-Path $Root 'inprocess-stock') -Plugin Installer.NSIS.InProcess
$BuildRoot = [IO.Directory]::CreateDirectory((Join-Path $Root 'release-build')).FullName
$env:DOTNET_CLI_HOME = [IO.Directory]::CreateDirectory((Join-Path $BuildRoot '.dotnet-home')).FullName
$RuntimeMajor = [Environment]::Version.Major
$Tfm = "net$RuntimeMajor.0"
$Sdk = dotnet --list-sdks | ForEach-Object { ($_ -split ' ', 2)[0] } | Where-Object { $_ -match "^$RuntimeMajor\.\d+\.\d+$" } |
  ForEach-Object { [version]$_ } | Sort-Object -Descending | Select-Object -First 1
if (!$Sdk) { throw "Install a .NET $RuntimeMajor SDK and reference pack matching the PowerShell runtime." }
@{ sdk = @{ version = $Sdk.ToString(); rollForward = 'disable' } } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $BuildRoot 'global.json')
$NuGetConfig = Join-Path $BuildRoot 'NuGet.Config'
'<configuration><packageSources><clear /></packageSources></configuration>' | Set-Content -LiteralPath $NuGetConfig
$Groups = [ordered]@{ InstallerInfrastructure = @('InstallerInfrastructure/BinaryIO.cs', 'InstallerInfrastructure/PatternSearch.cs', 'InstallerInfrastructure/PEImageReader.cs') }
foreach ($Name in 'NsisBZip2Stream', 'NsisLz4BlockDecoder', 'NsisSegmentedReadStream', 'NsisStringReader', 'NsisBranchCopy', 'NsisEntryBatch') {
  $Groups[$Name] = @("NSIS/$Name.cs")
}

function Get-BranchCopySources ([string]$Simulator, [string]$SourceRoot) {
  # Resolve only the static Join-Path assignments used by the staged loader, without running it.
  $Tokens = $ParseErrors = $null
  $Ast = [Management.Automation.Language.Parser]::ParseFile($Simulator, [ref]$Tokens, [ref]$ParseErrors)
  $Loader = $Ast.Find({ param($Node) $Node -is [Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -ceq 'Import-NSISBranchCopy' }, $false)
  if ($ParseErrors -or !$Loader) { throw "Cannot read the staged branch-copy loader: $Simulator" }
  $Calls = $Loader.Body.FindAll({ param($Node) $Node -is [Management.Automation.Language.CommandAst] -and $Node.GetCommandName() -ceq 'Import-InstallerManagedSource' }, $false)
  if ($Calls.Count -ne 1) { throw 'Expected one staged branch-copy compilation call.' }
  $Elements = $Calls[0].CommandElements
  $SourceArg = $null
  for ($Index = 1; $Index -lt $Elements.Count - 1; $Index++) {
    if ($Elements[$Index] -is [Management.Automation.Language.CommandParameterAst] -and $Elements[$Index].ParameterName -ceq 'Path') {
      $SourceArg = $Elements[$Index + 1]
      break
    }
  }
  if (!$SourceArg) { throw 'Missing -Path for the staged branch-copy compilation.' }
  $Variables = $SourceArg.FindAll({ param($Node) $Node -is [Management.Automation.Language.VariableExpressionAst] }, $false)
  if ($SourceArg -is [Management.Automation.Language.VariableExpressionAst] -and !$Variables.Count) { $Variables = @($SourceArg) }
  if ($Variables.Count -notin 1, 2) { throw 'Unexpected staged branch-copy source group.' }
  foreach ($Variable in $Variables) {
    $VariableName = $Variable.VariablePath.UserPath
    $Assignment = @($Loader.Body.FindAll({ param($Node) $Node -is [Management.Automation.Language.AssignmentStatementAst] }, $false) |
        Where-Object { $_.Left.VariablePath.UserPath -ceq $VariableName })
    $Join = if ($Assignment.Count -eq 1) { $Assignment[0].Right.PipelineElements }
    if ($Join -isnot [Management.Automation.Language.CommandAst] -or $Join.GetCommandName() -cne 'Join-Path' -or
      $Join.CommandElements.Count -ne 3 -or $Join.CommandElements[1].Extent.Text -cne '$PSScriptRoot' -or
      $Join.CommandElements[2] -isnot [Management.Automation.Language.StringConstantExpressionAst]) {
      throw "Expected a static staged path for $VariableName."
    }
    $Path = [IO.Path]::GetFullPath($Join.CommandElements[2].Value, [IO.Path]::GetDirectoryName($Simulator))
    $Relative = [IO.Path]::GetRelativePath($SourceRoot, $Path).Replace('\', '/')
    if ($Relative -cnotin 'NSIS/NsisBranchCopy.cs', 'NSIS/NsisFileFact.cs' -or ![IO.File]::Exists($Path)) {
      throw "Unexpected staged branch-copy source: $Path"
    }
    $Relative
  }
}

$Simulator = Join-Path $Nsis 'Libraries/Installers/NSISSimulation.psm1'
$Groups.NsisBranchCopy = @(Get-BranchCopySources $Simulator (Join-Path $Nsis 'Source/Managed'))
if (@($Groups.NsisBranchCopy | Where-Object { $_ -ceq 'NSIS/NsisBranchCopy.cs' }).Count -ne 1) { throw 'Missing or repeated NSIS branch-copy source.' }
$SeenSources = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($Files in $Groups.Values) {
  foreach ($File in $Files) { if (!$SeenSources.Add($File)) { throw "Source is included in more than one place: $File" } }
}

$RuntimePath = 'Libraries/Infrastructure/Runtime.psm1'
$StockRuntime = [IO.File]::ReadAllText((Join-Path $Toolkit $RuntimePath))

function Replace-ExactlyOnce ([string]$Text, [string]$From, [string]$To) {
  $First = $Text.IndexOf($From, [StringComparison]::Ordinal)
  if ($First -lt 0 -or $Text.IndexOf($From, $First + $From.Length, [StringComparison]::Ordinal) -ge 0) { throw "Expected exactly one loader pattern: $From" }
  $Text.Replace($From, $To, [StringComparison]::Ordinal)
}

# Preserve the stock mutex, guards and lazy load call sites. Only the mechanism
# inside those guards changes. A new or unrecognized source group fails closed.
$PrebuiltRuntime = Replace-ExactlyOnce $StockRuntime 'Add-Type -Path $SourceFiles -ErrorAction Stop' `
  'Add-Type -LiteralPath (Join-Path $PSScriptRoot ''../../Assets/Prebuilt/InstallerInfrastructure.dll'') -ErrorAction Stop'
$LazyLoader = @'
$Name = $TypeName.Substring($TypeName.LastIndexOf('.') + 1)
    $Expected = @(if ($Name -ceq 'NsisBranchCopy') { __BRANCH_COPY_SOURCES__ } else { "$Name.cs" })
    $NsisRoot = Join-Path $PSScriptRoot '../../../Installer.NSIS.InProcess'
    $SourceRoot = [IO.Path]::GetFullPath((Join-Path $NsisRoot 'Source/Managed/NSIS'))
    if ($CompilerOptions -or $SourceFiles.Count -ne $Expected.Count) { throw "Unexpected managed source group for $TypeName" }
    for ($Index = 0; $Index -lt $SourceFiles.Count; $Index++) {
      if ($SourceFiles[$Index] -ine (Join-Path $SourceRoot $Expected[$Index])) { throw "Unexpected managed source for $TypeName" }
    }
    Add-Type -LiteralPath (Join-Path $NsisRoot "Assets/Prebuilt/$Name.dll") -ErrorAction Stop
'@
$BranchNames = ($Groups.NsisBranchCopy | ForEach-Object { "'" + [IO.Path]::GetFileName($_) + "'" }) -join ', '
$LazyLoader = $LazyLoader.Replace('__BRANCH_COPY_SOURCES__', $BranchNames)
$PrebuiltRuntime = Replace-ExactlyOnce $PrebuiltRuntime 'Add-Type @AddTypeParameters' $LazyLoader.TrimEnd()
$Dlls = [Collections.Generic.List[object]]::new()
foreach ($Name in $Groups.Keys) {
  $Project = Join-Path $BuildRoot $Name
  $Source = [IO.Directory]::CreateDirectory((Join-Path $Project 'src')).FullName
  $Owner = if ($Name -ceq 'InstallerInfrastructure') { $Toolkit } else { $Nsis }
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ManagedHelper.csproj') -Destination $Project
  $Inputs = @(foreach ($Relative in $Groups[$Name]) {
      $Path = Join-Path $Owner "Source/Managed/$Relative"
      $Hash = (Get-FileHash -LiteralPath $Path).Hash
      Copy-Item -LiteralPath $Path -Destination $Source
      [ordered]@{ Path = $Relative; Sha256 = $Hash }
    })
  $PowerShellReference = if ($Name -in 'NsisBranchCopy', 'NsisEntryBatch') {
    [Security.SecurityElement]::Escape((Join-Path $PSHOME 'System.Management.Automation.dll'))
  }
  @"
<Project>
  <PropertyGroup>
    <TargetFramework>$Tfm</TargetFramework>
    <AssemblyName>$Name</AssemblyName>
    <RestoreConfigFile>$([Security.SecurityElement]::Escape($NuGetConfig))</RestoreConfigFile>
    <PowerShellReference>$PowerShellReference</PowerShellReference>
  </PropertyGroup>
</Project>
"@ | Set-Content -LiteralPath (Join-Path $Project 'Directory.Build.props')
  Push-Location -LiteralPath $Project
  try {
    $Log = & dotnet build ManagedHelper.csproj -c Release --disable-build-servers 2>&1
    $Code = $LASTEXITCODE
    $Log | Set-Content -LiteralPath (Join-Path $Project 'build.log')
    if ($Code) { throw "Offline Release build failed for ${Name}: $($Log -join "`n")" }
  } finally { Pop-Location }
  $Dll = (Get-Item -LiteralPath (Join-Path $Project "bin/Release/$Tfm/$Name.dll")).FullName
  $StagePath = "Plugins/$(Split-Path $Owner -Leaf)/Assets/Prebuilt/$Name.dll"
  $Dlls.Add([ordered]@{ Name = $Name; Dll = $Dll; StagePath = $StagePath; Sha256 = (Get-FileHash -LiteralPath $Dll).Hash; Inputs = $Inputs })
}

$Stage = Join-Path $Root 'inprocess-prebuilt'
Copy-Item -LiteralPath (Join-Path $Root 'inprocess-stock') -Destination $Stage -Recurse
foreach ($Dll in $Dlls) {
  $Destination = Join-Path $Stage $Dll.StagePath
  $null = [IO.Directory]::CreateDirectory((Split-Path $Destination -Parent))
  Copy-Item -LiteralPath $Dll.Dll -Destination $Destination
}
[IO.File]::WriteAllText((Join-Path $Stage "Plugins/Installer.Toolkit/$RuntimePath"), $PrebuiltRuntime, [Text.UTF8Encoding]::new($false))

@{ Sdk = $Sdk.ToString(); TargetFramework = $Tfm; Configuration = 'Release'; PowerShellReference = (Join-Path $PSHOME 'System.Management.Automation.dll'); Assemblies = $Dlls.ToArray() } |
  ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Root 'release-assemblies.json')

#Requires -Version 7.4
<#
.SYNOPSIS
Build the source and preset-selected plugin ownership inventory.
.PARAMETER Check
Compares a fresh inventory with the durable artifacts without writing files.
#>
[CmdletBinding()]
param ([switch]$Check)

$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$OutputPath = Join-Path $Root 'Utilities/Testing/Data/inventory'
$Ordinal = [StringComparer]::Ordinal
$Utf8 = [Text.UTF8Encoding]::new($false)
$LF = [string][char]10
$Eol = [string][char]13 + $LF

function Invoke-InventoryGit {
  param ([string]$RelativeRoot, [string[]]$Arguments)
  $Result = & git -C (Join-Path $Root $RelativeRoot) @Arguments
  if ($LASTEXITCODE -ne 0) { throw "git $Arguments failed in $RelativeRoot" }
  $Result
}

function Get-GitPaths {
  param ([string]$RelativeRoot, [string[]]$Arguments)
  ((Invoke-InventoryGit $RelativeRoot $Arguments) -join [char]0) -split [char]0 |
    Where-Object { $_ }
}

function Get-OrderedNames {
  param ([AllowEmptyCollection()][string[]]$Values)
  $Set = [Collections.Generic.SortedSet[string]]::new($Ordinal)
  foreach ($Value in $Values) { if ($Value) { $null = $Set.Add($Value) } }
  $Set
}

function Get-InventoryHash {
  param ([AllowEmptyString()][string]$Content)
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Utf8.GetBytes($Content))).ToLowerInvariant()
}

function Read-InventoryText {
  param ([string]$Path)
  [IO.File]::ReadAllText((Join-Path $Root $Path)).ReplaceLineEndings($LF)
}

function ConvertFrom-StrictInventoryJson {
  param ([string]$Json)
  $Document = [System.Text.Json.JsonDocument]::Parse($Json)
  $Document.Dispose()
  ConvertFrom-Json -InputObject $Json -AsHashtable
}

function ConvertTo-OrderedInventoryData {
  param ($Value)
  if ($Value -is [Collections.IDictionary]) {
    $Result = [ordered]@{}
    foreach ($Key in (Get-OrderedNames @($Value.Keys))) { $Result[$Key] = ConvertTo-OrderedInventoryData $Value[$Key] }
    $Result
  } elseif ($Value -is [array]) {
    , @($Value | ForEach-Object { ConvertTo-OrderedInventoryData $_ })
  } else { $Value }
}

function Get-LiteralStrings {
  param ($Ast)
  if ($Ast) {
    $Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true)
  }
}

function Get-InventoryAst {
  param ([string]$Path, [string]$Source)
  $Tokens = $Errors = $null
  $Ast = [System.Management.Automation.Language.Parser]::ParseInput($Source, $Path, [ref]$Tokens, [ref]$Errors)
  if ($Errors.Count) {
    $ParseFailures.Add([ordered]@{
        path   = $Path
        issues = @(foreach ($Issue in $Errors) {
            [ordered]@{
              line     = $Issue.Extent.StartLineNumber
              id       = $Issue.ErrorId
              expected = $Issue.ErrorId -eq 'TypeNotFound' -and (
                $DeclaredManagedTypes.Contains($Issue.Extent.Text.Trim('[', ']')) -or (
                  $Path -match '/(?:Models|Tests/Support(?:/[^/]+)*)/(PackageTask|SimpleTask)[.]ps1$' -and
                  $Issue.Message -match '\[(?:DumplingsTaskBase|LogLevel)\]'
                )
              )
            }
          })
      })
  }
  $Ast
}

function Get-CommandArguments {
  param ($Command, [string]$Parameter)
  $Selected = $false
  foreach ($Element in ($Command.CommandElements | Select-Object -Skip 1)) {
    if ($Element -is [System.Management.Automation.Language.CommandParameterAst]) {
      $Selected = $Element.ParameterName -eq $Parameter
      if ($Selected -and $Element.Argument) { (Get-LiteralStrings $Element.Argument).Value }
    } elseif ($Selected) {
      (Get-LiteralStrings $Element).Value
    }
  }
}

function Get-AssemblyInventory {
  param ([string]$Path)
  $FullPath = Join-Path $Root $Path
  $Stream = [IO.File]::OpenRead($FullPath)
  try {
    $PE = [Reflection.PortableExecutable.PEReader]::new($Stream)
    try {
      if (!$PE.HasMetadata) { return @{ nativeMachine = $PE.PEHeaders.CoffHeader.Machine.ToString() } }
      $Identity = [Reflection.AssemblyName]::GetAssemblyName($FullPath)
      $Metadata = [Reflection.Metadata.PEReaderExtensions]::GetMetadataReader($PE)
      $References = foreach ($Handle in $Metadata.AssemblyReferences) {
        $Ref = $Metadata.GetAssemblyReference($Handle)
        "$($Metadata.GetString($Ref.Name))@$($Ref.Version)"
      }
    } finally { $PE.Dispose() }
  } finally { $Stream.Dispose() }
  [ordered]@{ name = $Identity.Name; version = "$($Identity.Version)"; references = @(Get-OrderedNames $References) }
}

function Get-ManagedSourceInventory {
  param ([string]$Source)
  $Tree = [Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText($Source)
  $Usings = [Collections.Generic.List[string]]::new()
  $Types = [Collections.Generic.List[string]]::new()
  foreach ($Node in $Tree.GetRoot().DescendantNodes()) {
    if ($Node -is [Microsoft.CodeAnalysis.CSharp.Syntax.UsingDirectiveSyntax]) {
      if ($Node.Name) { $Usings.Add($Node.Name.ToString()) }
    } elseif ($Node -is [Microsoft.CodeAnalysis.CSharp.Syntax.BaseTypeDeclarationSyntax] -or
      $Node -is [Microsoft.CodeAnalysis.CSharp.Syntax.DelegateDeclarationSyntax]) {
      if ('public' -notin $Node.Modifiers.ValueText) { continue }
      $Parts = [Collections.Generic.List[string]]::new()
      $Parts.Add($Node.Identifier.ValueText)
      for ($Parent = $Node.Parent; $Parent; $Parent = $Parent.Parent) {
        if ($Parent -is [Microsoft.CodeAnalysis.CSharp.Syntax.BaseNamespaceDeclarationSyntax]) {
          $Parts.Insert(0, $Parent.Name.ToString())
        } elseif ($Parent -is [Microsoft.CodeAnalysis.CSharp.Syntax.BaseTypeDeclarationSyntax]) {
          if ('public' -notin $Parent.Modifiers.ValueText) { break }
          $Parts.Insert(0, $Parent.Identifier.ValueText)
        }
      }
      if (-not $Parent) { $Types.Add($Parts -join '.') }
    }
  }
  [ordered]@{
    publicTypes     = @(Get-OrderedNames $Types)
    usings          = @(Get-OrderedNames $Usings)
    nativeLibraries = @(Get-OrderedNames ([regex]::Matches($Source, '(?:DllImport|LibraryImport)\s*\(\s*"([^"]+)"').Groups |
          Where-Object Name -eq '1' | ForEach-Object Value))
  }
}

function Add-CommandOwner {
  param ([string]$Command, [string]$Path)
  if (-not $CommandOwners.ContainsKey($Command)) {
    $CommandOwners[$Command] = [Collections.Generic.List[string]]::new()
  }
  if (-not $CommandOwners[$Command].Contains($Path)) { $CommandOwners[$Command].Add($Path) }
}

$Map = ConvertFrom-StrictInventoryJson (Read-InventoryText 'Utilities/Testing/Data/inventory/owners.json')
$Package = 'Modules/Dumplings.Plugins'
Import-Module (Join-Path $Root 'Core/Libraries/PluginLayout.psm1') -Scope Local -ErrorAction Stop
$Owners = (Read-DumplingsPluginStore -Path (Join-Path $Root $Package) -Plugin @()).Plugins
$Files = [ordered]@{}
$Sources = @{}
$Asts = @{}
$Basenames = @{}
$CommandOwners = @{}
$TypeOwners = @{}
$Revisions = [ordered]@{}
$ParseFailures = [Collections.Generic.List[object]]::new()
$TestPaths = [Collections.Generic.List[string]]::new()

foreach ($Repo in $Map.repositories.Keys) {
  $Head = Invoke-InventoryGit $Repo @('rev-parse', 'HEAD')
  $Prefix = "$Repo/"
  $Revisions[$Repo] = [ordered]@{
    head    = $Head
    gitlink = ((Invoke-InventoryGit '.' @('ls-files', '--stage', '--', $Repo)) -split '\s+')[1]
  }
  $Tracked = @(Get-GitPaths $Repo @('ls-files', '-z'))
  $Removed = @(Get-GitPaths $Repo @('ls-files', '--deleted', '-z'))
  $Dirty = @(Get-GitPaths $Repo @('diff', 'HEAD', '--name-only', '-z', '--no-renames'))
  $Untracked = @(Get-GitPaths $Repo @('ls-files', '-z', '--others', '--exclude-standard') | Where-Object {
      $_ -notmatch '(^|/)(bin|obj)/' -and $_ -match '^(?:(?:Licenses|Plugins|Utilities|Tests|docs)/|THIRD-PARTY-NOTICES[.]md$|[^/]+\.(?:ps1|psm1|psd1)$)'
    })
  foreach ($Relative in (Get-OrderedNames ($Tracked + $Untracked))) {
    if ($Relative -in $Removed) { continue }
    $Path = "$Prefix$Relative"
    if ($Relative -match '^(?:Plugins/[^/]+/)?Tests/') {
      if ($Relative -match '\.ps1$' -and [IO.File]::Exists((Join-Path $Root $Path))) { $TestPaths.Add($Path) }
      continue
    }
    if (-not [IO.File]::Exists((Join-Path $Root $Path))) { throw "Tracked inventory input is missing: $Path" }
    $Owner = $null
    if ($Repo -ceq $Package -and $Relative -cmatch '^Plugins/([^/]+)/') {
      $Owner = $Matches[1]
      if (!$Owners.Contains($Owner)) { throw "No plugin descriptor for $Path" }
    } else {
      foreach ($Rule in $Map.ownerRules) {
        $Match = [regex]::Match($Path, $Rule[0])
        if ($Match.Success) { $Owner = $Match.Result($Rule[1]); break }
      }
    }
    if (-not $Owner) { throw "No inventory owner for $Path" }

    $Binary = [IO.Path]::GetExtension($Path) -in '.dll', '.zip'
    $Content = if (-not $Binary) { Read-InventoryText $Path }
    $Sources[$Path] = $Content
    $File = [ordered]@{
      path  = $Path
      owner = $Owner
      state = if ($Relative -in $Untracked) { 'untracked' } elseif ($Relative -in $Dirty) { 'modified' } else { 'tracked' }
      role  = switch -Regex ($Relative) {
        '^Plugins/[^/]+/Hooks/' { 'lifecycle-support'; break }
        '^Plugins/[^/]+/Plugin[.]psd1$' { 'plugin-descriptor'; break }
        '^Plugins/[^/]+/[^/]+[.]psd1$' { 'external-plugin'; break }
        '^Utilities/' { 'standalone-utility'; break }
        '[.]psm1$' { 'command-module'; break }
        '[.]cs$' { 'managed-source'; break }
        '[.]csproj$' { 'build-project'; break }
        '[.]dll$' { 'managed-binary'; break }
        '[.]zip$' { 'source-archive'; break }
        '/Assets/.*[.](psd1|json)$|/Libraries/Installers/[^/]+FormatCatalog[.]psd1$' { 'runtime-data'; break }
        default { 'distribution-evidence' }
      }
    }
    if ($Binary) { $File.sha256 = (Get-FileHash -LiteralPath (Join-Path $Root $Path)).Hash.ToLowerInvariant() }
    else { $File.textSha256 = Get-InventoryHash $Content }
    $License = $Map.repositories[$Repo].defaultLicense
    $Basis = if ($License) { 'LICENSE (repository default)' } else { 'README.md#Licensing (file-specific)' }
    foreach ($Rule in $Map.licenseRules) {
      if ($Path -match $Rule[0]) {
        $License = $Rule[1]
        $Basis = $Rule[2]
        if ($Rule[3]) { $File.upstreamVersion = $Rule[3] }
        break
      }
    }
    if ($Content -and $Relative -match '\.(cs|ps1|psm1|psd1)$') {
      $Declarations = @([regex]::Matches($Content, '(?m)^\s*(?://|#)\s*(?:SPDX-License-Identifier|License):\s*([A-Za-z0-9.+-]+(?:\s+(?:AND|OR|WITH)\s+[A-Za-z0-9.+-]+)*)') |
          ForEach-Object { $_.Groups[1].Value.TrimEnd('.') })
      if ($Declarations.Count) {
        $License = @(Get-OrderedNames $Declarations) -join '; '
        $Basis = 'source headers'
      }
    }
    $File.license = $License
    $File.licenseBasis = $Basis
    $Notices = @(foreach ($Rule in $Map.noticeRules) {
        if ($Path -match $Rule[0]) { $Rule | Select-Object -Skip 1 }
      })
    if ($Notices.Count) {
      foreach ($Notice in $Notices) {
        $inMain = (Read-InventoryText "$Repo/THIRD-PARTY-NOTICES.md") -match "(?m)^## $([regex]::Escape($Notice))$"
        $inInstallers = (Read-InventoryText "$Repo/Licenses/Installers/THIRD-PARTY-NOTICES.md") -match "(?m)^## $([regex]::Escape($Notice))$"
        if (-not $inMain -and -not $inInstallers) {
          throw "Notice heading '$Notice' not found for $Path"
        }
      }
      $File.noticeHeadings = $Notices
    }
    if ($Relative.EndsWith('.dll')) {
      $image = Get-AssemblyInventory $Path
      if ($image.nativeMachine) {
        $File.role = 'native-binary'
        $File.nativeMachine = $image.nativeMachine
      } else { $File.assembly = $image }
    }
    if ($Relative.EndsWith('.cs')) { $File.managedSource = Get-ManagedSourceInventory $Content }
    if ($Relative.EndsWith('.csproj')) {
      $Project = [xml]$Content
      $File.build = [ordered]@{
        sdk        = $Project.Project.Sdk
        properties = [ordered]@{}
        references = @($Project.SelectNodes('//PackageReference | //ProjectReference | //Reference | //Compile') |
            ForEach-Object { [ordered]@{ kind = $_.Name; include = $_.Include; version = $_.Version; hintPath = $_.HintPath } })
      }
      foreach ($Property in $Project.SelectNodes('/Project/PropertyGroup/*')) { $File.build.properties[$Property.Name] = $Property.InnerText }
    }
    if ($Relative -match '/Assets/(?:Data/PlaywrightRuntime|IFPSLibAssets)\.psd1$') {
      $File.pins = ConvertTo-OrderedInventoryData (Import-PowerShellDataFile -LiteralPath (Join-Path $Root $Path))
    }
    $Files[$Path] = $File
    $Name = Split-Path -Leaf $Path
    if (-not $Basenames.ContainsKey($Name)) { $Basenames[$Name] = [Collections.Generic.List[string]]::new() }
    $Basenames[$Name].Add($Path)
  }
}

# Class method signatures need managed types while parsing. Resolve those names
# from the existing C# inventory, without importing or executing plugin code.
$DeclaredManagedTypes = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($File in $Files.Values) {
  foreach ($TypeName in $File.managedSource.publicTypes) { $null = $DeclaredManagedTypes.Add($TypeName) }
}
# The versioning initializer explicitly registers these short-name accelerators.
$VersionInitializer = $Sources['Modules/Dumplings.Plugins/Plugins/Data.Versioning/Initialize.ps1']
foreach ($Name in 'WinGetVersion', 'ChunkVersion') {
  $FullName = "Dumplings.Versioning.$Name"
  if ($DeclaredManagedTypes.Contains($FullName) -and $VersionInitializer.Contains("[$FullName]") -and $VersionInitializer.Contains('System.Management.Automation.TypeAccelerators')) {
    $null = $DeclaredManagedTypes.Add($Name)
  }
}

foreach ($Path in $Files.Keys) {
  if ($Path -notmatch '\.ps(?:1|m1|d1)$') { continue }
  $File = $Files[$Path]
  $Ast = Get-InventoryAst $Path $Sources[$Path]
  $Asts[$Path] = $Ast
  $Requirements = $Ast.ScriptRequirements
  if ($Requirements) {
    $File.requires = [ordered]@{
      version  = if ($Requirements.RequiredPSVersion) { "$($Requirements.RequiredPSVersion)" }
      modules  = @($Requirements.RequiredModules | ForEach-Object { $_.ToString() })
      editions = @($Requirements.RequiredPSEditions)
    }
  }
  $Types = @($Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.TypeDefinitionAst] }, $false))
  if ($Types.Count) {
    $File.types = @(foreach ($Type in $Types) {
        $TypeOwners[$Type.Name] = $Path
        [ordered]@{
          name    = $Type.Name
          kind    = if ($Type.IsEnum) { 'enum' } else { 'class' }
          bases   = @($Type.BaseTypes | ForEach-Object { $_.TypeName.FullName })
          members = @(Get-OrderedNames @($Type.Members | Where-Object { -not $_.IsHidden } | ForEach-Object Name))
        }
      })
  }
  if (-not $Path.EndsWith('.psm1')) { continue }
  $OwnFunctions = @($Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false).Name)
  $ExportCalls = @($Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] -and $Node.GetCommandName() -eq 'Export-ModuleMember' }, $false))
  $File.exports = [ordered]@{}
  foreach ($Kind in 'Function', 'Alias', 'Variable', 'Cmdlet') {
    $Patterns = @(foreach ($Call in $ExportCalls) { Get-CommandArguments $Call $Kind })
    if (-not $ExportCalls.Count -and $Kind -eq 'Function') { $Patterns = @('*') }
    $Names = @(foreach ($Pattern in $Patterns) {
        if ([System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($Pattern)) {
          if ($Kind -eq 'Function') { $OwnFunctions | Where-Object { $_ -like $Pattern } }
          elseif ($Kind -eq 'Variable') {
            $File.variableExportPatterns = @(Get-OrderedNames $Patterns)
            $Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] }, $false) |
              ForEach-Object { ($_.Left.VariablePath.UserPath -split ':')[-1] } | Where-Object { $_ -like $Pattern }
          }
        } else { $Pattern }
      })
    if ($Names.Count) { $File.exports[$Kind.ToLowerInvariant()] = @(Get-OrderedNames $Names) }
    if ($Kind -in 'Function', 'Alias') { foreach ($Name in $Names) { Add-CommandOwner $Name $Path } }
  }
  if ($File.exports.Contains('alias')) {
    $File.aliasTargets = [ordered]@{}
    foreach ($Call in $Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] -and $Node.GetCommandName() -in 'Set-Alias', 'New-Alias' }, $false)) {
      $Alias = Get-CommandArguments $Call Name
      $Target = Get-CommandArguments $Call Value
      if ($Alias -in $File.exports.alias -and $Target) { $File.aliasTargets[$Alias] = $Target }
    }
  }
}

$OptionalFamilySource = '/Plugins/Installer[.][^/]+[.]InProcess/'
$BridgePath = "$Package/Plugins/Installer.ParserBridge/Libraries/Infrastructure/InstallerBridge.psm1"
$LockPath = 'PowerShellModules.psd1'
$ModuleLock = Import-PowerShellDataFile -LiteralPath (Join-Path $Root $LockPath)
$ExternalOwners = @{}
foreach ($Module in $ModuleLock.Modules) {
  foreach ($Name in @($Module.Name) + $Module.RequiredCommands) { $ExternalOwners[$Name] = "$($Module.Name)@$($Module.Version)" }
}
$Edges = [Collections.Generic.List[object]]::new()
$EdgeKeys = [Collections.Generic.HashSet[string]]::new($Ordinal)

function Add-InventoryEdge {
  param ([string]$From, [string]$Kind, [string]$Status, [string]$To, [string]$Symbol, [int]$Line)
  if (-not $EdgeKeys.Add("$From|$Kind|$Status|$To|$Symbol")) { return }
  $Edge = [ordered]@{ from = $From; kind = $Kind; status = $Status }
  if ($To) { $Edge.to = $To }
  if ($Symbol) { $Edge.symbol = $Symbol }
  if ($Line) { $Edge.line = $Line }
  $Edges.Add($Edge)
}

function Find-InventoryTarget {
  param ([string]$From, [string]$Literal)
  if ($Literal.Length -gt 260 -or $Literal -notmatch '[.\w]$') { return }
  $Normalized = $Literal.Replace('\', '/')
  $Leaf = ($Normalized -split '/')[-1]
  if (-not $Basenames.ContainsKey($Leaf)) { return }
  $Candidates = $Basenames[$Leaf]
  if ($Candidates.Count -eq 1) { return $Candidates[0] }
  $Relative = [IO.Path]::GetFullPath((Join-Path (Split-Path (Join-Path $Root $From)) $Normalized))
  $Canonical = [IO.Path]::GetRelativePath($Root, $Relative).Replace('\', '/')
  if ($Canonical -in $Candidates) { return $Candidates.Where({ $_ -ieq $Canonical }) }
  $Repo = $Package
  $Candidates.Where({ $_.StartsWith("$Repo/") -and $_.EndsWith("/$Normalized", [StringComparison]::OrdinalIgnoreCase) })
}

function Add-ObservedRoute {
  param ([string]$From, [string]$Evidence, [string]$Kind, [string[]]$Targets, [string]$Symbol)
  if (!$Targets.Count) { throw "No $Kind targets for $From ($Symbol)" }
  $Source = Read-InventoryText $From
  $Match = [regex]::Match($Source, $Evidence)
  if (-not $Match.Success) { throw "Expected $Kind evidence missing in $From ($Evidence)" }
  $Line = [regex]::Matches($Source.Substring(0, $Match.Index), $LF).Count + 1
  foreach ($Target in $Targets) {
    if (-not $Files.Contains($Target)) { throw "Unknown $Kind target: $Target" }
    Add-InventoryEdge $From $Kind dynamic $Target $Symbol $Line
  }
}

Import-Module powershell-yaml -RequiredVersion 0.4.12 -Scope Local -ErrorAction Stop
Import-Module (Join-Path $Root 'Core/Libraries/PluginStore.psm1') -Scope Local -ErrorAction Stop
$PluginPlan = Get-DumplingsPluginLoadPlan -Path (Join-Path $Root 'Preset.yaml')
$PresetPath = 'Preset.yaml'
$SelectedDescriptors = @(foreach ($Entry in $PluginPlan.Entries) {
    $Descriptor = [IO.Path]::GetRelativePath($Root, (Join-Path $Entry.Directory 'Plugin.psd1')).Replace('\', '/')
    if ($Files.Contains($Descriptor)) { $Descriptor }
  })
Add-ObservedRoute 'Core/Libraries/Host.psm1' 'Get-DumplingsPluginLoadPlan' preset-selection $SelectedDescriptors 'registered stores and selected plugins'
Add-ObservedRoute 'Core/Worker.ps1' 'Import-DumplingsPluginLoadPlan' preset-import $SelectedDescriptors 'worker-runspace import'
$HookOwners = @($PluginPlan.Directories | ForEach-Object { [IO.Path]::GetRelativePath($Root, $_).Replace('\', '/') })
$HookPhases = [ordered]@{
  RunnerStarting         = 'coordinator'
  WorkerStarting         = 'worker-runspace'
  BeforeTask             = 'worker-runspace'
  AfterTask              = 'worker-runspace'
  TaskCompleted          = 'worker-runspace'
  WorkerStopping         = 'worker-runspace'
  BeforeForcedWorkerStop = 'coordinator'
  RunnerStopping         = 'coordinator'
}
for ($OwnerIndex = 0; $OwnerIndex -lt $HookOwners.Count; $OwnerIndex++) {
  $RelativeOwner = $HookOwners[$OwnerIndex]
  foreach ($Phase in $PluginPlan.Entries[$OwnerIndex].Hooks) {
    $Path = "$RelativeOwner/Hooks/$Phase.ps1"
    $Context = $HookPhases[$Phase]
    $Caller = if ($Context -eq 'worker-runspace') { 'Core/Worker.ps1' } else { 'Core/Libraries/TaskLoop.psm1' }
    $Files[$Path].role = 'lifecycle'
    $Files[$Path].hook = [ordered]@{ phase = $Phase; context = $Context; ownerOrder = $OwnerIndex + 1 }
    Add-InventoryEdge $PresetPath hook-owner dynamic $Path $RelativeOwner
    Add-ObservedRoute $Caller "-Name $Phase\b" hook-dispatch @($Path) $Phase
  }
}

$TaskModelProviders = [ordered]@{}
foreach ($Entry in $PluginPlan.Entries) {
  if ($Entry.Id -notin 'Task.Simple', 'Task.Package' -or !$Entry.Initialize) { continue }
  $Target = [IO.Path]::GetRelativePath($Root, $Entry.Initialize).Replace('\', '/')
  Add-InventoryEdge "$Package/Plugins/$($Entry.Id)/Plugin.psd1" model-bootstrap static $Target
}
$RegistrationSources = Get-OrderedNames @($Asts.Keys -like "$Package/Plugins/Task.*/*" | Where-Object { $_ -match '[.]psm?1$' })
foreach ($Path in $RegistrationSources) {
  foreach ($Registration in $Asts[$Path].FindAll({ param($Node)
        $Node -is [System.Management.Automation.Language.CommandAst] -and $Node.GetCommandName() -ceq 'Register-DumplingsTaskProvider'
      }, $true)) {
    $Names = @(Get-CommandArguments $Registration Name)
    $Factories = @($Registration.FindAll({ param($Node)
          $Node -is [System.Management.Automation.Language.CommandAst] -and $Node.GetCommandName() -match '^New-Dumplings\w+TaskContext$'
        }, $true) | ForEach-Object GetCommandName)
    if ($Names.Count -ne 1 -or $Factories.Count -ne 1 -or !$CommandOwners.ContainsKey($Factories[0]) -or $CommandOwners[$Factories[0]].Count -ne 1) {
      throw "Unsupported task provider registration in ${Path}:$($Registration.Extent.StartLineNumber)."
    }
    $Name = $Names[0]
    $Target = $CommandOwners[$Factories[0]][0]
    if ($TaskModelProviders.Contains($Name) -and $TaskModelProviders[$Name] -cne $Target) { throw "Multiple factories for task provider '$Name'." }
    $TaskModelProviders[$Name] = $Target
    Add-InventoryEdge $Path model-load static $Target $Name $Registration.Extent.StartLineNumber
  }
}
foreach ($Name in 'PackageTask', 'SimpleTask') {
  if (!$TaskModelProviders.Contains($Name)) { throw "Missing registration for built-in task provider '$Name'." }
}
foreach ($Name in $TaskModelProviders.Keys) {
  Add-ObservedRoute 'Core/Worker.ps1' 'New-DumplingsProviderTask' model-selection @($TaskModelProviders[$Name]) $Name
}
foreach ($Entry in $PluginPlan.Entries) {
  $Descriptor = [IO.Path]::GetRelativePath($Root, (Join-Path $Entry.Directory 'Plugin.psd1')).Replace('\', '/')
  foreach ($Module in $Entry.Modules) {
    $Target = [IO.Path]::GetRelativePath($Root, $Module).Replace('\', '/')
    Add-InventoryEdge $Descriptor ordered-load static $Target
  }
  if ($Entry.Initialize) {
    $Target = [IO.Path]::GetRelativePath($Root, $Entry.Initialize).Replace('\', '/')
    Add-InventoryEdge $Descriptor ordered-load static $Target
  }
}

$Toolkit = "$Package/Plugins/Installer.Toolkit"
$Runtime = "$Toolkit/Libraries/Infrastructure/Runtime.psm1"
foreach ($Source in [regex]::Matches((Read-InventoryText $Runtime), "'([\w]+[.]cs)'")) {
  $Name = $Source.Groups[1].Value
  Add-ObservedRoute $Runtime ([regex]::Escape($Name)) compile-group @("$Toolkit/Source/Managed/InstallerInfrastructure/$Name") 'InstallerInfrastructure'
}
foreach ($Group in 'Kachina', 'InstallShieldInstallScript') {
  $Family = if ($Group -eq 'Kachina') { 'Kachina' } else { 'InstallShield' }
  $FamilyRoot = "$Package/Plugins/Installer.$Family"
  $Targets = @($Files.Keys -like "$FamilyRoot/Source/Managed/$Group/*.cs")
  Add-ObservedRoute "$FamilyRoot/Libraries/Installers/$Group.psm1" 'Filter .[*][.]cs.' compile-group $Targets $Group
}
$ManifestRoot = "$Package/Plugins/WinGet.Manifest"
Add-ObservedRoute "$ManifestRoot/Libraries/WinGet/WinGetManifestSchema.psm1" 'WinGetManifest' schema-selection @($Files.Keys -like "$ManifestRoot/Assets/Schemas/WinGetManifest/*.json") 'schema version and manifest type'
foreach ($Entry in $PluginPlan.Entries) {
  $Owner = [IO.Path]::GetRelativePath($Root, $Entry.Directory).Replace('\', '/')
  $DefinitionPath = "$Owner/Assets/Data/Source.psd1"
  if (!$Files.Contains($DefinitionPath)) { continue }
  $Definition = Import-PowerShellDataFile -LiteralPath (Join-Path $Root $DefinitionPath)
  if (!$Definition.Provider) { continue }
  $Targets = @(foreach ($Script in $Definition.Reader, $Definition.Validator) {
      if ($Script) { "$Owner/$Script" }
    })
  $RegistrationFile = if ($Files.Contains("$Owner/Runtime.ps1")) { "$Owner/Runtime.ps1" } else { "$Owner/Hooks/RunnerStarting.ps1" }
  Add-ObservedRoute $RegistrationFile 'Register-DumplingsSourceProvider' provider-registration $Targets $Definition.Provider
}
$ReleaseSource = "$Package/Plugins/Source.GitHubRelease"
Add-ObservedRoute "$ReleaseSource/Libraries/Read-GitHubRelease.ps1" 'Read-GitHubLatestRelease[.]ps1' provider-reader @("$ReleaseSource/Libraries/Read-GitHubLatestRelease.ps1") 'github-release'
$PlaywrightRoot = "$Package/Plugins/Browser.Playwright"
Add-ObservedRoute "$PlaywrightRoot/Libraries/Browser/Playwright.psm1" 'LoadFrom\(\$AssemblyPath\)' restored-assembly @("$PlaywrightRoot/Assets/Data/PlaywrightRuntime.psd1") 'Microsoft.Playwright.dll (Patchright)'
$InnoRoot = "$Package/Plugins/Installer.Inno"
$WiseRoot = "$Package/Plugins/Installer.Wise"
Add-ObservedRoute "$InnoRoot/Utilities/Update-IFPSLibAssets.ps1" 'dotnet build \$ProjectPath' rebuild @("$InnoRoot/Assets/IFPSLibAssets.psd1") 'upstream commit, .NET SDK and output pins'
Add-ObservedRoute "$Package/Plugins/Installer.CreateInstall/Assets/Providers/SharpCompress.Gentee/README.md" 'dotnet build' build-instructions @($Files.Keys -like '*/SharpCompress.Gentee*.csproj') 'net8.0'
Add-ObservedRoute "$WiseRoot/Source/Managed/Wise/README.md" 'dotnet build .*SabreTools[.]Serialization[.]csproj' rebuild @("$WiseRoot/Assets/Assemblies/SabreTools.Serialization.dll") '3798dbcb479f42cd607e0ac8a01ed06ba892fbe3; net8.0'
Add-ObservedRoute "$InnoRoot/Libraries/Installers/InnoScript.psm1" 'IFPSLibAssets[.]psd1' assembly-selection @(
  "$InnoRoot/Assets/Assemblies/IFPSLib.dll", "$InnoRoot/Assets/Assemblies/NativeMemoryArray.dll", "$InnoRoot/Assets/Assemblies/SharpFloat.dll"
) 'IFPSLibAssets.Assemblies'

foreach ($Pin in $Files["$InnoRoot/Assets/IFPSLibAssets.psd1"].pins.Assemblies) {
  $Assembly = $Files["$InnoRoot/Assets/Assemblies/$($Pin.Name)"]
  if ($Assembly.sha256 -ine $Pin.Sha256 -or $Assembly.assembly.version -ne $Pin.Version) {
    throw "IFPSLib pin disagrees with redistributed assembly: $($Pin.Name)"
  }
  Add-ObservedRoute "$InnoRoot/Libraries/Installers/InnoScript.psm1" 'InnoPascalScriptAssetManifest[.]Assemblies' pinned-assembly @($Assembly.path) $Pin.Name
}
foreach ($Path in ($Files.Keys -like '*.csproj')) {
  $Directory = (Split-Path -Parent $Path).Replace('\', '/')
  if ($Files[$Path].build.properties.EnableDefaultCompileItems -ne 'false') {
    foreach ($Target in ($Files.Keys -like "$Directory/*.cs")) { Add-InventoryEdge $Path sdk-compile-items dynamic $Target 'SDK default compile glob' }
  }
}

foreach ($Managed in $Files.Values) {
  foreach ($Name in $Managed.managedSource.publicTypes) {
    # Keep the host's names in the task lookup. Child-only types are indexed separately below.
    if ($Managed.path.StartsWith("$Package/") -and $Managed.path -notmatch $OptionalFamilySource) { $TypeOwners[$Name] = $Managed.path }
  }
}
$TypeOwners.WinGetVersion = $TypeOwners['Dumplings.Versioning.WinGetVersion']
$TypeOwners.ChunkVersion = $TypeOwners['Dumplings.Versioning.ChunkVersion']
$ChildTypes = @{}
foreach ($Managed in $Files.Values) {
  if ($Managed.path -match $OptionalFamilySource -or $Managed.path.StartsWith("$Toolkit/")) {
    foreach ($Name in $Managed.managedSource.publicTypes) { $ChildTypes[$Name] = $Managed.path }
  }
}

$AssemblyOwners = @{}
foreach ($File in $Files.Values) {
  if (-not $File.assembly) { continue }
  $Repo = $Package
  $AssemblyOwners["$Repo/$($File.assembly.name)"] = $File.path
}
foreach ($File in $Files.Values) {
  if (-not $File.assembly) { continue }
  $Repo = $Package
  foreach ($Reference in $File.assembly.references) {
    $Target = $AssemblyOwners["$Repo/$($Reference.Split('@')[0])"]
    if ($Target) { Add-InventoryEdge $File.path assembly-reference static $Target $Reference }
  }
}

$CoreTracked = @(Get-GitPaths 'Core' @('ls-files', '-z'))
$CoreLocal = @(Get-GitPaths 'Core' @('ls-files', '-z', '--others', '--exclude-standard'))
$CoreConsumers = @($CoreTracked + $CoreLocal | Where-Object { $_ -match '^(Index[.]ps1|Worker[.]ps1|(?:Tests|Libraries)/[^/]+[.]ps(?:1|m1)|Assets/[^/]+[.]cs)$' } |
    ForEach-Object { "Core/$_" })
$RootConsumers = @(Get-GitPaths '.' @('ls-files', '-z', '--', '.github', '.agents/skills', 'Utilities', ':(exclude)Utilities/Testing/Get-ComponentInventory*') |
    Where-Object { $_ -match '\.(ps1|psm1|yaml|yml)$' -and [IO.File]::Exists((Join-Path $Root $_)) })
$ConsumerFiles = [ordered]@{}
$ProductionPaths = @($Files.Keys | Where-Object { $_ -match '\.ps(?:1|m1|d1)$' })
$NativeNames = @('pwsh', 'dotnet', 'git', 'winget', '7z', '7za', 'msiexec', 'node', 'curl', 'tar', 'wsl', 'reg', 'ssh')
$LoadCommands = @('Import-Module', 'Import-PowerShellDataFile', 'Add-Type', 'Import-InstallerManagedSource', 'Import-InstallerManagedAssembly', 'Import-InstallerInfrastructure')
$TaskRows = [Collections.Generic.List[object]]::new()
$TaskHashes = [Collections.Generic.List[string]]::new()
$ConfigKeys = @{}
$TaskDynamicCount = 0
$TaskScriptCount = 0
$TaskConfigCount = 0
$TaskGitArguments = @('--', ':(glob)Tasks/**/*.ps1', ':(glob)Tasks/**/Config.yaml')
$TaskPaths = @(Get-GitPaths '.' (@('ls-files', '-z', '--cached', '--others', '--exclude-standard') + $TaskGitArguments) |
    Where-Object { [IO.File]::Exists((Join-Path $Root $_)) })
$CriticalPaths = @('Preset.yaml', 'Core/Libraries/PluginLayout.psm1', 'Core/Libraries/PluginStore.psm1', 'Core/Libraries/Import-DumplingsPluginLoadPlan.ps1', 'Core/Index.ps1', 'Core/Worker.ps1', 'Core/Libraries/ModuleHooks.psm1', $LockPath)

foreach ($Path in (Get-OrderedNames ($ProductionPaths + $TestPaths.ToArray() + $CoreConsumers + $RootConsumers + $TaskPaths + $CriticalPaths))) {
  $IsTask = $Path.StartsWith('Tasks/')
  $IsSource = $Files.Contains($Path)
  $Source = if ($IsSource) { $Sources[$Path] } else { Read-InventoryText $Path }
  $EdgeCountBefore = $Edges.Count
  $TaskSymbols = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  $TaskTypes = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

  if ($IsTask) {
    $TaskHashes.Add("$Path $(Get-InventoryHash $Source)")
    if ($Path.EndsWith('/Config.yaml')) {
      ++$TaskConfigCount
      foreach ($Match in [regex]::Matches($Source, '(?m)^(?:\uFEFF)?([A-Za-z][\w-]*):')) {
        $Key = $Match.Groups[1].Value
        $ConfigKeys[$Key] = 1 + $ConfigKeys[$Key]
      }
      $Type = [regex]::Match($Source, '(?m)^Type:[ \t]*[''"]?([A-Za-z]\w*)').Groups[1].Value
      $Provider = [regex]::Match($Source, '(?m)^Source:[ \t]*(?:#[^\n]*)?\n[ \t]+Provider:[ \t]*[''"]?([\w.-]+)').Groups[1].Value
      if ($Type -in $TypeOwners.Keys -or $Type -in $TaskModelProviders.Keys -or $Provider) {
        $Row = [ordered]@{ path = $Path }
        if ($Type -in $TypeOwners.Keys -or $Type -in $TaskModelProviders.Keys) { $Row.model = $Type }
        if ($Provider) { $Row.provider = $Provider }
        $TaskRows.Add($Row)
      }
      continue
    }
    ++$TaskScriptCount
  }

  if ($Path -match '\.ya?ml$') {
    foreach ($Match in [regex]::Matches($Source, '(?m)^[^\S\n]*(?!#)[^\n]*?\buses:\s*([^\s#]+)')) {
      $Value = $Match.Groups[1].Value
      if ($Value.StartsWith('./')) {
        $Local = $Value -replace '^\./(?:Dumplings/)?', ''
        $Target = "$Local/action.yml"
        if (-not [IO.File]::Exists((Join-Path $Root $Target))) { $Target = "$Local/action.yaml" }
        if ([IO.File]::Exists((Join-Path $Root $Target))) { Add-InventoryEdge $Path ci-action static $Target }
        else { Add-InventoryEdge $Path ci-action unresolved '' $Value }
      } else { Add-InventoryEdge $Path ci-action static '' $Value }
    }
    foreach ($Match in [regex]::Matches($Source, '(?m)^[ \t]*[^# \t\n][^\n]*?((?:Modules[/\\]Dumplings[.]Plugins|Core|Utilities)[/\\][A-Za-z0-9_.\\/+-]+\.(?:ps1|psm1|psd1|csproj))\b')) {
      $Target = $Match.Groups[1].Value.Replace('\', '/')
      if ([IO.File]::Exists((Join-Path $Root $Target))) { Add-InventoryEdge $Path ci-file static $Target }
    }
  } elseif ($Path -match '\.ps(?:1|m1|d1)$') {
    $Ast = if ($Asts.ContainsKey($Path)) { $Asts[$Path] } else { Get-InventoryAst $Path $Source }
    $UsesExternalFamilySources = $Path -match $OptionalFamilySource
    $Repo = $Package
    foreach ($Command in $Ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true)) {
      $Name = $Command.GetCommandName()
      $Line = $Command.Extent.StartLineNumber
      if (-not $Name) {
        if ($IsTask) { ++$TaskDynamicCount }
        elseif ($IsSource) { Add-InventoryEdge $Path invocation unresolved '' "line:$Line" $Line }
      } else {
        $Qualifier, $Bare = if ($Name.Contains('\') -and $Name -match '^[\w.-]+\\[\w-]+$') { $Name -split '\\', 2 } else { '', $Name }
        if ($CommandOwners.ContainsKey($Bare)) {
          $Candidates = @($CommandOwners[$Bare].Where({ $_.StartsWith("$Repo/") -and
                ((!$UsesExternalFamilySources -and $_ -notmatch $OptionalFamilySource -and $_ -notlike '*/ParserSupport/*') -or ($UsesExternalFamilySources -and ($_ -match $OptionalFamilySource -or ($_.StartsWith("$Toolkit/") -and $_ -notlike '*/Infrastructure/FileSystem.psm1')))) -and
                (-not $Qualifier -or [IO.Path]::GetFileNameWithoutExtension($_) -ieq $Qualifier) }))
          if ($Candidates.Count -eq 1 -and $Candidates[0] -ne $Path) {
            if ($IsTask) { $null = $TaskSymbols.Add($Bare) }
            else { Add-InventoryEdge $Path command static $Candidates[0] $Bare $Line }
          } elseif ($Candidates.Count -gt 1 -and -not $IsTask) {
            Add-InventoryEdge $Path command unresolved '' $Name $Line
          }
        }
        if ($IsTask) { continue }
        if ($ExternalOwners.ContainsKey($Bare)) { Add-InventoryEdge $Path locked-module static $LockPath "$Bare : $($ExternalOwners[$Bare])" $Line }
        if (($Bare -replace '\.exe$') -in $NativeNames) { Add-InventoryEdge $Path native-command static '' $Bare $Line }
      }
      if ($IsTask) { continue }

      if ($Name -eq 'Invoke-InstallerBridgeCommand') {
        $Action = Get-CommandArguments $Command Action
        if ($Action) {
          $Family = ([string]$Action).Split('.', 2)[0]
          $Descriptor = "$Package/Plugins/Installer.$Family.InProcess/Installer.$Family.InProcess.psm1"
          if (!$Files.Contains($Descriptor)) { throw "Unknown parser action '$Action' at $Path line $Line" }
          Add-InventoryEdge $Path bridge-action dynamic $Descriptor $Action $Line
        } else { Add-InventoryEdge $Path bridge-action unresolved '' "line:$Line" $Line }
      }
      if ($Name -in $LoadCommands -or $Command.InvocationOperator -in 'Dot', 'Ampersand') {
        $Targets = @(foreach ($Literal in (Get-LiteralStrings $Command)) { Find-InventoryTarget $Path $Literal.Value })
        foreach ($Target in (Get-OrderedNames $Targets)) {
          if ($Target -ne $Path) { Add-InventoryEdge $Path load static $Target $Name $Line }
        }
        if (-not $Targets.Count -and $IsSource -and ($Name -in $LoadCommands)) {
          $External = @(Get-LiteralStrings $Command | Where-Object Value -in $ExternalOwners.Keys)
          if ($External.Count) { Add-InventoryEdge $Path locked-module static $LockPath $ExternalOwners[$External[0].Value] $Line }
          else { Add-InventoryEdge $Path $Name unresolved '' "line:$Line" $Line }
        }
      }
    }
    foreach ($TypeNode in $Ast.FindAll({ param($Node)
          $Node -is [System.Management.Automation.Language.TypeExpressionAst] -or $Node -is [System.Management.Automation.Language.TypeConstraintAst]
        }, $true)) {
      $Name = $TypeNode.TypeName.FullName
      $TypeTable = if ($UsesExternalFamilySources) { $ChildTypes } else { $TypeOwners }
      if (-not $TypeTable.ContainsKey($Name) -or $TypeTable[$Name] -eq $Path) { continue }
      if ($IsTask) { $null = $TaskTypes.Add($Name) }
      else { Add-InventoryEdge $Path type static $TypeTable[$Name] $Name $TypeNode.Extent.StartLineNumber }
    }
    if ($IsTask) {
      if ($TaskSymbols.Count -or $TaskTypes.Count) {
        $Row = [ordered]@{ path = $Path }
        if ($TaskSymbols.Count) { $Row.commands = @(Get-OrderedNames @($TaskSymbols)) }
        if ($TaskTypes.Count) { $Row.types = @(Get-OrderedNames @($TaskTypes)) }
        $TaskRows.Add($Row)
      }
      continue
    }
    foreach ($Literal in (Get-LiteralStrings $Ast)) {
      foreach ($Target in (Find-InventoryTarget $Path $Literal.Value)) {
        if ($Target -ne $Path) { Add-InventoryEdge $Path file-reference static $Target '' $Literal.Extent.StartLineNumber }
      }
    }
    foreach ($Using in $Ast.UsingStatements) {
      if ($Using.UsingStatementKind -ne 'Module') { continue }
      $Name = $Using.Name.Value
      $Target = @(Find-InventoryTarget $Path $Name)
      if ($Target.Count -eq 1) { Add-InventoryEdge $Path using-module static $Target[0] $Name $Using.Extent.StartLineNumber }
      elseif ($Name) { Add-InventoryEdge $Path using-module static '' $Name $Using.Extent.StartLineNumber }
    }
  }
  if (-not $IsSource -and ($Edges.Count -gt $EdgeCountBefore -or $Path -in $CriticalPaths -or $Path -in $Edges.from)) {
    $ConsumerFiles[$Path] = Get-InventoryHash $Source
  }
}

# A known dynamic route supplements, rather than erases, unresolved individual call sites.
$Summary = [ordered]@{
  schemaVersion          = 1
  repositories           = $Revisions
  mappingTextSha256      = Get-InventoryHash (Read-InventoryText 'Utilities/Testing/Data/inventory/owners.json')
  counts                 = [ordered]@{
    files            = $Files.Count
    modified         = @($Files.Values | Where-Object state -eq modified).Count
    untracked        = @($Files.Values | Where-Object state -eq untracked).Count
    modules          = @($Files.Keys -like '*.psm1').Count
    functions        = ($Files.Values.exports.function | Measure-Object).Count
    hooks            = @($Files.Values | Where-Object { $_.hook }).Count
    managedSources   = @($Files.Values | Where-Object { $_.managedSource }).Count
    assemblies       = @($Files.Values | Where-Object { $_.assembly }).Count
    edges            = $Edges.Count
    static           = @($Edges | Where-Object status -eq static).Count
    dynamic          = @($Edges | Where-Object status -eq dynamic).Count
    unresolved       = @($Edges | Where-Object status -eq unresolved).Count
    taskScripts      = $TaskScriptCount
    taskConfigs      = $TaskConfigCount
    taskConsumerRows = $TaskRows.Count
  }
  pluginLoadPlan         = [ordered]@{ preset = $PresetPath; plugins = @($PluginPlan.Entries.Id); hookOwners = $HookOwners }
  packageLoadOrder       = @($Edges | Where-Object kind -eq ordered-load | ForEach-Object to)
  moduleLock             = ConvertTo-OrderedInventoryData $ModuleLock
  consumerTextSha256     = $ConsumerFiles
  taskCorpusTextSha256   = Get-InventoryHash ($TaskHashes -join $LF)
  taskConfigKeys         = ConvertTo-OrderedInventoryData $ConfigKeys
  taskTypeTargets        = ConvertTo-OrderedInventoryData $TypeOwners
  taskDynamicInvocations = $TaskDynamicCount
  parseFailures          = $ParseFailures.ToArray()
}
if (@($ParseFailures | Where-Object { $Files.Contains($_.path) -and $false -in $_.issues.expected }).Count) {
  throw "Cannot inventory production sources with unexpected parse errors: $($ParseFailures.path -join ', ')"
}

$Artifacts = [ordered]@{
  'summary.json'         = ($Summary | ConvertTo-Json -Depth 30).ReplaceLineEndings($Eol) + $Eol
  'files.jsonl'          = ($(foreach ($File in $Files.Values) { ConvertTo-Json -InputObject $File -Depth 30 -Compress }) -join $Eol) + $Eol
  'edges.jsonl'          = ($(foreach ($Edge in $Edges) { ConvertTo-Json -InputObject $Edge -Depth 10 -Compress }) -join $Eol) + $Eol
  'task-consumers.jsonl' = ($(foreach ($Row in $TaskRows) { ConvertTo-Json -InputObject $Row -Depth 10 -Compress }) -join $Eol) + $Eol
}
$RecordCounts = @{
  'summary.json'         = 1
  'files.jsonl'          = $Summary.counts.files
  'edges.jsonl'          = $Summary.counts.edges
  'task-consumers.jsonl' = $Summary.counts.taskConsumerRows
}
foreach ($Artifact in $Artifacts.GetEnumerator()) {
  $Target = Join-Path $OutputPath $Artifact.Key
  $Records = if ($Artifact.Key.EndsWith('.jsonl')) { $Artifact.Value.Split($Eol, [StringSplitOptions]::RemoveEmptyEntries) } else { , $Artifact.Value }
  if (@($Records).Count -ne $RecordCounts[$Artifact.Key]) { throw "Incorrect record count in $($Artifact.Key)" }
  foreach ($Record in $Records) {
    $Document = [System.Text.Json.JsonDocument]::Parse($Record)
    $Document.Dispose()
  }
  if ($Check) {
    if (-not [IO.File]::Exists($Target) -or [IO.File]::ReadAllText($Target).ReplaceLineEndings($LF) -cne $Artifact.Value.ReplaceLineEndings($LF)) {
      throw "Inventory is stale or missing: $($Artifact.Key). Run Get-ComponentInventory.ps1."
    }
  } else { [IO.File]::WriteAllText($Target, $Artifact.Value, $Utf8) }
}
[pscustomobject]$Summary.counts

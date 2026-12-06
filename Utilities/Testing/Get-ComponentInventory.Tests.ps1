#Requires -Version 7.4

Describe 'Component inventory artifacts' {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Inventory = Join-Path $Root 'Utilities/Testing/Data/inventory'
    $Summary = Get-Content (Join-Path $Inventory 'summary.json') -Raw | ConvertFrom-Json -AsHashtable
    $Files = @(Get-Content (Join-Path $Inventory 'files.jsonl') | ConvertFrom-Json -AsHashtable)
    $Edges = @(Get-Content (Join-Path $Inventory 'edges.jsonl') | ConvertFrom-Json -AsHashtable)
    $Tasks = @(Get-Content (Join-Path $Inventory 'task-consumers.jsonl') | ConvertFrom-Json -AsHashtable)
    $ByPath = @{}
    foreach ($File in $Files) { $ByPath.Add($File.path, $File) }
  }

  It 'strictly parses both JSON files and every JSONL record with the declared counts' {
    $Expected = @{
      'owners.json'          = 1
      'summary.json'         = 1
      'files.jsonl'          = $Summary.counts.files
      'edges.jsonl'          = $Summary.counts.edges
      'task-consumers.jsonl' = $Summary.counts.taskConsumerRows
    }
    foreach ($Name in $Expected.Keys) {
      $Path = Join-Path $Inventory $Name
      $Records = if ($Name.EndsWith('.jsonl')) { Get-Content -LiteralPath $Path } else { Get-Content -LiteralPath $Path -Raw }
      @($Records).Count | Should -Be $Expected[$Name]
      foreach ($Record in $Records) {
        $Document = [System.Text.Json.JsonDocument]::Parse($Record)
        $Kind = $Document.RootElement.ValueKind
        $Document.Dispose()
        if ($Kind -ne [System.Text.Json.JsonValueKind]::Object) { throw "Non-object record in $Name" }
      }
    }
    $Files.Count | Should -BeGreaterThan 0
    $Edges.Count | Should -BeGreaterThan 0
    $Tasks.Count | Should -BeGreaterThan 0
    foreach ($Status in 'static', 'dynamic', 'unresolved') {
      @($Edges | Where-Object status -eq $Status).Count | Should -Be $Summary.counts[$Status]
    }
  }

  It 'owns every Git production input, hashes its current content, and records exact assembly versions' {
    $Expected = @(foreach ($Repo in 'Modules/Dumplings.Plugins') {
        $GitRoot = Join-Path $Root $Repo
        $Tracked = & git -C $GitRoot ls-files
        if ($LASTEXITCODE) { throw "Cannot list tracked files in $Repo" }
        $Local = & git -C $GitRoot ls-files --others --exclude-standard
        if ($LASTEXITCODE) { throw "Cannot list local files in $Repo" }
        $Local = $Local | Where-Object {
          $_ -notmatch '(^|/)(bin|obj)/' -and $_ -match '^(?:(?:Licenses|Plugins|Utilities|Tests|docs)/|THIRD-PARTY-NOTICES[.]md$|[^/]+\.(?:ps1|psm1|psd1)$)'
        }
        foreach ($Relative in @($Tracked) + @($Local)) {
          if ($Relative -and $Relative -notmatch '^(?:Plugins/[^/]+/)?Tests/' -and [IO.File]::Exists((Join-Path $GitRoot $Relative))) { "$Repo/$Relative" }
        }
      })
    $Missing = @(Compare-Object ($Expected | Sort-Object -Unique) ($ByPath.Keys | Sort-Object))
    $Missing | Should -BeNullOrEmpty
    foreach ($File in $Files) {
      if (-not $File.owner -or -not $File.licenseBasis) { throw "Incomplete ownership: $($File.path)" }
      $Path = Join-Path $Root $File.path
      if ($File.sha256) {
        $Hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($Hash -cne $File.sha256) { throw "Binary hash mismatch: $($File.path)" }
        if ($File.assembly) {
          $Version = [Reflection.AssemblyName]::GetAssemblyName($Path).Version.ToString()
          if ($Version -cne $File.assembly.version) { throw "Assembly version mismatch: $($File.path)" }
        }
      } else {
        $Bytes = [Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText($Path).ReplaceLineEndings([string][char]10))
        $Hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
        if ($Hash -cne $File.textSha256) { throw "Text inventory mismatch: $($File.path)" }
      }
    }
  }

  It 'links public commands, models, lifecycle hooks, CI, providers, and the parser boundary' {
    $P = 'Modules/Dumplings.Plugins'
    $Toolkit = "$P/Plugins/Installer.Toolkit"
    $ByPath["$P/Plugins/Installer.Burn/Libraries/Installers/Burn.psm1"].owner | Should -Be 'Installer.Burn'
    $ByPath["$Toolkit/Assets/Assemblies/SharpCompress.dll"].owner | Should -Be 'Installer.Toolkit'
    $Advanced = "$P/Plugins/Installer.AdvancedInstaller"
    foreach ($case in @{ x64 = 'Amd64'; x86 = 'I386'; arm64 = 'Arm64' }.GetEnumerator()) {
      $native = $ByPath["$Advanced/Assets/Native/$($case.Key)/AdvancedInstaller7z.dll"]
      $native.nativeMachine | Should -BeExactly $case.Value
      $native.role | Should -BeExactly 'native-binary'
    }
    $Lzma = $ByPath["$Advanced/Source/Native/AdvancedInstaller7z/LzmaSdk-26.06.zip"]
    $Lzma.role | Should -BeExactly 'source-archive'
    $Lzma.license | Should -BeExactly 'Public domain'
    $Compiled = @($Edges | Where-Object { $_.kind -eq 'compile-group' -and $_.from -eq "$Toolkit/Libraries/Infrastructure/Runtime.psm1" })
    $Compiled.to | Should -Contain "$Toolkit/Source/Managed/InstallerInfrastructure/BinaryIO.cs"
    ($Compiled.to | Split-Path -Leaf) | Should -Not -Contain 'InstallShieldTransform.cs'
    $ByPath["$P/Plugins/Installer.MSIX/Libraries/Installers/MSIX.psm1"].aliasTargets['Read-SignatureSha256FromMSIX'] | Should -Be 'Get-MSIXSignatureHash'
    $ByPath["$P/Plugins/Data.Versioning/Source/Managed/Versioning/Versioning.cs"].managedSource.publicTypes | Should -Contain 'Dumplings.Versioning.WinGetVersion'
    $ByPath["$P/Plugins/Network.GitHub/Network.GitHub.psm1"].owner | Should -Be 'Network.GitHub'
    $ByPath["$P/Plugins/Source.GitHubRelease/Libraries/Read-GitHubLatestRelease.ps1"].owner | Should -Be 'Source.GitHubRelease'
    $Summary.counts.Contains('workerActions') | Should -BeFalse
    @($Edges | Where-Object kind -eq dispatch).Count | Should -Be 0
    @($Edges | Where-Object kind -eq ci-action).Count | Should -BeGreaterThan 0
    @($Edges | Where-Object { $_.kind -eq 'bridge-action' }) | Should -HaveCount 0
    $Tasks | Where-Object path -eq 'Tasks/qyzhg.Prism/Config.yaml' |
      Select-Object -ExpandProperty provider | Should -Be 'github-release'
    ($Tasks | Where-Object path -ceq 'Tasks/Postman.Postman/Ice.ps1').commands | Should -Contain 'Get-TextContent'
    ($Tasks | Where-Object path -ceq 'Tasks/Redisant.Changelog/Read-ReleaseNotes.ps1').commands | Should -Contain 'Format-Text'
    $Broken = @($Edges | Where-Object { $_.to -and -not [IO.File]::Exists((Join-Path $Root $_.to)) })
    $Broken | Should -BeNullOrEmpty
  }

  It 'attributes common owners, including owners not selected by the preset, from their descriptors' {
    $P = 'Modules/Dumplings.Plugins/Plugins'
    $Descriptors = @(Get-ChildItem -Path (Join-Path $Root "$P/*/Plugin.psd1") -File)
    $Descriptors.Count | Should -BeGreaterThan $Summary.pluginLoadPlan.plugins.Count
    $OwnerIds = @{}
    foreach ($Descriptor in $Descriptors) {
      $Id = (Import-PowerShellDataFile -LiteralPath $Descriptor.FullName).Id
      $OwnerIds[$Descriptor.Directory.Name] = $Id
      $ByPath["$P/$Id/Plugin.psd1"].role | Should -BeExactly 'plugin-descriptor'
    }
    foreach ($File in $Files) {
      if ($File.path -cmatch "^$([regex]::Escape($P))/([^/]+)/" -and $File.owner -cne $OwnerIds[$Matches[1]]) {
        throw "Source owner does not match Plugin.psd1: $($File.path) ($($File.owner))"
      }
    }
    $Msi = "$P/Installer.MSI"
    $MsiModule = "$Msi/Libraries/Installers/MSI.psm1"
    $ByPath[$MsiModule].exports.function | Should -Contain 'Get-MsiInstallerInfo'
    $Edges | Where-Object { $_.from -ceq "$Msi/Plugin.psd1" -and $_.kind -ceq 'ordered-load' } |
      Select-Object -ExpandProperty to | Should -Contain $MsiModule
  }

  It 'retains provider, compile, and runtime pin edges at the migrated paths' {
    $P = 'Modules/Dumplings.Plugins/Plugins'
    $GitHub = "$P/Source.GitHubRelease"
    $Reader = "$GitHub/Libraries/Read-GitHubRelease.ps1"
    $Registration = @($Edges | Where-Object { $_.kind -ceq 'provider-registration' -and $_.symbol -ceq 'github-release' })
    $Registration.from | Select-Object -Unique | Should -BeExactly "$GitHub/Runtime.ps1"
    @($Registration.to | Sort-Object) | Should -Be @($Reader, "$GitHub/Libraries/Test-GitHubReleaseOptions.ps1")
    $Edges | Where-Object { $_.kind -ceq 'provider-reader' -and $_.from -ceq $Reader } |
      Select-Object -ExpandProperty to | Should -BeExactly "$GitHub/Libraries/Read-GitHubLatestRelease.ps1"

    $Kachina = "$P/Installer.Kachina"
    @($Edges | Where-Object { $_.kind -ceq 'compile-group' -and $_.symbol -ceq 'Kachina' }).to |
      Should -Contain "$Kachina/Source/Managed/Kachina/KachinaHash.cs"
    $Runtime = "$P/Browser.Playwright/Assets/Data/PlaywrightRuntime.psd1"
    $ByPath[$Runtime].pins.RuntimeId | Should -BeExactly 'Patchright'
    @($Edges | Where-Object kind -CEQ 'restored-assembly').to | Should -Contain $Runtime
  }

  It 'records only preset-selected hook owners in runtime order' {
    $P = 'Modules/Dumplings.Plugins'
    Import-Module powershell-yaml -RequiredVersion 0.4.12 -Scope Local -ErrorAction Stop
    Import-Module (Join-Path $Root 'Core/Libraries/PluginStore.psm1') -Scope Local -ErrorAction Stop
    Import-Module (Join-Path $Root 'Core/Libraries/ModuleHooks.psm1') -Scope Local -ErrorAction Stop
    $Selection = Get-DumplingsPluginLoadPlan -Path (Join-Path $Root $Summary.pluginLoadPlan.preset)
    $DeclaredOwners = @($Selection.Directories | ForEach-Object { [IO.Path]::GetRelativePath($Root, $_).Replace('\', '/') })
    $Summary.pluginLoadPlan.hookOwners | Should -Be $DeclaredOwners
    $Summary.pluginLoadPlan.plugins | Should -Be @($Selection.Entries.Id)
    $Plan = Get-DumplingsModuleHookPlan -ModuleDirectory $Selection.Directories
    $RecordedHooks = @($Files | Where-Object { $_.hook })
    $RecordedHooks.Count | Should -Be $Summary.counts.hooks
    @($Edges | Where-Object kind -eq hook-dispatch).Count | Should -Be $RecordedHooks.Count
    @($Edges | Where-Object kind -eq hook-owner).Count | Should -Be $RecordedHooks.Count
    foreach ($Phase in $Plan.Hooks.Keys) {
      $Expected = @($Plan.Hooks[$Phase] | ForEach-Object { [IO.Path]::GetRelativePath($Root, $_).Replace('\', '/') })
      $Recorded = @($RecordedHooks | Where-Object { $_.hook.phase -ceq $Phase } | Sort-Object { $_.hook.ownerOrder } | ForEach-Object path)
      ($Recorded -join ',') | Should -BeExactly ($Expected -join ',')
    }
    foreach ($Hook in $RecordedHooks) {
      $Owner = $DeclaredOwners[$Hook.hook.ownerOrder - 1]
      $Hook.path | Should -BeExactly "$Owner/Hooks/$($Hook.hook.phase).ps1"
    }
    @($Edges | Where-Object kind -eq module-discovery) | Should -HaveCount 0
    @($Files.path | Where-Object { $_ -like "$P/PackageModule.ps*" -or $_ -eq "$P/Index.ps1" -or $_ -eq "$P/HookOwners.psd1" }) | Should -HaveCount 0
  }

  It 'links the task plugin registrations and worker selections to the production factories' {
    $P = 'Modules/Dumplings.Plugins'
    @($Edges | Where-Object kind -eq model-bootstrap | Select-Object -ExpandProperty to | Sort-Object) | Should -Be @("$P/Plugins/Task.Package/Initialize.ps1", "$P/Plugins/Task.Simple/Initialize.ps1")
    $Registration = @($Edges | Where-Object kind -eq model-load)
    $Selections = @($Edges | Where-Object kind -eq model-selection)
    foreach ($Pair in @{ PackageTask = 'Task.Package'; SimpleTask = 'Task.Simple' }.GetEnumerator()) {
      $Owner = "$P/Plugins/$($Pair.Value)"
      $Factory = "$Owner/$($Pair.Value).psm1"
      $Registered = @($Registration | Where-Object symbol -CEQ $Pair.Key)
      $Registered.Count | Should -BeGreaterThan 0
      foreach ($Entry in $Registered) {
        $Entry.from.StartsWith("$Owner/", [StringComparison]::Ordinal) | Should -BeTrue
        $Entry.to | Should -BeExactly $Factory
      }
      $Selections | Where-Object { $_.from -ceq 'Core/Worker.ps1' -and $_.symbol -ceq $Pair.Key } |
        Select-Object -ExpandProperty to | Should -BeExactly $Factory
    }
    @($Files | Where-Object { $_.path -like "$P/Models/*" }) | Should -HaveCount 0
  }

  It 'assigns the shared parser primitives and the optional families to their source owners' {
    $P = 'Modules/Dumplings.Plugins'
    $base = "$P/Plugins"
    $ByPath["$base/Installer.Toolkit/Libraries/ParserSupport/FileSystem.psm1"].license | Should -Be 'MIT'
    $ByPath["$base/Installer.AdvancedInstaller/Installer.AdvancedInstaller.psd1"].license | Should -Be 'GPL-2.0-or-later'
    $Legal = "$P/Licenses/Installers"
    $ByPath["$Legal/LICENSE"].owner | Should -BeExactly 'Distribution.Metadata'
    $ByPath["$Legal/LICENSE"].license | Should -BeExactly 'GPL-3.0-or-later'
    $ByPath["$Legal/Assets/Licenses/MIT.txt"].license | Should -BeExactly 'MIT'
    $ByPath["$base/Installer.SetupFactory/Source/Managed/SetupFactory/CrusherLh5Decoder.cs"].noticeHeadings |
      Should -Contain 'Lhasa'
    @($Files.path -like "$base/Installer.Licenses/*") | Should -HaveCount 0
    @($Files.path -like "$base/Installer.ParserWorker/*") | Should -HaveCount 0
    @($Files.path -like 'Modules/InstallerParsers/Assets/*') | Should -HaveCount 0
    @($Files.path -like 'Modules/InstallerParsers/Libraries/*') | Should -HaveCount 0
    @($Files.path -like 'Modules/InstallerParsers/Plugins/*') | Should -HaveCount 0
  }

  It 'assigns each parser implementation to the plugin that ships its source' {
    $Parsers = @($Files | Where-Object { $_.path -match '/Libraries/Installers/[^/]+[.]psm1$' })
    $Parsers.Count | Should -BeGreaterThan 0
    foreach ($Parser in $Parsers) {
      if ($Parser.path -notmatch '/Plugins/([^/]+)/Libraries/Installers/' -or $Parser.owner -cne $Matches[1]) {
        throw "Parser source and owner disagree: $($Parser.path) ($($Parser.owner))"
      }
    }
  }

  It 'recognizes managed version types used by repository service classes' {
    $TypeOwner = $ByPath['Modules/Dumplings.Plugins/Plugins/Data.Versioning/Source/Managed/Versioning/Versioning.cs']
    $TypeOwner.managedSource.publicTypes | Should -Contain 'Dumplings.Versioning.WinGetVersion'
    foreach ($Owner in 'WinGet.Repository.GitHub', 'WinGet.Repository.Local', 'WinGet.Repository.ReadChain') {
      $Failures = @($Summary.parseFailures | Where-Object path -Like "*/Plugins/$Owner/*")
      foreach ($Failure in $Failures) {
        @($Failure.issues | Where-Object { !$_.expected }) | Should -HaveCount 0
      }
    }
  }
}

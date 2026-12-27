#Requires -Version 7.6
<#
.SYNOPSIS
  Executable repository governance guards converted from AGENTS.md prose rules.
.DESCRIPTION
  Verifies structural invariants that can be checked mechanically without agent prose:
  module-wide $ErrorActionPreference bans, cross-plugin relative import bans, GPL opt-in
  preset isolation, secret ignore rules, no PackageModule bootstrap, and no large
  tracked binaries in Tests.
#>

BeforeAll {
  $Script:RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
  $Script:CoreRoot = Join-Path $Script:RepoRoot 'Core'
  $Script:PluginsRoot = Join-Path $Script:RepoRoot 'Modules\Dumplings.Plugins'
}

Describe 'Repository governance guards' -Tag Unit {
  It 'bans new top-level module-wide $ErrorActionPreference in Core and plugin modules' {
    # Legacy plugin modules recorded before governance enforcement; new modules must not add top-level $ErrorActionPreference.
    $LegacyAllowlist = [Collections.Generic.HashSet[string]]::new(
      [string[]]@(
        'Modules/Dumplings.Plugins/Plugins/Browser.WebDriver/Libraries/Browser/WebDriver.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Core/Libraries/Messaging/MessageQueue.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Core/Libraries/Messaging/Messaging.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Matrix/Libraries/Messaging/Matrix.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Telegram/Libraries/Messaging/Telegram.psm1',
        'Modules/Dumplings.Plugins/Plugins/Network.SourceIdentity/Libraries/Networking/SourceIdentity.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Manifest/Libraries/WinGet/WinGetManifestSchema.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Manifest/Libraries/WinGet/WinGetManifestValidation.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Repository/Libraries/WinGet/WinGetGitHubRepo.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Repository/Libraries/WinGet/WinGetLocalRepo.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Update/Libraries/WinGet/WinGetManifestUpdate.psm1'
      ),
      [StringComparer]::OrdinalIgnoreCase
    )
    $Violations = [Collections.Generic.List[string]]::new()
    $ModuleFiles = @(
      Get-ChildItem -Path (Join-Path $Script:CoreRoot 'Libraries') -Filter '*.psm1' -File
      Get-ChildItem -Path (Join-Path $Script:PluginsRoot 'Plugins') -Filter '*.psm1' -Recurse -File
    )
    foreach ($File in $ModuleFiles) {
      $RelPath = $File.FullName.Substring($Script:RepoRoot.Length + 1).Replace('\', '/')
      if ($LegacyAllowlist.Contains($RelPath)) { continue }
      $Tokens = $null
      $Errors = $null
      $Ast = [Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$Tokens, [ref]$Errors)
      $RealErrors = @($Errors | Where-Object { $_.ErrorId -ne 'TypeNotFound' })
      if ($RealErrors.Count -gt 0) {
        $Violations.Add("${RelPath}: parse error")
        continue
      }
      foreach ($Stmt in @($Ast.EndBlock.Statements)) {
        if ($Stmt -is [Management.Automation.Language.AssignmentStatementAst] -and
          $Stmt.Left -is [Management.Automation.Language.VariableExpressionAst] -and
          $Stmt.Left.VariablePath.UserPath -ieq 'ErrorActionPreference') {
          $Violations.Add("${RelPath}:$($Stmt.Extent.StartLineNumber)")
        }
      }
    }
    $Violations | Should -BeNullOrEmpty
  }

  It 'bans cross-plugin relative or sibling-path module imports inside Modules/Dumplings.Plugins/Plugins' {
    # Only Installer.Toolkit's standalone runspace helper retains a legacy checkout fallback;
    # all cross-plugin sibling-path workarounds have been eliminated.
    $LegacySiblingAllowlist = [Collections.Generic.HashSet[string]]::new(
      [string[]]@(
        'Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1'
      ),
      [StringComparer]::OrdinalIgnoreCase
    )
    $PluginsDir = Join-Path $Script:PluginsRoot 'Plugins'
    $Violations = [Collections.Generic.List[string]]::new()
    $Files = Get-ChildItem -Path $PluginsDir -Include '*.ps1', '*.psm1', '*.psd1' -Recurse -File |
      Where-Object { $_.FullName -notmatch '[\\/]Tests[\\/]' }
    foreach ($File in $Files) {
      $RelPath = $File.FullName.Substring($PluginsDir.Length + 1).Replace('\', '/')
      $LiteralHits = Select-String -Path $File.FullName -Pattern '(?:Import-Module|using\s+module)\s+[''"]?\.\.[\\/]' -ErrorAction SilentlyContinue
      foreach ($Hit in @($LiteralHits)) {
        $Violations.Add("${RelPath}:$($Hit.LineNumber) (literal relative import)")
      }
      if ($LegacySiblingAllowlist.Contains($RelPath)) { continue }
      # Subdirectory depth inside the plugin root (0 for plugin-root files like Initialize.ps1).
      $SubdirDepth = ($RelPath -split '/').Count - 2
      $DynamicHits = Select-String -Path $File.FullName -Pattern 'Join-Path[^\r\n]*((?:\.\.[\\/])+)|Split-Path\s+-Parent\s+\$(?:PSScriptRoot|Script:[A-Za-z0-9_]+Owner)' -ErrorAction SilentlyContinue
      foreach ($Hit in @($DynamicHits)) {
        if ($Hit.Line -match '^\s*#') { continue }
        if ($Hit.Line -match 'Split-Path\s+-Parent\s+\$PSScriptRoot') {
          if ($SubdirDepth -eq 0) {
            $Violations.Add("${RelPath}:$($Hit.LineNumber) (dynamic sibling-plugin path traversal)")
          }
          continue
        }
        if ($Hit.Line -match 'Split-Path\s+-Parent\s+\$Script:[A-Za-z0-9_]+Owner') {
          $Violations.Add("${RelPath}:$($Hit.LineNumber) (dynamic sibling-plugin path traversal)")
          continue
        }
        $UpMatches = [regex]::Matches($Hit.Line, '(?:\.\.[\\/])+')
        foreach ($M in $UpMatches) {
          $UpLevels = ([regex]::Matches($M.Value, '\.\.[\\/]')).Count
          if ($UpLevels -gt $SubdirDepth) {
            $Violations.Add("${RelPath}:$($Hit.LineNumber) (dynamic sibling-plugin path traversal)")
            break
          }
        }
      }
    }
    $Violations | Should -BeNullOrEmpty
  }

  It 'bans raw [xml] parsing conversions in Installer.* production modules' {
    $PluginsDir = Join-Path $Script:PluginsRoot 'Plugins'
    $Violations = [Collections.Generic.List[string]]::new()
    $Files = Get-ChildItem -Path $PluginsDir -Include '*.ps1', '*.psm1' -Recurse -File |
      Where-Object {
        $Rel = $_.FullName.Substring($PluginsDir.Length + 1).Replace('\', '/')
        $Rel -like 'Installer.*/*' -and $Rel -notmatch '/Tests/' -and $Rel -notlike 'Installer.Toolkit/Libraries/Infrastructure/Binary.psm1'
      }
    foreach ($File in $Files) {
      $RelPath = $File.FullName.Substring($PluginsDir.Length + 1).Replace('\', '/')
      $Tokens = $null
      $Errors = $null
      $Ast = [Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$Tokens, [ref]$Errors)
      $RealErrors = @($Errors | Where-Object { $_.ErrorId -ne 'TypeNotFound' })
      if ($RealErrors.Count -gt 0) {
        $Violations.Add("${RelPath}: parse error")
        continue
      }
      # Catch both `[xml]$Doc = $Text` (TypeConstraintAst on assignment target) and `$Doc = [xml]$Text` (ConvertExpressionAst),
      # resolving shortened aliases such as [Xml.XmlDocument] to [System.Xml.XmlDocument].
      $IsXmlDocumentType = {
        param($TypeNameAst)
        $Resolved = $TypeNameAst.GetReflectionType()
        if ($Resolved -eq [System.Xml.XmlDocument]) { return $true }
        return ($TypeNameAst.FullName -iin @('xml', 'Xml.XmlDocument', 'System.Xml.XmlDocument'))
      }
      foreach ($Conv in $Ast.FindAll({ param($Node) $Node -is [Management.Automation.Language.ConvertExpressionAst] }, $true)) {
        if (& $IsXmlDocumentType $Conv.Type.TypeName) {
          $Violations.Add("${RelPath}:$($Conv.Extent.StartLineNumber): $($Conv.Extent.Text)")
        }
      }
      foreach ($Assign in $Ast.FindAll({ param($Node) $Node -is [Management.Automation.Language.AssignmentStatementAst] }, $true)) {
        if ($Assign.Left -is [Management.Automation.Language.ConvertExpressionAst]) {
          if (& $IsXmlDocumentType $Assign.Left.Type.TypeName) {
            $Violations.Add("${RelPath}:$($Assign.Extent.StartLineNumber): $($Assign.Left.Extent.Text)")
          }
        }
      }
    }
    $Violations | Should -BeNullOrEmpty
  }

  It 'keeps GPL parser plugins strictly opt-in under Presets/gpl-parsers.yaml including transitive dependency closures' {
    $PluginsDir = Join-Path $Script:PluginsRoot 'Plugins'
    $Manifests = @(Get-ChildItem -Path $PluginsDir -Filter 'Plugin.psd1' -Recurse -File)
    $Deps = @{}
    $GplOwners = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($Known in @('Installer.AdvancedInstaller', 'Installer.Inno', 'Installer.NSIS', 'Installer.QtInstallerFramework', 'Installer.SetupFactory')) {
      $null = $GplOwners.Add($Known)
    }
    foreach ($Manifest in $Manifests) {
      $Data = Import-PowerShellDataFile -LiteralPath $Manifest.FullName
      $Id = $Data.Id ?? $Data.Name ?? $Manifest.Directory.Name
      $Deps[$Id] = @($Data.Dependencies)
      if ([string]$Data.License -match '\bGPL\b') { $null = $GplOwners.Add($Id) }
    }

    $GplPreset = [IO.File]::ReadAllText((Join-Path $Script:RepoRoot 'Presets\gpl-parsers.yaml'))
    foreach ($Owner in $GplOwners) {
      $GplPreset | Should -Match "(?m)^\s*name:\s*$([regex]::Escape($Owner))\s*$"
    }

    $PermissivePresetPaths = @(
      'Presets\core.yaml',
      'Presets\parsers.yaml',
      'Presets\winget-repository.yaml',
      'Presets\winget-publication.yaml'
    )
    $Violations = [Collections.Generic.List[string]]::new()
    foreach ($PresetRel in $PermissivePresetPaths) {
      $PresetFull = Join-Path $Script:RepoRoot $PresetRel
      if (-not (Test-Path -LiteralPath $PresetFull)) { continue }
      $PresetText = [IO.File]::ReadAllText($PresetFull)
      $Selected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
      $Queue = [Collections.Generic.Queue[string]]::new()
      foreach ($Match in [regex]::Matches($PresetText, '(?m)^\s*(?:-\s+)?name:\s*[''"]?([A-Za-z0-9._-]+)[''"]?\s*(?:#.*)?$')) {
        $Name = $Match.Groups[1].Value
        if ($Selected.Add($Name)) { $Queue.Enqueue($Name) }
      }
      while ($Queue.Count -gt 0) {
        $Current = $Queue.Dequeue()
        if ($GplOwners.Contains($Current)) {
          $Violations.Add("${PresetRel} -> ${Current}")
        }
        if ($Deps.ContainsKey($Current)) {
          foreach ($Dep in $Deps[$Current]) {
            if ($Selected.Add($Dep)) { $Queue.Enqueue($Dep) }
          }
        }
      }
    }
    $Violations | Should -BeNullOrEmpty
    Test-Path -LiteralPath (Join-Path $Script:PluginsRoot 'THIRD-PARTY-NOTICES.md') | Should -BeTrue
  }

  It 'keeps local secret files ignored and untracked in Git' {
    $GitIgnore = [IO.File]::ReadAllText((Join-Path $Script:RepoRoot '.gitignore'))
    $GitIgnore | Should -Match '(?m)^Secret\.yaml\s*$'
    $GitIgnore | Should -Match '(?m)^\.env\s*$'

    $Tracked = @(& git -C $Script:RepoRoot ls-files -- '.env' 'Secret.yaml' 2>$null)
    $Tracked | Should -BeNullOrEmpty
  }

  It 'does not reintroduce PackageModule bootstrapping in Core' {
    $CoreFiles = Get-ChildItem -Path $Script:CoreRoot -Include '*.ps1', '*.psm1', '*.cs' -Recurse -File |
      Where-Object { $_.FullName -notmatch '\\Tests\\' }
    $Hits = @(Select-String -Path $CoreFiles.FullName -Pattern 'PackageModule' -SimpleMatch -ErrorAction SilentlyContinue)
    $Hits | Should -BeNullOrEmpty
  }

  It 'contains no large tracked binary installers in Tests directories' {
    $Forbidden = @(& git -C $Script:PluginsRoot ls-files -- 'Tests/*.exe' 'Tests/*.msi' 'Tests/*.msix' 'Tests/*.cab' 2>$null)
    $Forbidden | Should -BeNullOrEmpty
  }

  It 'keeps plugin declared dependencies acyclic' {
    $Manifests = Get-ChildItem -Path (Join-Path $Script:PluginsRoot 'Plugins') -Filter 'Plugin.psd1' -Recurse -File
    $Deps = @{}
    foreach ($Manifest in $Manifests) {
      $Data = Import-PowerShellDataFile -LiteralPath $Manifest.FullName
      $Id = $Data.Id ?? $Data.Name ?? $Manifest.Directory.Name
      $Deps[$Id] = @($Data.Dependencies)
    }

    $VisitState = @{}
    $Cycles = [Collections.Generic.List[string]]::new()
    $Visit = $null
    $Visit = {
      param ([string]$Node, [string[]]$Path)
      $VisitState[$Node] = 1
      foreach ($Next in $Deps[$Node]) {
        if (-not $Deps.ContainsKey($Next)) { continue }
        if ($VisitState[$Next] -eq 1) {
          $Cycles.Add(($Path + $Next) -join ' -> ')
        } elseif (-not $VisitState[$Next]) {
          & $Visit $Next ($Path + $Next)
        }
      }
      $VisitState[$Node] = 2
    }
    foreach ($Node in @($Deps.Keys | Sort-Object)) {
      if (-not $VisitState[$Node]) { & $Visit $Node @($Node) }
    }
    $Cycles | Should -BeNullOrEmpty
  }

  It 'bans undeclared static cross-plugin function calls' {
    $PluginsDir = Join-Path $Script:PluginsRoot 'Plugins'
    $Manifests = @(Get-ChildItem -Path $PluginsDir -Filter 'Plugin.psd1' -Recurse -File | Sort-Object FullName)
    $FuncOwners = @{}
    $Deps = @{}
    foreach ($Manifest in $Manifests) {
      $Data = Import-PowerShellDataFile -LiteralPath $Manifest.FullName
      $Id = $Data.Id ?? $Data.Name ?? $Manifest.Directory.Name
      $Deps[$Id] = @($Data.Dependencies)
      foreach ($File in (Get-ChildItem -Path $Manifest.Directory.FullName -Include '*.ps1', '*.psm1' -Recurse -File | Sort-Object FullName)) {
        if ($File.FullName -match '[\\/]Tests[\\/]') { continue }
        $Text = [IO.File]::ReadAllText($File.FullName)
        foreach ($Match in [regex]::Matches($Text, '(?m)^\s*function\s+([A-Za-z0-9_-]+)')) {
          $Fn = $Match.Groups[1].Value
          if (-not $FuncOwners.ContainsKey($Fn)) {
            $FuncOwners[$Fn] = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
          }
          $null = $FuncOwners[$Fn].Add($Id)
        }
      }
    }

    $Violations = [Collections.Generic.List[string]]::new()
    foreach ($Manifest in $Manifests) {
      $Data = Import-PowerShellDataFile -LiteralPath $Manifest.FullName
      $Id = $Data.Id ?? $Data.Name ?? $Manifest.Directory.Name
      $Allowed = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
      $null = $Allowed.Add($Id)
      $Queue = [Collections.Generic.Queue[string]]::new()
      foreach ($Dep in $Deps[$Id]) { if ($Allowed.Add($Dep)) { $Queue.Enqueue($Dep) } }
      while ($Queue.Count -gt 0) {
        $Current = $Queue.Dequeue()
        if ($Deps.ContainsKey($Current)) {
          foreach ($Dep in $Deps[$Current]) { if ($Allowed.Add($Dep)) { $Queue.Enqueue($Dep) } }
        }
      }

      foreach ($File in (Get-ChildItem -Path $Manifest.Directory.FullName -Include '*.ps1', '*.psm1' -Recurse -File | Sort-Object FullName)) {
        if ($File.FullName -match '[\\/]Tests[\\/]') { continue }
        $Tokens = $null
        $Errors = $null
        $Ast = [Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$Tokens, [ref]$Errors)
        foreach ($CmdAst in $Ast.FindAll({ param($Node) $Node -is [Management.Automation.Language.CommandAst] }, $true)) {
          $CmdName = $CmdAst.GetCommandName()
          if ($CmdName -and $FuncOwners.ContainsKey($CmdName)) {
            $Owners = $FuncOwners[$CmdName]
            $Satisfied = $false
            foreach ($Owner in $Owners) {
              if ($Allowed.Contains($Owner)) { $Satisfied = $true; break }
            }
            if (-not $Satisfied) {
              $Rel = $File.FullName.Substring($PluginsDir.Length + 1).Replace('\', '/')
              $OwnerList = ($Owners | Sort-Object) -join ','
              $Violations.Add("${Rel}:$($CmdAst.Extent.StartLineNumber) -> ${OwnerList}::${CmdName}")
            }
          }
        }
      }
    }
    $Violations | Should -BeNullOrEmpty
  }

  It 'bans DumplingsStorage in active tracked primary Tasks/*/Script.ps1' {
    $Tracked = @(& git -C $Script:RepoRoot ls-files -- 'Tasks/*/Script.ps1' 2>$null)
    if ($LASTEXITCODE -ne 0 -or $Tracked.Count -eq 0) {
      Set-ItResult -Skipped -Because 'Tracked Tasks/*/Script.ps1 are not present in this checkout'
      return
    }
    $Violations = [Collections.Generic.List[string]]::new()
    $Checked = 0
    foreach ($Rel in $Tracked) {
      $FullPath = Join-Path $Script:RepoRoot $Rel
      if (-not (Test-Path -LiteralPath $FullPath)) { continue }
      $Checked++
      $Text = [IO.File]::ReadAllText($FullPath)
      if ($Text -match '\bDumplingsStorage\b') {
        $Violations.Add($Rel)
      }
    }
    if ($Checked -eq 0) {
      Set-ItResult -Skipped -Because 'Tasks directory is omitted in this copy'
      return
    }
    $Violations | Should -BeNullOrEmpty
  }

  It 'bans Get-DumplingsTaskStatus in active tracked primary Tasks/*/Script.ps1' {
    $Tracked = @(& git -c core.quotepath=false -C $Script:RepoRoot ls-files -- 'Tasks/*/Script.ps1' 2>$null)
    if ($LASTEXITCODE -ne 0 -or $Tracked.Count -eq 0) {
      Set-ItResult -Skipped -Because 'Tracked Tasks/*/Script.ps1 are not present in this checkout'
      return
    }
    $Violations = [Collections.Generic.List[string]]::new()
    $Checked = 0
    foreach ($Rel in $Tracked) {
      $FullPath = Join-Path $Script:RepoRoot $Rel
      if (-not (Test-Path -LiteralPath $FullPath)) { continue }
      $Checked++
      $Text = [IO.File]::ReadAllText($FullPath)
      if ($Text -match '\bGet-DumplingsTaskStatus\b') {
        $Violations.Add($Rel)
      }
    }
    if ($Checked -eq 0) {
      Set-ItResult -Skipped -Because 'Tasks directory is omitted in this copy'
      return
    }
    $Violations | Should -BeNullOrEmpty
  }

  It 'requires every Lazy plugin with modules to declare valid Exports in Plugin.psd1' {
    $LayoutMod = Import-Module (Join-Path $Script:CoreRoot 'Libraries\PluginLayout.psm1') -Scope Local -PassThru -ErrorAction Stop
    $PluginsDir = Join-Path $Script:PluginsRoot 'Plugins'
    $Manifests = @(Get-ChildItem -Path $PluginsDir -Filter 'Plugin.psd1' -Recurse -File | Sort-Object FullName)
    $Violations = [Collections.Generic.List[string]]::new()
    $LazyCount = 0
    foreach ($Manifest in $Manifests) {
      try {
        $Desc = & $LayoutMod.ExportedCommands['Read-DumplingsPluginDescriptor'] -Path $Manifest.FullName
      } catch {
        $Violations.Add("$($Manifest.Directory.Name): $($_.Exception.Message)")
        continue
      }
      if (($Desc['Activation'] ?? 'Eager') -ceq 'Lazy' -and @($Desc.Modules).Count -gt 0) {
        $LazyCount++
        if (-not $Desc.Contains('Exports')) {
          $Violations.Add("$($Desc.Id): Activation='Lazy' with Modules requires declarative Exports in Plugin.psd1")
        }
      }
    }
    $LazyCount | Should -BeGreaterThan 0
    $Violations | Should -BeNullOrEmpty
  }

  It 'requires tracked primary Tasks/*/Script.ps1 to explicitly import Lazy plugins before calling their commands' {
    $Tracked = @(& git -c core.quotepath=false -C $Script:RepoRoot ls-files -- 'Tasks/*/Script.ps1' 2>$null)
    if ($LASTEXITCODE -ne 0 -or $Tracked.Count -eq 0) {
      Set-ItResult -Skipped -Because 'Tracked Tasks/*/Script.ps1 are not present in this checkout'
      return
    }
    $Present = @($Tracked | Where-Object { Test-Path -LiteralPath (Join-Path $Script:RepoRoot $_) })
    if ($Present.Count -eq 0) {
      Set-ItResult -Skipped -Because 'Tasks directory is omitted in this copy'
      return
    }
    $Validator = Join-Path $Script:RepoRoot 'Utilities\Testing\Test-TaskScriptLazyImports.ps1'
    $Violations = @(& $Validator -RepositoryRoot $Script:RepoRoot)
    $Violations | Should -BeNullOrEmpty
  }
}

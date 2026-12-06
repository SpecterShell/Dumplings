#Requires -Version 7.4
<#
.SYNOPSIS
  Executable repository governance guards converted from AGENTS.md prose rules.
.DESCRIPTION
  Verifies structural invariants that can be checked mechanically without agent prose:
  module-wide $ErrorActionPreference bans, cross-plugin relative import bans, GPL opt-in
  preset isolation, secret ignore rules, no PackageModule bootstrap, skill reachability,
  and documentation link hygiene.
#>

BeforeAll {
  $Script:RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
  $Script:CoreRoot = Join-Path $Script:RepoRoot 'Core'
  $Script:PluginsRoot = Join-Path $Script:RepoRoot 'Modules\Dumplings.Plugins'
  $Script:SkillsRoot = Join-Path $Script:RepoRoot '.agents\skills'
}

Describe 'Repository governance guards' -Tag Unit {
  It 'bans new top-level module-wide $ErrorActionPreference in Core and plugin modules' {
    # Legacy plugin modules recorded before governance enforcement; new modules must not add top-level $ErrorActionPreference.
    $LegacyAllowlist = [Collections.Generic.HashSet[string]]::new(
      [string[]]@(
        'Modules/Dumplings.Plugins/Plugins/Browser.WebDriver/Libraries/Browser/WebDriver.psm1',
        'Modules/Dumplings.Plugins/Plugins/Installer.Burn/Libraries/Installers/Burn.psm1',
        'Modules/Dumplings.Plugins/Plugins/Installer.MSIX/Libraries/Installers/MSIX.psm1',
        'Modules/Dumplings.Plugins/Plugins/Installer.NSIS/Libraries/Installers/NSISFormat.psm1',
        'Modules/Dumplings.Plugins/Plugins/Installer.QtInstallerFramework/Libraries/Installers/QtInstallerFramework.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Core/Libraries/Messaging/MessageQueue.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Core/Libraries/Messaging/Messaging.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Core/Libraries/Messaging/StatusReport.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Matrix/Libraries/Messaging/Matrix.psm1',
        'Modules/Dumplings.Plugins/Plugins/Messaging.Telegram/Libraries/Messaging/Telegram.psm1',
        'Modules/Dumplings.Plugins/Plugins/Network.SourceIdentity/Libraries/Networking/SourceIdentity.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Manifest/Libraries/WinGet/WinGetManifestSchema.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Manifest/Libraries/WinGet/WinGetManifestValidation.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Repository/Libraries/WinGet/WinGetGitHubRepo.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Repository/Libraries/WinGet/WinGetLocalRepo.psm1',
        'Modules/Dumplings.Plugins/Plugins/WinGet.Submission/Libraries/WinGet/WinGetSubmission.psm1',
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

  It 'bans cross-plugin relative ../ module imports inside Modules/Dumplings.Plugins/Plugins' {
    $Violations = [Collections.Generic.List[string]]::new()
    $Files = Get-ChildItem -Path (Join-Path $Script:PluginsRoot 'Plugins') -Include '*.ps1', '*.psm1', '*.psd1' -Recurse -File
    foreach ($File in $Files) {
      $Hits = Select-String -Path $File.FullName -Pattern '(?:Import-Module|using\s+module)\s+[''"]?\.\.[\\/]' -ErrorAction SilentlyContinue
      foreach ($Hit in @($Hits)) {
        $Violations.Add("$($File.FullName):$($Hit.LineNumber)")
      }
    }
    $Violations | Should -BeNullOrEmpty
  }

  It 'keeps GPL parser plugins strictly opt-in under Presets/gpl-parsers.yaml' {
    $GplOwners = @(
      'Installer.AdvancedInstaller',
      'Installer.Inno',
      'Installer.NSIS',
      'Installer.QtInstallerFramework',
      'Installer.SetupFactory'
    )
    $CorePreset = [IO.File]::ReadAllText((Join-Path $Script:RepoRoot 'Presets\core.yaml'))
    $ParsersPreset = [IO.File]::ReadAllText((Join-Path $Script:RepoRoot 'Presets\parsers.yaml'))
    $GplPreset = [IO.File]::ReadAllText((Join-Path $Script:RepoRoot 'Presets\gpl-parsers.yaml'))

    foreach ($Owner in $GplOwners) {
      $Pattern = "(?m)^\s*name:\s*$([regex]::Escape($Owner))\s*$"
      $CorePreset | Should -Not -Match $Pattern
      $ParsersPreset | Should -Not -Match $Pattern
      $GplPreset | Should -Match $Pattern
    }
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

  It 'has zero broken local links in root entrypoints and skills' {
    $HygieneScript = Join-Path $PSScriptRoot 'Test-DocumentationHygiene.ps1'
    $Result = & $HygieneScript -Path @(
      (Join-Path $Script:RepoRoot 'AGENTS.md'),
      (Join-Path $Script:RepoRoot 'README.md'),
      (Join-Path $Script:CoreRoot 'README.md'),
      (Join-Path $Script:PluginsRoot 'README.md'),
      $Script:SkillsRoot
    ) -SkipProseCheck -PassThru
    $BrokenLinks = @($Result.Issues | Where-Object { $_.Rule -eq 'BrokenLocalLink' })
    $BrokenLinks | Should -BeNullOrEmpty
  }

  It 'has zero unreferenced orphan Markdown files under .agents/skills' {
    $SkillDocs = @(Get-ChildItem -Path $Script:SkillsRoot -Filter '*.md' -Recurse -File)
    $AllText = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($Doc in $SkillDocs) {
      $AllText[$Doc.FullName] = [IO.File]::ReadAllText($Doc.FullName)
    }
    $Orphans = [Collections.Generic.List[string]]::new()
    foreach ($Doc in $SkillDocs) {
      if ($Doc.Name -ceq 'SKILL.md') { continue }
      $Found = $false
      foreach ($Entry in $AllText.GetEnumerator()) {
        if ($Entry.Key -ieq $Doc.FullName) { continue }
        if ($Entry.Value.Contains($Doc.Name)) { $Found = $true; break }
      }
      if (-not $Found) {
        $Orphans.Add($Doc.FullName.Substring($Script:RepoRoot.Length + 1).Replace('\', '/'))
      }
    }
    $Orphans | Should -BeNullOrEmpty
  }

  It 'contains no large tracked binary installers in Tests directories' {
    $Forbidden = @(& git -C $Script:PluginsRoot ls-files -- 'Tests/*.exe' 'Tests/*.msi' 'Tests/*.msix' 'Tests/*.cab' 2>$null)
    $Forbidden | Should -BeNullOrEmpty
  }
}

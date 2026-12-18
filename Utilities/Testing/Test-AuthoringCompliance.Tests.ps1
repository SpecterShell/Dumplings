#Requires -Version 7.6

Describe 'Test-AuthoringCompliance.ps1' -Tag Unit {
  BeforeAll {
    $Script:TestingDir = $PSScriptRoot
    $Script:ComplianceScript = Join-Path $Script:TestingDir 'Test-AuthoringCompliance.ps1'
    $Script:Utf8NoBom = [Text.UTF8Encoding]::new($false)

    function Write-CleanManifestSet {
      param ([string]$Dir)
      $null = New-Item -ItemType Directory -Path $Dir -Force
      [IO.File]::WriteAllText((Join-Path $Dir 'Contoso.App.yaml'), @(
          '# Created with YamlCreate.ps1 Dumplings Mod'
          '# yaml-language-server: $schema=https://aka.ms/winget-manifest.version.1.28.0.schema.json'
          ''
          'PackageIdentifier: Contoso.App'
          'PackageVersion: 1.2.3'
          'DefaultLocale: en-US'
          'ManifestType: version'
          'ManifestVersion: 1.28.0'
          ''
        ) -join "`r`n", $Script:Utf8NoBom)

      [IO.File]::WriteAllText((Join-Path $Dir 'Contoso.App.installer.yaml'), @(
          '# Created with YamlCreate.ps1 Dumplings Mod'
          '# yaml-language-server: $schema=https://aka.ms/winget-manifest.installer.1.28.0.schema.json'
          ''
          'InstallerType: zip'
          'NestedInstallerType: portable'
          'NestedInstallerFiles:'
          '- RelativeFilePath: bin\contoso.exe'
          'Commands:'
          '- contoso'
          'Installers:'
          '- Architecture: x86'
          '  InstallerUrl: https://example.test/contoso-x86.zip'
          '  InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
          '- Architecture: x64'
          '  InstallerUrl: https://example.test/contoso-x64.zip'
          '  InstallerSha256: BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB'
          'ManifestType: installer'
          'ManifestVersion: 1.28.0'
          ''
        ) -join "`r`n", $Script:Utf8NoBom)

      [IO.File]::WriteAllText((Join-Path $Dir 'Contoso.App.locale.en-US.yaml'), @(
          '# Created with YamlCreate.ps1 Dumplings Mod'
          '# yaml-language-server: $schema=https://aka.ms/winget-manifest.defaultLocale.1.28.0.schema.json'
          ''
          'PackageIdentifier: Contoso.App'
          'PackageVersion: 1.2.3'
          'PackageLocale: en-US'
          'Publisher: Contoso'
          'PackageName: Contoso App'
          'License: MIT'
          'LicenseUrl: https://github.com/contoso/app/blob/HEAD/LICENSE'
          'ShortDescription: Clean test application.'
          'Tags:'
          '- agent'
          '- ai'
          'Documentations:'
          '- DocumentLabel: Documentation'
          '  DocumentUrl: https://github.com/contoso/app/blob/HEAD/docs/guide.md'
          'ReleaseNotes: Added new feature.'
          'ReleaseNotesUrl: https://github.com/contoso/app/releases/tag/v1.2.3'
          'ManifestType: defaultLocale'
          'ManifestVersion: 1.28.0'
          ''
        ) -join "`r`n", $Script:Utf8NoBom)

      [IO.File]::WriteAllText((Join-Path $Dir 'Contoso.App.locale.zh-CN.yaml'), @(
          '# Created with YamlCreate.ps1 Dumplings Mod'
          '# yaml-language-server: $schema=https://aka.ms/winget-manifest.locale.1.28.0.schema.json'
          ''
          'PackageIdentifier: Contoso.App'
          'PackageVersion: 1.2.3'
          'PackageLocale: zh-CN'
          'ShortDescription: 干净的测试应用。'
          'Tags:'
          '- SSH配置'
          '- 人工智能'
          '- 智能体'
          'Documentations:'
          '- DocumentLabel: 文档'
          '  DocumentUrl: https://github.com/contoso/app/blob/HEAD/docs/guide.md'
          'ManifestType: locale'
          'ManifestVersion: 1.28.0'
          ''
        ) -join "`r`n", $Script:Utf8NoBom)
    }

    function Write-CleanTask {
      param ([string]$Dir)
      $null = New-Item -ItemType Directory -Path $Dir -Force
      [IO.File]::WriteAllText((Join-Path $Dir 'Config.yaml'), @(
          'Source:'
          '  Provider: github-release'
          '  Options:'
          '    Repository: contoso/app'
          ''
        ) -join "`r`n", $Script:Utf8NoBom)

      [IO.File]::WriteAllText((Join-Path $Dir 'Script.ps1'), @(
          'param($Context)'
          ''
          '$Release = Invoke-DumplingsTaskSource'
          ''
          '# Version'
          '$Context.CurrentState.Version = $Release.tag_name -replace ''^v'''
          ''
          '# Installer'
          '$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith(''.zip'') -and $_.name -match ''windows'' -and $_.name.Contains(''x64'') } -Label ''x64 zip'''
          '$Context.CurrentState.Installer += [ordered]@{'
          '  Architecture        = ''x64'''
          '  InstallerType       = ''zip'''
          '  NestedInstallerType = ''portable'''
          '  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri'
          '}'
          ''
          '$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState'
          'if ($Update.NeedsMetadata) {'
          '  try {'
          '    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()'
          '    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {'
          '      $Update.CandidateState.Locale += [ordered]@{'
          '        Locale = ''en-US'''
          '        Key    = ''ReleaseNotes'''
          '        Value  = $Release.body | Convert-MarkdownToHtml | Get-TextContent | Format-Text'
          '      }'
          '    } else {'
          '      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"'
          '    }'
          '    $Update.CandidateState.Locale += [ordered]@{'
          '      Locale = ''en-US'''
          '      Key    = ''ReleaseNotesUrl'''
          '      Value  = $Release.html_url'
          '    }'
          '  } catch {'
          '    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_'
          '  }'
          '}'
          'Complete-DumplingsTaskUpdate -Context $Context -Update $Update'
          ''
        ) -join "`r`n", $Script:Utf8NoBom)
    }
  }

  BeforeEach {
    $Script:WorkDir = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))).FullName
  }

  It 'passes a compliant manifest set and task script together' {
    $ManifestDir = Join-Path $Script:WorkDir 'manifest'
    $TaskDir = Join-Path $Script:WorkDir 'task'
    Write-CleanManifestSet -Dir $ManifestDir
    Write-CleanTask -Dir $TaskDir

    $Result = & $Script:ComplianceScript -ManifestPath $ManifestDir -TaskPath $TaskDir -PassThru
    $LASTEXITCODE | Should -Be 0
    $Result.Passed | Should -BeTrue
    $Result.IssueCount | Should -Be 0
  }

  It 'catches zh-CN license, tag, URL, documentation, and secondary ReleaseNotesUrl violations' {
    $ManifestDir = Join-Path $Script:WorkDir 'bad-locale'
    Write-CleanManifestSet -Dir $ManifestDir

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.App.locale.en-US.yaml'), @(
        'PackageIdentifier: Contoso.App'
        'PackageVersion: 1.2.3'
        'PackageLocale: en-US'
        'Publisher: Contoso'
        'PackageName: Contoso App'
        'License: Proprietary'
        'LicenseUrl: https://github.com/contoso/app/blob/main/LICENSE'
        'CopyrightUrl: https://github.com/contoso/app/blob/main/LICENSE'
        'ShortDescription: Bad locale test.'
        'Tags:'
        '- generative-ai'
        'ReleaseNotes: "Full Changelog: https://github.com/contoso/app/compare/v1.2.2...v1.2.3"'
        'ReleaseNotesUrl: https://github.com/contoso/app/releases/tag/v1.2.3'
        'InstallationNotes: Do not author this.'
        'ManifestType: defaultLocale'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.App.locale.zh-CN.yaml'), @(
        'PackageIdentifier: Contoso.App'
        'PackageVersion: 1.2.3'
        'PackageLocale: zh-CN'
        'ShortDescription: 坏测试。'
        'Tags:'
        '- ai'
        '- ssh-配置'
        'Documentations:'
        '- DocumentLabel: 官方文档'
        '  DocumentUrl: https://github.com/contoso/app/blob/master/README.md'
        'ReleaseNotesUrl: https://github.com/contoso/app/releases/tag/v1.2.3'
        'ManifestType: locale'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    $Result = & $Script:ComplianceScript -ManifestPath $ManifestDir -PassThru
    $LASTEXITCODE | Should -Be 1
    $Rules = @($Result.Issues.Rule | Sort-Object -Unique)
    $Rules | Should -Contain 'GitHubNonHeadUrl'
    $Rules | Should -Contain 'ForbiddenInstallationNotes'
    $Rules | Should -Contain 'ForbiddenGenericAiTag'
    $Rules | Should -Contain 'BareFullChangelogReleaseNotes'
    $Rules | Should -Contain 'ZhCnLicenseTranslationMissing'
    $Rules | Should -Contain 'ZhCnForbiddenTag'
    $Rules | Should -Contain 'ZhCnCompoundTagSeparator'
    $Rules | Should -Contain 'ZhCnDocumentLabelOfficial'
    $Rules | Should -Contain 'DocumentationInvalidTarget'
    $Rules | Should -Contain 'SecondaryLocaleReleaseNotesUrlWithoutNotes'
  }

  It 'catches CopyrightUrl duplicating open-source LicenseUrl' {
    $ManifestDir = Join-Path $Script:WorkDir 'dup-copyurl'
    Write-CleanManifestSet -Dir $ManifestDir
    $EnPath = Join-Path $ManifestDir 'Contoso.App.locale.en-US.yaml'
    $Text = [IO.File]::ReadAllText($EnPath) -replace 'LicenseUrl: (.+)', "LicenseUrl: `$1`r`nCopyrightUrl: `$1"
    [IO.File]::WriteAllText($EnPath, $Text, $Script:Utf8NoBom)

    $Result = & $Script:ComplianceScript -ManifestPath $ManifestDir -PassThru
    $LASTEXITCODE | Should -Be 1
    $Result.Issues.Rule | Should -Contain 'CopyrightUrlDuplicatesOpenSourceLicense'
  }

  It 'catches installer ordering, unlifted fields/switches, forward slashes, static alias, and redundant ARP fields' {
    $ManifestDir = Join-Path $Script:WorkDir 'bad-installer'
    Write-CleanManifestSet -Dir $ManifestDir

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.App.installer.yaml'), @(
        'PackageIdentifier: Contoso.App'
        'PackageVersion: 1.2.3'
        'Installers:'
        '- Architecture: x64'
        '  InstallerType: zip'
        '  NestedInstallerType: portable'
        '  Scope: machine'
        '  ProductCode: "{11111111-1111-1111-1111-111111111111}"'
        '  InstallerSwitches:'
        '    Upgrade: --updated'
        '    Custom: /ALLUSERS'
        '  NestedInstallerFiles:'
        '  - RelativeFilePath: bin/contoso.exe'
        '    PortableCommandAlias: contoso'
        '  AppsAndFeaturesEntries:'
        '  - ProductCode: "{11111111-1111-1111-1111-111111111111}"'
        '    DisplayVersion: 1.2.3'
        '  InstallerUrl: https://example.test/x64.zip'
        '  InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
        '- Architecture: x86'
        '  InstallerType: zip'
        '  NestedInstallerType: portable'
        '  Scope: user'
        '  ProductCode: "{22222222-2222-2222-2222-222222222222}"'
        '  InstallerSwitches:'
        '    Upgrade: --updated'
        '    Custom: /CURRENTUSER'
        '  NestedInstallerFiles:'
        '  - RelativeFilePath: bin/contoso.exe'
        '    PortableCommandAlias: contoso'
        '  InstallerUrl: https://example.test/x86.zip'
        '  InstallerSha256: BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB'
        'ManifestType: installer'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    $Result = & $Script:ComplianceScript -ManifestPath $ManifestDir -PassThru
    $LASTEXITCODE | Should -Be 1
    $Rules = @($Result.Issues.Rule | Sort-Object -Unique)
    $Rules | Should -Contain 'InstallerOrdering'
    $Rules | Should -Contain 'UnliftedSharedInstallerField'
    $Rules | Should -Contain 'UnliftedSharedInstallerSwitch'
    $Rules | Should -Contain 'RelativeFilePathForwardSlash'
    $Rules | Should -Contain 'StaticPortableCommandAlias'
    $Rules | Should -Contain 'RedundantAppsAndFeaturesProductCode'
    $Rules | Should -Contain 'RedundantAppsAndFeaturesDisplayVersion'
  }

  It 'catches task-script AST anti-patterns and cross-file locale mismatches' {
    $ManifestDir = Join-Path $Script:WorkDir 'manifest'
    $TaskDir = Join-Path $Script:WorkDir 'bad-task'
    Write-CleanManifestSet -Dir $ManifestDir
    Write-CleanTask -Dir $TaskDir

    [IO.File]::WriteAllText((Join-Path $TaskDir 'Script.ps1'), @(
        'param($Context)'
        '$Release = Invoke-DumplingsTaskSource'
        '$Yml = Invoke-RestMethod ''https://example.test/latest.yml'''
        '$Context.CurrentState.Version = ''1.2.3'''
        '$Asset = Select-DumplingsAsset -Assets $Release.assets `'
        '  -Predicate { $_.name.EndsWith(''-amd64.exe'') -and $_.name -match ''windows'' } -Label ''x64'''
        '$Context.CurrentState.Installer += [ordered]@{'
        '  Architecture = ''x64'''
        '  Scope        = ''user'''
        '  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri'
        '}'
        '$Context.CurrentState.Installer += [ordered]@{'
        '  Architecture  = ''x64'''
        '  InstallerType = ''zip'''
        '  Scope         = ''machine'''
        '  InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri'
        '}'
        '$Base = [IO.Path]::GetFileNameWithoutExtension($Asset.name)'
        '$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState'
        'if ($Update.NeedsMetadata) {'
        '  $Update.CandidateState.RealVersion = (Get-InnoInfo -Path $File).AppVersion'
        '  $MsiInfo = Get-MsiInstallerInfo -Path $MsiFile'
        '  $Update.CandidateState.RealVersion = $MsiInfo.DisplayVersion'
        '  if (Test-HasMeaningfulReleaseBody -Body $Release.body) {'
        '    $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml'
        '    $Headers = $ReleaseNotesDocument.SelectNodes(''//h2'')'
        '    foreach ($N in $ReleaseNotesDocument.ChildNodes) { $N }'
        '    $Update.CandidateState.Locale += [ordered]@{'
        '      Key   = ''ReleaseNotes'''
        '      Value = ''notes'''
        '    }'
        '  }'
        '  $Update.CandidateState.Locale += [ordered]@{'
        '    Locale = ''fr-FR'''
        '    Key    = ''ReleaseNotesUrl'''
        '    Value  = $Release.html_url'
        '  }'
        '}'
        'Complete-DumplingsTaskUpdate -Context $Context -Update $Update'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    $Result = & $Script:ComplianceScript -ManifestPath $ManifestDir -TaskPath $TaskDir -PassThru
    $LASTEXITCODE | Should -Be 1
    $Rules = @($Result.Issues.Rule | Sort-Object -Unique)
    $Rules | Should -Contain 'HardcodedTaskVersion'
    $Rules | Should -Contain 'LatestYmlInGitHubReleaseTask'
    $Rules | Should -Contain 'MultilineSelectDumplingsAsset'
    $Rules | Should -Contain 'RedundantWindowsPredicate'
    $Rules | Should -Contain 'CombinedAssetSuffixPredicate'
    $Rules | Should -Contain 'InstallerEntryMissingType'
    $Rules | Should -Contain 'InstallerEntryMissingNestedType'
    $Rules | Should -Contain 'ScopeOnSharedInstallerUrl'
    $Rules | Should -Contain 'DotNetIoPathUsage'
    $Rules | Should -Contain 'AggregateParserOnlyForVersion'
    $Rules | Should -Contain 'MissingReleaseBodyElseWarning'
    $Rules | Should -Contain 'SelectNodesHeadingQuery'
    $Rules | Should -Contain 'ForeachOverHtmlDocument'
    $Rules | Should -Contain 'LocaleEntryMissingLocale'
    $Rules | Should -Contain 'TaskLocaleMissingInManifest'
  }
}

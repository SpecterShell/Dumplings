#Requires -Version 7.6

Describe 'Invoke-AuthoringGate.ps1' -Tag Unit {
  BeforeAll {
    $Script:TestingDir = $PSScriptRoot
    $Script:GateScript = Join-Path $Script:TestingDir 'Invoke-AuthoringGate.ps1'
    $Script:PssaSettings = Join-Path $Script:TestingDir 'PSScriptAnalyzerSettings.psd1'
    $Script:Utf8NoBom = [Text.UTF8Encoding]::new($false)
  }

  BeforeEach {
    $Script:WorkDir = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))).FullName
  }

  It 'passes end-to-end on a valid schema 1.28.0 manifest set and clean task script (with -SkipDryRun)' {
    $ManifestDir = Join-Path $Script:WorkDir 'manifests\c\Contoso\GateTest\1.0.0'
    $TaskDir = Join-Path $Script:WorkDir 'task'
    $null = New-Item -ItemType Directory -Path $ManifestDir -Force
    $null = New-Item -ItemType Directory -Path $TaskDir -Force

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.GateTest.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.version.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.GateTest'
        'PackageVersion: 1.0.0'
        'DefaultLocale: en-US'
        'ManifestType: version'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.GateTest.installer.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.installer.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.GateTest'
        'PackageVersion: 1.0.0'
        'InstallerType: zip'
        'NestedInstallerType: portable'
        'NestedInstallerFiles:'
        '- RelativeFilePath: gatetest.exe'
        'Commands:'
        '- gatetest'
        'Installers:'
        '- Architecture: x64'
        '  InstallerUrl: https://example.test/gatetest-1.0.0-x64.zip'
        '  InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
        'ManifestType: installer'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.GateTest.locale.en-US.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.defaultLocale.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.GateTest'
        'PackageVersion: 1.0.0'
        'PackageLocale: en-US'
        'Publisher: Contoso'
        'PackageName: GateTest'
        'License: MIT'
        'LicenseUrl: https://github.com/contoso/gatetest/blob/HEAD/LICENSE'
        'ShortDescription: Authoring gate smoke test.'
        'Tags:'
        '- ai'
        'ReleaseNotesUrl: https://github.com/contoso/gatetest/releases/tag/v1.0.0'
        'ManifestType: defaultLocale'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.GateTest.locale.zh-CN.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.locale.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.GateTest'
        'PackageVersion: 1.0.0'
        'PackageLocale: zh-CN'
        'ShortDescription: 门禁冒烟测试。'
        'Tags:'
        '- 人工智能'
        'ManifestType: locale'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $TaskDir 'Config.yaml'), @(
        'Source:'
        '  Provider: github-release'
        '  Options:'
        '    Repository: contoso/gatetest'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $TaskDir 'Script.ps1'), @(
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

    $Verdict = & $Script:GateScript -ManifestPath $ManifestDir -TaskPath $TaskDir -SkipDryRun -PassThru
    $LASTEXITCODE | Should -Be 0
    $Verdict.Passed | Should -BeTrue
    ($Verdict.Steps | Where-Object Name -EQ 'ManifestValidation').Status | Should -Be 'Passed'
    ($Verdict.Steps | Where-Object Name -EQ 'AuthoringCompliance').Status | Should -Be 'Passed'
    ($Verdict.Steps | Where-Object Name -EQ 'ScriptAnalyzer').Status | Should -Be 'Passed'
  }

  It 'fails with structured JSON when compliance fails even if schema validation passes' {
    $ManifestDir = Join-Path $Script:WorkDir 'manifests\c\Contoso\BadGate\1.0.0'
    $null = New-Item -ItemType Directory -Path $ManifestDir -Force

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.BadGate.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.version.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.BadGate'
        'PackageVersion: 1.0.0'
        'DefaultLocale: en-US'
        'ManifestType: version'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.BadGate.installer.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.installer.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.BadGate'
        'PackageVersion: 1.0.0'
        'InstallerType: nullsoft'
        'Installers:'
        '- Architecture: x64'
        '  InstallerUrl: https://example.test/setup.exe'
        '  InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
        'ManifestType: installer'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.BadGate.locale.en-US.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.defaultLocale.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.BadGate'
        'PackageVersion: 1.0.0'
        'PackageLocale: en-US'
        'Publisher: Contoso'
        'PackageName: BadGate'
        'License: Proprietary'
        'LicenseUrl: https://github.com/contoso/badgate/blob/main/LICENSE'
        'ShortDescription: Schema valid but non-compliant.'
        'ManifestType: defaultLocale'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    [IO.File]::WriteAllText((Join-Path $ManifestDir 'Contoso.BadGate.locale.zh-CN.yaml'), @(
        '# Created with YamlCreate.ps1 Dumplings Mod'
        '# yaml-language-server: $schema=https://aka.ms/winget-manifest.locale.1.28.0.schema.json'
        ''
        'PackageIdentifier: Contoso.BadGate'
        'PackageVersion: 1.0.0'
        'PackageLocale: zh-CN'
        'ShortDescription: 测试。'
        'Tags:'
        '- ai'
        'ManifestType: locale'
        'ManifestVersion: 1.28.0'
        ''
      ) -join "`r`n", $Script:Utf8NoBom)

    $JsonText = & $Script:GateScript -ManifestPath $ManifestDir -AsJson
    $LASTEXITCODE | Should -Be 1
    $Parsed = $JsonText | ConvertFrom-Json
    $Parsed.Passed | Should -BeFalse
    ($Parsed.Steps | Where-Object Name -EQ 'ManifestValidation').Status | Should -Be 'Passed'
    ($Parsed.Steps | Where-Object Name -EQ 'AuthoringCompliance').Status | Should -Be 'Failed'
    $Rules = @(($Parsed.Steps | Where-Object Name -EQ 'AuthoringCompliance').Details | ForEach-Object Rule)
    $Rules | Should -Contain 'GitHubNonHeadUrl'
    $Rules | Should -Contain 'ZhCnLicenseTranslationMissing'
    $Rules | Should -Contain 'ZhCnForbiddenTag'
  }

  It 'passes PSScriptAnalyzer cleanly on Invoke-AuthoringGate.ps1' {
    $Findings = @(Invoke-ScriptAnalyzer -Path $Script:GateScript -Settings $Script:PssaSettings -ErrorAction Stop)
    $Findings | Should -BeNullOrEmpty
  }
}

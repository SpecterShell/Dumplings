#Requires -Version 7.4

Describe 'Utilities/Testing validation tooling' {
  BeforeAll {
    $TestingDir = $PSScriptRoot
    $RepoRoot = [IO.Path]::GetFullPath((Join-Path $TestingDir '../..'))
    $HygieneScript = Join-Path $TestingDir 'Test-DocumentationHygiene.ps1'
    $PssaSettings = Join-Path $TestingDir 'PSScriptAnalyzerSettings.psd1'
    $Utf8NoBom = [Text.UTF8Encoding]::new($false)
    $Utf8WithBom = [Text.UTF8Encoding]::new($true)
  }

  BeforeEach {
    $WorkDir = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))).FullName
  }

  It 'passes clean Markdown with valid local links, external links, anchors, and code blocks' {
    [IO.File]::WriteAllText((Join-Path $WorkDir 'target.md'), "# Target`r`n", $Utf8NoBom)
    $CleanPath = Join-Path $WorkDir 'clean.md'
    $Clean = @(
      '# Title'
      ''
      'See [target](target.md#section), [external](https://example.test), and [anchor](#title).'
      'Inline code `[broken](missing.md) seamlessly` is ignored.'
      ''
      '```markdown'
      '[inside-fence](does-not-exist.md) seamlessly delve into'
      '```'
      ''
    ) -join "`r`n"
    [IO.File]::WriteAllText($CleanPath, $Clean, $Utf8NoBom)

    $Result = & $HygieneScript -Path $WorkDir -PassThru
    $LASTEXITCODE | Should -Be 0
    $Result.Passed | Should -BeTrue
    $Result.CheckedFiles | Should -Be 2
    $Result.IssueCount | Should -Be 0
  }

  It 'detects BOM, bare LF, missing final newline, trailing whitespace, unbalanced fences, broken links, and prose clichés' {
    $BomPath = Join-Path $WorkDir 'bom.md'
    [IO.File]::WriteAllText($BomPath, "# BOM`r`n", $Utf8WithBom)

    $BadPath = Join-Path $WorkDir 'bad.md'
    $Bad = "# Heading   `nSee [missing](no-such-file.md).`nThis will seamlessly delve into details.`n``````powershell`nWrite-Output 1"
    [IO.File]::WriteAllText($BadPath, $Bad, $Utf8NoBom)

    $Result = & $HygieneScript -Path $WorkDir -PassThru
    $LASTEXITCODE | Should -Be 1
    $Result.Passed | Should -BeFalse
    $Rules = @($Result.Issues | ForEach-Object Rule | Sort-Object -Unique)
    $Rules | Should -Contain 'EncodingBom'
    $Rules | Should -Contain 'BareLf'
    $Rules | Should -Contain 'MissingFinalNewline'
    $Rules | Should -Contain 'TrailingWhitespace'
    $Rules | Should -Contain 'BrokenLocalLink'
    $Rules | Should -Contain 'ProseHygiene'
    $Rules | Should -Contain 'UnbalancedCodeFence'
  }

  It 'honors -SkipProseCheck when scanning prose clichés' {
    $ProsePath = Join-Path $WorkDir 'prose.md'
    [IO.File]::WriteAllText($ProsePath, "# Notes`r`n`r`nThis seamlessly integrates.`r`n", $Utf8NoBom)

    $WithCheck = & $HygieneScript -Path $ProsePath -PassThru
    $LASTEXITCODE | Should -Be 1
    $WithCheck.Issues.Rule | Should -Contain 'ProseHygiene'

    $Skipped = & $HygieneScript -Path $ProsePath -SkipProseCheck -PassThru
    $LASTEXITCODE | Should -Be 0
    $Skipped.Passed | Should -BeTrue
    $Skipped.IssueCount | Should -Be 0
  }

  It 'passes live repository README.md and Core/README.md through Test-DocumentationHygiene.ps1' {
    $Result = & $HygieneScript -Path (Join-Path $RepoRoot 'README.md'), (Join-Path $RepoRoot 'Core/README.md') -PassThru
    $LASTEXITCODE | Should -Be 0
    $Result.Passed | Should -BeTrue
    $Result.CheckedFiles | Should -Be 2
  }

  It 'provides a valid PSScriptAnalyzerSettings.psd1 that produces zero findings on Test-DocumentationHygiene.ps1 and Core/Libraries/AssemblyCache.psm1' {
    $Parsed = Import-PowerShellDataFile -LiteralPath $PssaSettings -ErrorAction Stop
    $Parsed.Severity | Should -Contain 'Error'
    $Parsed.ExcludeRules | Should -Contain 'PSUseBOMForUnicodeEncodedFile'

    $Findings = @(
      Invoke-ScriptAnalyzer -Path $HygieneScript -Settings $PssaSettings -ErrorAction Stop
      Invoke-ScriptAnalyzer -Path (Join-Path $RepoRoot 'Core/Libraries/AssemblyCache.psm1') -Settings $PssaSettings -ErrorAction Stop
    )
    $Findings | Should -BeNullOrEmpty
  }
}

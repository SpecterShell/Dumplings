#Requires -Version 7.6
<#
.SYNOPSIS
  Mechanical authoring compliance linter for WinGet manifests and Dumplings task scripts.
.DESCRIPTION
  Converts high-drift prose rules from .agents/skills/ into fast, deterministic checks over
  multi-file WinGet manifests (YAML) and Dumplings task scripts (PowerShell AST).
  Returns exit code 0 when all checks pass and exit code 1 when any compliance issue is found.
.PARAMETER ManifestPath
  Path to a leaf WinGet package-version manifest directory containing *.yaml files.
.PARAMETER TaskPath
  Path to a Dumplings task directory (containing Script.ps1 and optional Config.yaml) or directly to a Script.ps1 file.
.PARAMETER PassThru
  Return a structured summary object containing Passed, ManifestPath, TaskPath, IssueCount, and Issues.
.PARAMETER AsJson
  Output the structured summary as JSON.
.EXAMPLE
  .\Utilities\Testing\Test-AuthoringCompliance.ps1 -ManifestPath C:\winget-pkgs\manifests\c\Contoso\App\1.0.0 -TaskPath .\Tasks\Contoso.App
#>
[CmdletBinding()]
param (
  [string]$ManifestPath,
  [string]$TaskPath,
  [switch]$PassThru,
  [switch]$AsJson
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ManifestPath) -and [string]::IsNullOrWhiteSpace($TaskPath)) {
  throw 'Specify at least one of -ManifestPath or -TaskPath.'
}

$Issues = [System.Collections.Generic.List[object]]::new()

function Add-ComplianceIssue {
  param (
    [string]$Scope,
    [string]$File,
    [int]$Line,
    [string]$Rule,
    [string]$Message
  )
  $Issues.Add([pscustomobject]@{
      Scope   = $Scope
      File    = $File
      Line    = $Line
      Rule    = $Rule
      Message = $Message
    })
}

function Test-DeepEqual {
  param ($Left, $Right)

  if ($null -eq $Left -or $null -eq $Right) {
    return ($null -eq $Left -and $null -eq $Right)
  }
  if ($Left -is [System.Collections.IDictionary] -and $Right -is [System.Collections.IDictionary]) {
    if ($Left.Count -ne $Right.Count) { return $false }
    foreach ($Key in $Left.Keys) {
      if (-not $Right.Contains($Key)) { return $false }
      if (-not (Test-DeepEqual -Left $Left[$Key] -Right $Right[$Key])) { return $false }
    }
    return $true
  }
  if (($Left -is [System.Collections.IEnumerable] -and $Left -isnot [string]) -and
    ($Right -is [System.Collections.IEnumerable] -and $Right -isnot [string])) {
    $L = @($Left)
    $R = @($Right)
    if ($L.Count -ne $R.Count) { return $false }
    for ($i = 0; $i -lt $L.Count; $i++) {
      if (-not (Test-DeepEqual -Left $L[$i] -Right $R[$i])) { return $false }
    }
    return $true
  }
  if ($Left -is [string] -and $Right -is [string]) {
    return [string]::Equals($Left, $Right, [System.StringComparison]::Ordinal)
  }
  if ($Left.GetType() -eq $Right.GetType()) {
    return $Left.Equals($Right)
  }
  return ([string]$Left -ceq [string]$Right)
}

function Get-FieldLineNumber {
  param (
    [string[]]$Lines,
    [string]$Pattern
  )
  for ($i = 0; $i -lt $Lines.Count; $i++) {
    if ($Lines[$i] -match $Pattern) { return ($i + 1) }
  }
  return 1
}

function Test-GitHubNonHeadUrl {
  param ([string]$Url)
  if ([string]::IsNullOrWhiteSpace($Url)) { return $false }
  if ($Url -match '^https?://github\.com/[^/]+/[^/]+/(?:blob|tree|raw)/([^/]+)/') {
    return ($Matches[1] -cne 'HEAD')
  }
  if ($Url -match '^https?://raw\.githubusercontent\.com/[^/]+/[^/]+/([^/]+)/') {
    return ($Matches[1] -cne 'HEAD')
  }
  return $false
}

function Get-ArchitectureRank {
  param ([string]$Architecture)
  switch (([string]$Architecture).ToLowerInvariant()) {
    'x86' { return 0 }
    'x64' { return 1 }
    'arm' { return 2 }
    'arm64' { return 3 }
    'neutral' { return 4 }
    default { return 99 }
  }
}

function Get-ScopeRank {
  param ([string]$Scope)
  switch (([string]$Scope).ToLowerInvariant()) {
    'user' { return 0 }
    'machine' { return 1 }
    '' { return 2 }
    default { return 99 }
  }
}

function Test-StringHashtableKey {
  param (
    [System.Management.Automation.Language.HashtableAst]$Hashtable,
    [string]$KeyName
  )
  foreach ($Pair in $Hashtable.KeyValuePairs) {
    $KeyAst = $Pair.Item1
    $Name = if ($KeyAst -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
      $KeyAst.Value
    } else {
      $KeyAst.Extent.Text.Trim("'", '"')
    }
    if ($Name -ieq $KeyName) { return $Pair.Item2 }
  }
  return $null
}

function Get-LiteralStringValue {
  param ([System.Management.Automation.Language.Ast]$Node)
  if ($Node -is [System.Management.Automation.Language.PipelineAst] -and $Node.PipelineElements.Count -eq 1) {
    $Node = $Node.PipelineElements[0]
  }
  if ($Node -is [System.Management.Automation.Language.CommandExpressionAst]) {
    $Node = $Node.Expression
  }
  if ($Node -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
    return $Node.Value
  }
  return $null
}

$ManifestLocales = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$ManifestDefaultLocale = $null
$ManifestLocaleHasReleaseNotesUrl = @{}
$ManifestLocaleHasReleaseNotes = @{}
$ResolvedManifestPath = $null
$ResolvedTaskScriptPath = $null
$ResolvedTaskDir = $null

# ---------------------------------------------------------------------------
# 1. Manifest compliance checks
# ---------------------------------------------------------------------------
if (-not [string]::IsNullOrWhiteSpace($ManifestPath)) {
  $ResolvedManifestPath = [IO.Path]::GetFullPath($ManifestPath)
  if (-not (Test-Path -LiteralPath $ResolvedManifestPath -PathType Container)) {
    throw "Manifest directory not found: '$ResolvedManifestPath'."
  }

  Import-Module -Name powershell-yaml -ErrorAction Stop

  $YamlFiles = @(Get-ChildItem -LiteralPath $ResolvedManifestPath -File | Where-Object { $_.Extension -in @('.yaml', '.yml') } | Sort-Object Name)
  if ($YamlFiles.Count -eq 0) {
    Add-ComplianceIssue -Scope 'Manifest' -File $ResolvedManifestPath -Line 1 -Rule 'MissingManifestFiles' -Message 'No YAML manifest files found in directory.'
  }

  $ParsedDocs = [System.Collections.Generic.List[object]]::new()
  foreach ($File in $YamlFiles) {
    $RawText = [IO.File]::ReadAllText($File.FullName)
    $Lines = $RawText.Replace("`r`n", "`n").Split("`n")
    try {
      $Data = ConvertFrom-Yaml -Yaml $RawText -Ordered
    } catch {
      Add-ComplianceIssue -Scope 'Manifest' -File $File.FullName -Line 1 -Rule 'YamlParseError' -Message "Failed to parse YAML: $($_.Exception.Message)"
      continue
    }
    if ($Data -isnot [System.Collections.IDictionary]) {
      Add-ComplianceIssue -Scope 'Manifest' -File $File.FullName -Line 1 -Rule 'YamlParseError' -Message 'YAML root must be a mapping.'
      continue
    }
    $ParsedDocs.Add([pscustomobject]@{
        File         = $File.FullName
        Name         = $File.Name
        Lines        = $Lines
        Data         = $Data
        ManifestType = ([string]$Data['ManifestType']).ToLowerInvariant()
      })
  }

  $VersionDoc = $ParsedDocs | Where-Object { $_.ManifestType -ceq 'version' } | Select-Object -First 1
  $InstallerDoc = $ParsedDocs | Where-Object { $_.ManifestType -ceq 'installer' } | Select-Object -First 1
  $DefaultLocaleDoc = $ParsedDocs | Where-Object { $_.ManifestType -ceq 'defaultlocale' } | Select-Object -First 1
  $LocaleDocs = @($ParsedDocs | Where-Object { $_.ManifestType -in @('defaultlocale', 'locale') })

  $PackageVersion = if ($VersionDoc) { [string]$VersionDoc.Data['PackageVersion'] } elseif ($InstallerDoc) { [string]$InstallerDoc.Data['PackageVersion'] } else { '' }
  $DefaultLicense = if ($DefaultLocaleDoc) { [string]$DefaultLocaleDoc.Data['License'] } else { '' }
  if ($DefaultLocaleDoc) {
    $ManifestDefaultLocale = [string]$DefaultLocaleDoc.Data['PackageLocale']
  }

  # 1a. Locale checks (defaultLocale + additional locales)
  $NonOpenSourceLicenses = @('proprietary', 'freeware', '专有软件', '免费软件')
  $ZhForbiddenTags = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@('ai', 'generative-ai', '生成式AI', 'ai-agent', 'ai-coding-agent'),
    [StringComparer]::OrdinalIgnoreCase
  )

  foreach ($Doc in $LocaleDocs) {
    $Data = $Doc.Data
    $Lines = $Doc.Lines
    $Locale = [string]$Data['PackageLocale']
    if (-not [string]::IsNullOrWhiteSpace($Locale)) {
      $null = $ManifestLocales.Add($Locale)
      $ManifestLocaleHasReleaseNotesUrl[$Locale] = ($Data.Contains('ReleaseNotesUrl') -and -not [string]::IsNullOrWhiteSpace([string]$Data['ReleaseNotesUrl']))
      $ManifestLocaleHasReleaseNotes[$Locale] = ($Data.Contains('ReleaseNotes') -and -not [string]::IsNullOrWhiteSpace([string]$Data['ReleaseNotes']))
    }
    $IsZhCn = ($Locale -ieq 'zh-CN')

    # Forbidden InstallationNotes
    if ($Data.Contains('InstallationNotes') -and -not [string]::IsNullOrWhiteSpace([string]$Data['InstallationNotes'])) {
      $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern '^\s*InstallationNotes\s*:'
      Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'ForbiddenInstallationNotes' -Message 'Omit InstallationNotes in new manifests; place installer notes in the PR body.'
    }

    # GitHub HEAD URL checks
    foreach ($UrlField in @('LicenseUrl', 'CopyrightUrl', 'PrivacyUrl')) {
      if ($Data.Contains($UrlField)) {
        $UrlValue = [string]$Data[$UrlField]
        if (Test-GitHubNonHeadUrl -Url $UrlValue) {
          $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern "^\s*${UrlField}\s*:"
          Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'GitHubNonHeadUrl' -Message "$UrlField uses a non-HEAD GitHub ref ('$UrlValue'); use /blob/HEAD/ (or /tree/HEAD/, /raw/HEAD/)."
        }
      }
    }

    # CopyrightUrl must not duplicate open-source LicenseUrl
    if ($Data.Contains('LicenseUrl') -and $Data.Contains('CopyrightUrl')) {
      $Lic = if ($Data.Contains('License')) { [string]$Data['License'] } else { $DefaultLicense }
      $LicUrl = [string]$Data['LicenseUrl']
      $CopyUrl = [string]$Data['CopyrightUrl']
      if (-not [string]::IsNullOrWhiteSpace($LicUrl) -and
        $LicUrl -ieq $CopyUrl -and
        $Lic.ToLowerInvariant() -notin $NonOpenSourceLicenses) {
        $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern '^\s*CopyrightUrl\s*:'
        Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'CopyrightUrlDuplicatesOpenSourceLicense' -Message 'Omit CopyrightUrl when it duplicates LicenseUrl for an open-source license.'
      }
    }

    # Documentations checks
    if ($Data.Contains('Documentations') -and $null -ne $Data['Documentations']) {
      foreach ($Entry in @($Data['Documentations'])) {
        if ($Entry -isnot [System.Collections.IDictionary]) { continue }
        $Label = [string]$Entry['DocumentLabel']
        $DocUrl = [string]$Entry['DocumentUrl']
        if (Test-GitHubNonHeadUrl -Url $DocUrl) {
          $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern ([regex]::Escape($DocUrl))
          Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'GitHubNonHeadUrl' -Message "Documentations.DocumentUrl uses a non-HEAD GitHub ref ('$DocUrl'); use HEAD."
        }
        if ($IsZhCn -and $Label -ceq '官方文档') {
          $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern '官方文档'
          Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'ZhCnDocumentLabelOfficial' -Message "Use '文档' rather than '官方文档' for DocumentLabel in zh-CN."
        }
        if ($Label -match '^(?:README|说明文档|CHANGELOG|更新日志|Terms(?:\s+of\s+Service)?|服务条款|Privacy(?:\s+Policy)?|隐私政策)$' -or
          $DocUrl -match '/(?:README|CHANGELOG|CHANGES|RELEASES)\.md(?:[#?].*)?$' -or
          $DocUrl -match '^https?://[^/]+/(?:terms|terms-of-service|privacy|privacy-policy)/?$') {
          $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern ([regex]::Escape($Label))
          Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'DocumentationInvalidTarget' -Message "Do not include README, CHANGELOG, Terms, or Privacy pages in Documentations ('$Label': '$DocUrl')."
        }
      }
    }

    # Bare Full Changelog ReleaseNotes check
    if ($Data.Contains('ReleaseNotes') -and -not [string]::IsNullOrWhiteSpace([string]$Data['ReleaseNotes'])) {
      $TrimmedNotes = ([string]$Data['ReleaseNotes']).Trim()
      if ($TrimmedNotes -match '^(?:\*\*|__)?Full Changelog(?:\*\*|__)?:?\s+https?://\S+$') {
        $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern '^\s*ReleaseNotes\s*:'
        Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'BareFullChangelogReleaseNotes' -Message 'Omit ReleaseNotes when it contains only a bare Full Changelog compare link.'
      }
    }

    # Secondary locale ReleaseNotesUrl without ReleaseNotes
    if ($Doc.ManifestType -ceq 'locale' -and
      $Data.Contains('ReleaseNotesUrl') -and -not [string]::IsNullOrWhiteSpace([string]$Data['ReleaseNotesUrl']) -and
      (-not $Data.Contains('ReleaseNotes') -or [string]::IsNullOrWhiteSpace([string]$Data['ReleaseNotes']))) {
      $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern '^\s*ReleaseNotesUrl\s*:'
      Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'SecondaryLocaleReleaseNotesUrlWithoutNotes' -Message "Omit ReleaseNotesUrl from secondary locale '$Locale' when it has no localized ReleaseNotes."
    }

    # zh-CN specific checks
    if ($IsZhCn) {
      if ($DefaultLicense -ieq 'Proprietary' -and ([string]$Data['License'] -cne '专有软件')) {
        $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern '^\s*License\s*:'
        Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'ZhCnLicenseTranslationMissing' -Message "zh-CN locale must translate License 'Proprietary' to '专有软件'."
      } elseif ($DefaultLicense -ieq 'Freeware' -and ([string]$Data['License'] -cne '免费软件')) {
        $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern '^\s*License\s*:'
        Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'ZhCnLicenseTranslationMissing' -Message "zh-CN locale must translate License 'Freeware' to '免费软件'."
      }

      if ($Data.Contains('Tags') -and $null -ne $Data['Tags']) {
        foreach ($Tag in @($Data['Tags'])) {
          $TagStr = [string]$Tag
          if ($ZhForbiddenTags.Contains($TagStr)) {
            $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern ("^\s*-\s*" + [regex]::Escape($TagStr) + "\s*$")
            Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'ZhCnForbiddenTag' -Message "Forbidden zh-CN tag '$TagStr' (use '人工智能' instead of 'ai', split 'ai-agent', and omit 'generative-ai'/'生成式AI')."
          }
          if ($TagStr -match '\p{IsCJKUnifiedIdeographs}' -and $TagStr -match '[-\s]') {
            $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern ([regex]::Escape($TagStr))
            Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'ZhCnCompoundTagSeparator' -Message "Chinese compound tag '$TagStr' must not contain hyphens or spaces."
          }
        }
      }
    } else {
      if ($Data.Contains('Tags') -and $null -ne $Data['Tags']) {
        foreach ($Tag in @($Data['Tags'])) {
          $TagStr = [string]$Tag
          if ($TagStr -ieq 'generative-ai' -or $TagStr -ieq 'ai-agent' -or $TagStr -ieq 'ai-coding-agent') {
            $LineNo = Get-FieldLineNumber -Lines $Lines -Pattern ("^\s*-\s*" + [regex]::Escape($TagStr) + "\s*$")
            Add-ComplianceIssue -Scope 'Manifest' -File $Doc.File -Line $LineNo -Rule 'ForbiddenGenericAiTag' -Message "Split or avoid tag '$TagStr' (use 'ai', 'agent', 'coding' instead of '$TagStr')."
          }
        }
      }
    }
  }

  # 1b. Installer manifest checks
  if ($InstallerDoc) {
    $IData = $InstallerDoc.Data
    $ILines = $InstallerDoc.Lines
    $Installers = if ($IData.Contains('Installers') -and $null -ne $IData['Installers']) { @($IData['Installers']) } else { @() }

    # Helper to validate NestedInstallerFiles entries
    $CheckNestedFiles = {
      param ($NestedList)
      foreach ($Item in @($NestedList)) {
        if ($Item -isnot [System.Collections.IDictionary]) { continue }
        $RelPath = [string]$Item['RelativeFilePath']
        if ($RelPath.Contains('/')) {
          $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern ([regex]::Escape($RelPath))
          Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'RelativeFilePathForwardSlash' -Message "RelativeFilePath '$RelPath' must use backslash '\\' separators."
        }
        if ($Item.Contains('PortableCommandAlias') -and -not [string]::IsNullOrWhiteSpace([string]$Item['PortableCommandAlias'])) {
          $Alias = [string]$Item['PortableCommandAlias']
          $Leaf = $RelPath -replace '^.*[\\/]', ''
          $LeafBase = [IO.Path]::GetFileNameWithoutExtension($Leaf)
          $HasDynamicToken = $Leaf -match '(?:x64|x86|amd64|arm64|win64|win32|\d+\.\d+)'
          if (-not $HasDynamicToken -and $Alias -ieq $LeafBase) {
            $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern ("PortableCommandAlias\s*:\s*" + [regex]::Escape($Alias))
            Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'StaticPortableCommandAlias' -Message "Omit PortableCommandAlias '$Alias' when static leaf filename '$Leaf' already matches the command."
          }
        }
      }
    }

    if ($IData.Contains('NestedInstallerFiles')) {
      & $CheckNestedFiles $IData['NestedInstallerFiles']
    }

    # Ordering check: InstallerType (asc), Architecture (x86->x64->arm->arm64), Scope (user->machine)
    $PrevKey = $null
    for ($Idx = 0; $Idx -lt $Installers.Count; $Idx++) {
      $Entry = $Installers[$Idx]
      if ($Entry -isnot [System.Collections.IDictionary]) { continue }

      if ($Entry.Contains('NestedInstallerFiles')) {
        & $CheckNestedFiles $Entry['NestedInstallerFiles']
      }

      $EffType = if ($Entry.Contains('InstallerType')) { [string]$Entry['InstallerType'] } else { [string]$IData['InstallerType'] }
      $EffArch = if ($Entry.Contains('Architecture')) { [string]$Entry['Architecture'] } else { [string]$IData['Architecture'] }
      $EffScope = if ($Entry.Contains('Scope')) { [string]$Entry['Scope'] } else { [string]$IData['Scope'] }
      $CurrKey = [pscustomobject]@{
        Index    = $Idx
        Type     = $EffType.ToLowerInvariant()
        ArchRank = Get-ArchitectureRank -Architecture $EffArch
        ScopeRnk = Get-ScopeRank -Scope $EffScope
        Label    = "($EffType, $EffArch, $(if ($EffScope) { $EffScope } else { '<none>' }))"
      }

      if ($null -ne $PrevKey) {
        $CmpType = [string]::Compare($PrevKey.Type, $CurrKey.Type, [System.StringComparison]::OrdinalIgnoreCase)
        $OutOfOrder = $false
        if ($CmpType -gt 0) {
          $OutOfOrder = $true
        } elseif ($CmpType -eq 0) {
          if ($PrevKey.ArchRank -gt $CurrKey.ArchRank) {
            $OutOfOrder = $true
          } elseif ($PrevKey.ArchRank -eq $CurrKey.ArchRank -and $PrevKey.ScopeRnk -gt $CurrKey.ScopeRnk) {
            $OutOfOrder = $true
          }
        }
        if ($OutOfOrder) {
          $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern '^\s*Installers\s*:'
          Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'InstallerOrdering' -Message "Installers[$($PrevKey.Index)] $($PrevKey.Label) must come after Installers[$Idx] $($CurrKey.Label). Order by InstallerType (alphanumerically), Architecture (x86->x64->arm->arm64), Scope (user->machine)."
        }
      }
      $PrevKey = $CurrKey

      # Redundant AppsAndFeaturesEntries checks
      $EffProductCode = if ($Entry.Contains('ProductCode')) { [string]$Entry['ProductCode'] } elseif ($IData.Contains('ProductCode')) { [string]$IData['ProductCode'] } else { '' }
      $AfeList = if ($Entry.Contains('AppsAndFeaturesEntries')) { @($Entry['AppsAndFeaturesEntries']) } else { @() }
      foreach ($Afe in $AfeList) {
        if ($Afe -isnot [System.Collections.IDictionary]) { continue }
        if ($Afe.Contains('ProductCode') -and -not [string]::IsNullOrWhiteSpace($EffProductCode) -and [string]$Afe['ProductCode'] -ieq $EffProductCode) {
          $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern 'AppsAndFeaturesEntries\s*:'
          Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'RedundantAppsAndFeaturesProductCode' -Message "Installers[$Idx].AppsAndFeaturesEntries duplicates installer ProductCode '$EffProductCode'."
        }
        if ($Afe.Contains('DisplayVersion') -and -not [string]::IsNullOrWhiteSpace($PackageVersion) -and [string]$Afe['DisplayVersion'] -ieq $PackageVersion) {
          $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern 'DisplayVersion\s*:'
          Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'RedundantAppsAndFeaturesDisplayVersion' -Message "Installers[$Idx].AppsAndFeaturesEntries duplicates PackageVersion '$PackageVersion'."
        }
      }
    }

    # Root AppsAndFeaturesEntries redundancy check
    if ($IData.Contains('AppsAndFeaturesEntries')) {
      $RootProductCode = if ($IData.Contains('ProductCode')) { [string]$IData['ProductCode'] } else { '' }
      foreach ($Afe in @($IData['AppsAndFeaturesEntries'])) {
        if ($Afe -isnot [System.Collections.IDictionary]) { continue }
        if ($Afe.Contains('ProductCode') -and -not [string]::IsNullOrWhiteSpace($RootProductCode) -and [string]$Afe['ProductCode'] -ieq $RootProductCode) {
          $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern 'AppsAndFeaturesEntries\s*:'
          Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'RedundantAppsAndFeaturesProductCode' -Message "Root AppsAndFeaturesEntries duplicates root ProductCode '$RootProductCode'."
        }
        if ($Afe.Contains('DisplayVersion') -and -not [string]::IsNullOrWhiteSpace($PackageVersion) -and [string]$Afe['DisplayVersion'] -ieq $PackageVersion) {
          $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern 'DisplayVersion\s*:'
          Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'RedundantAppsAndFeaturesDisplayVersion' -Message "Root AppsAndFeaturesEntries duplicates PackageVersion '$PackageVersion'."
        }
      }
    }

    # Root-lifting check for shared installer fields & shared InstallerSwitches leaves
    if ($Installers.Count -ge 1) {
      $LiftableFields = @(
        'InstallerType', 'NestedInstallerType', 'NestedInstallerFiles', 'Scope', 'InstallerLocale',
        'Platform', 'MinimumOSVersion', 'InstallModes', 'UpgradeBehavior', 'Commands', 'Protocols',
        'FileExtensions', 'ArchiveBinariesDependOnPath', 'ReleaseDate', 'ElevationRequirement',
        'UnsupportedArguments', 'ProductCode', 'InstallationMetadata'
      )
      foreach ($Field in $LiftableFields) {
        $AllHave = $true
        foreach ($Entry in $Installers) {
          if ($Entry -isnot [System.Collections.IDictionary] -or -not $Entry.Contains($Field)) {
            $AllHave = $false
            break
          }
        }
        if (-not $AllHave) { continue }
        $FirstVal = $Installers[0][$Field]
        $AllSame = $true
        for ($i = 1; $i -lt $Installers.Count; $i++) {
          if (-not (Test-DeepEqual -Left $FirstVal -Right $Installers[$i][$Field])) {
            $AllSame = $false
            break
          }
        }
        if ($AllSame) {
          $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern ("^\s+" + [regex]::Escape($Field) + "\s*:")
          Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'UnliftedSharedInstallerField' -Message "Field '$Field' is identical across all $($Installers.Count) installer entry/entries and must be lifted to installer manifest root."
        }
      }

      # Check shared InstallerSwitches leaves
      $AllHaveSwitches = $true
      foreach ($Entry in $Installers) {
        if ($Entry -isnot [System.Collections.IDictionary] -or -not $Entry.Contains('InstallerSwitches') -or $Entry['InstallerSwitches'] -isnot [System.Collections.IDictionary]) {
          $AllHaveSwitches = $false
          break
        }
      }
      if ($AllHaveSwitches) {
        foreach ($SwKey in @($Installers[0]['InstallerSwitches'].Keys)) {
          $SharedLeaf = $true
          $FirstLeaf = $Installers[0]['InstallerSwitches'][$SwKey]
          for ($i = 1; $i -lt $Installers.Count; $i++) {
            $OtherSw = $Installers[$i]['InstallerSwitches']
            if (-not $OtherSw.Contains($SwKey) -or -not (Test-DeepEqual -Left $FirstLeaf -Right $OtherSw[$SwKey])) {
              $SharedLeaf = $false
              break
            }
          }
          if ($SharedLeaf) {
            $LineNo = Get-FieldLineNumber -Lines $ILines -Pattern ("^\s+" + [regex]::Escape([string]$SwKey) + "\s*:")
            Add-ComplianceIssue -Scope 'Manifest' -File $InstallerDoc.File -Line $LineNo -Rule 'UnliftedSharedInstallerSwitch' -Message "InstallerSwitches.$SwKey is identical across all $($Installers.Count) installer entry/entries and must be lifted to root InstallerSwitches."
          }
        }
      }
    }
  }
}

# ---------------------------------------------------------------------------
# 2. Task script AST compliance checks
# ---------------------------------------------------------------------------
$TaskReleaseNotesUrlLocales = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$TaskReleaseNotesLocales = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$TaskHasUntargetedReleaseNotesUrl = $false

if (-not [string]::IsNullOrWhiteSpace($TaskPath)) {
  $FullTaskInput = [IO.Path]::GetFullPath($TaskPath)
  if (Test-Path -LiteralPath $FullTaskInput -PathType Container) {
    $ResolvedTaskDir = $FullTaskInput
    $ResolvedTaskScriptPath = Join-Path $ResolvedTaskDir 'Script.ps1'
  } elseif (Test-Path -LiteralPath $FullTaskInput -PathType Leaf) {
    $ResolvedTaskScriptPath = $FullTaskInput
    $ResolvedTaskDir = [IO.Path]::GetDirectoryName($ResolvedTaskScriptPath)
  } else {
    throw "Task path not found: '$FullTaskInput'."
  }

  if (-not (Test-Path -LiteralPath $ResolvedTaskScriptPath -PathType Leaf)) {
    throw "Task script not found: '$ResolvedTaskScriptPath'."
  }

  $Tokens = $null
  $ParseErrors = $null
  $Ast = [System.Management.Automation.Language.Parser]::ParseFile($ResolvedTaskScriptPath, [ref]$Tokens, [ref]$ParseErrors)
  $RealErrors = @($ParseErrors | Where-Object { $_.ErrorId -ne 'TypeNotFound' })
  if ($RealErrors.Count -gt 0) {
    foreach ($Err in $RealErrors) {
      Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Err.Extent.StartLineNumber -Rule 'ScriptParseError' -Message $Err.Message
    }
  } else {
    # Read Config.yaml if present to check provider
    $IsGitHubReleaseProvider = $false
    $ConfigPath = Join-Path $ResolvedTaskDir 'Config.yaml'
    if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
      $ConfigText = [IO.File]::ReadAllText($ConfigPath)
      if ($ConfigText -match '(?m)^\s*Provider\s*:\s*github-release\s*$') {
        $IsGitHubReleaseProvider = $true
      }
    }

    # 2a. Hardcoded literal Version check
    foreach ($Assign in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
      $LeftText = $Assign.Left.Extent.Text.Trim()
      if ($LeftText -match '^(?:\$Context\.CurrentState|\$Update\.CandidateState|\$Candidate)\.Version$' -and
        $Assign.Operator -eq [System.Management.Automation.Language.TokenKind]::Equals) {
        $LitVal = Get-LiteralStringValue -Node $Assign.Right
        if ($null -ne $LitVal) {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Assign.Extent.StartLineNumber -Rule 'HardcodedTaskVersion' -Message "Never hardcode Version ('$LitVal') in Script.ps1."
        }
      }
    }

    # 2b. foreach over $ReleaseNotesDocument or .ChildNodes
    foreach ($Loop in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.ForEachStatementAst] }, $true)) {
      $CondText = $Loop.Condition.Extent.Text.Trim()
      if ($CondText -match '\.ChildNodes\b' -or $CondText -match '^\$[A-Za-z0-9_]*Document\b') {
        Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Loop.Extent.StartLineNumber -Rule 'ForeachOverHtmlDocument' -Message "Avoid foreach over '$CondText'; traverse with NextSibling loop instead."
      }
    }

    # 2c. SelectNodes('//h1..h6') and C# [IO.Path]::GetFileNameWithoutExtension
    foreach ($Invoke in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true)) {
      $MemberName = $Invoke.Member.Extent.Text
      if ($MemberName -ieq 'SelectNodes' -and $Invoke.Arguments -and $Invoke.Arguments.Count -ge 1) {
        $Arg0 = Get-LiteralStringValue -Node $Invoke.Arguments[0]
        if ($null -ne $Arg0 -and $Arg0 -match '^//h[1-6](?:\[|\b|$)') {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Invoke.Extent.StartLineNumber -Rule 'SelectNodesHeadingQuery' -Message "Prefer SelectSingleNode(...) over SelectNodes('$Arg0')."
        }
      }
      if ($Invoke.Static -and $Invoke.Expression -is [System.Management.Automation.Language.TypeExpressionAst]) {
        $TypeName = $Invoke.Expression.TypeName.FullName
        if ($TypeName -match '^(?:System\.)?IO\.Path$' -and $MemberName -ieq 'GetFileNameWithoutExtension') {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Invoke.Extent.StartLineNumber -Rule 'DotNetIoPathUsage' -Message 'Use Split-Path -LeafBase instead of [IO.Path]::GetFileNameWithoutExtension().'
        }
      }
    }

    # 2d. Select-DumplingsAsset checks
    foreach ($Cmd in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
      $CmdName = $Cmd.GetCommandName()
      if ($CmdName -ieq 'Select-DumplingsAsset') {
        if ($Cmd.Extent.StartLineNumber -ne $Cmd.Extent.EndLineNumber) {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Cmd.Extent.StartLineNumber -Rule 'MultilineSelectDumplingsAsset' -Message 'Select-DumplingsAsset must stay on a single line without wrapping.'
        }

        $CmdText = $Cmd.Extent.Text
        $HasExeOrMsiConstraint = ($CmdText -match "EndsWith\(['""][^'""]*\.(?:exe|msi)['""]\)" -or $CmdText -match "-NamePattern\s+['""][^'""]*\\\.(?:exe|msi)\$['""]")
        if ($HasExeOrMsiConstraint -and $CmdText -match "(?:-match\s+['""][^'""]*\bwindows\b|\.Contains\(['""]windows['""]\))") {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Cmd.Extent.StartLineNumber -Rule 'RedundantWindowsPredicate' -Message 'Omit redundant windows platform predicate when already constrained to .exe or .msi.'
        }

        # Combined suffix in EndsWith (e.g. EndsWith('-amd64.exe') or EndsWith('Setup.exe'))
        foreach ($SubInvoke in $Cmd.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true)) {
          if ($SubInvoke.Member.Extent.Text -ieq 'EndsWith' -and $SubInvoke.Arguments -and $SubInvoke.Arguments.Count -eq 1) {
            $Suffix = Get-LiteralStringValue -Node $SubInvoke.Arguments[0]
            if ($null -ne $Suffix -and $Suffix -match '\.(?:exe|msi|msix|msixbundle|zip|7z|appx|appxbundle)$' -and
              $Suffix -notmatch '^\.(?:exe|msi|msix|msixbundle|zip|7z|appx|appxbundle)$') {
              Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $SubInvoke.Extent.StartLineNumber -Rule 'CombinedAssetSuffixPredicate' -Message "Split EndsWith('$Suffix') into a bare extension check (EndsWith('.exe')) plus separate arch/form predicates."
            }
          }
        }
      }
    }

    # 2e. Installer += entry checks (InstallerType, NestedInstallerType, Scope)
    $InstallerEntries = [System.Collections.Generic.List[object]]::new()
    foreach ($Assign in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
      $LeftText = $Assign.Left.Extent.Text.Trim()
      if ($LeftText -match '^(?:\$Context\.CurrentState|\$Update\.CandidateState|\$Candidate)\.Installer$' -and
        $Assign.Operator -eq [System.Management.Automation.Language.TokenKind]::PlusEquals) {
        $Ht = $Assign.Right.Find({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true)
        if ($null -eq $Ht) { continue }
        $HasQuery = $null -ne (Test-StringHashtableKey -Hashtable $Ht -KeyName 'Query')
        if ($HasQuery) { continue }

        $TypeNode = Test-StringHashtableKey -Hashtable $Ht -KeyName 'InstallerType'
        $NestedTypeNode = Test-StringHashtableKey -Hashtable $Ht -KeyName 'NestedInstallerType'
        $ScopeNode = Test-StringHashtableKey -Hashtable $Ht -KeyName 'Scope'
        $UrlNode = Test-StringHashtableKey -Hashtable $Ht -KeyName 'InstallerUrl'

        $TypeVal = if ($TypeNode) { Get-LiteralStringValue -Node $TypeNode } else { $null }
        $ScopeVal = if ($ScopeNode) { Get-LiteralStringValue -Node $ScopeNode } else { $null }
        $UrlExprText = if ($UrlNode) { $UrlNode.Extent.Text.Trim() } else { '' }

        if ($null -eq $TypeNode) {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Assign.Extent.StartLineNumber -Rule 'InstallerEntryMissingType' -Message 'Preserve or add InstallerType on every Installer += entry.'
        } elseif ($TypeVal -ieq 'zip' -and $null -eq $NestedTypeNode) {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Assign.Extent.StartLineNumber -Rule 'InstallerEntryMissingNestedType' -Message "Add NestedInstallerType when InstallerType is 'zip'."
        }

        $InstallerEntries.Add([pscustomobject]@{
            Line    = $Assign.Extent.StartLineNumber
            Scope   = $ScopeVal
            HasScp  = ($null -ne $ScopeNode)
            UrlText = $UrlExprText
          })
      }
    }

    if ($InstallerEntries.Count -gt 0) {
      # Flag Scope when two entries share the exact same InstallerUrl expression
      $ByUrl = $InstallerEntries | Where-Object { -not [string]::IsNullOrWhiteSpace($_.UrlText) } | Group-Object UrlText
      foreach ($Grp in $ByUrl) {
        $WithScope = @($Grp.Group | Where-Object HasScp)
        if ($WithScope.Count -ge 2) {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $WithScope[0].Line -Rule 'ScopeOnSharedInstallerUrl' -Message 'Omit Scope when multiple installer entries share the same InstallerUrl; Dumplings imputes both scopes automatically.'
        }
      }

      # Flag Scope if there is only one scoped installer entry (not two distinct-URL user/machine entries)
      $ScopedEntries = @($InstallerEntries | Where-Object HasScp)
      if ($ScopedEntries.Count -eq 1) {
        Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $ScopedEntries[0].Line -Rule 'UnnecessaryScopeInInstallerEntry' -Message 'Omit Scope on Installer += unless two separate installer URLs differ only by Scope.'
      }
    }

    # 2f. Locale += checks (explicit Locale required for ReleaseNotes / ReleaseNotesUrl)
    foreach ($Assign in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
      $LeftText = $Assign.Left.Extent.Text.Trim()
      if ($LeftText -match '^(?:\$Context\.CurrentState|\$Update\.CandidateState|\$Candidate)\.Locale$' -and
        $Assign.Operator -eq [System.Management.Automation.Language.TokenKind]::PlusEquals) {
        $Ht = $Assign.Right.Find({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true)
        if ($null -eq $Ht) { continue }
        $KeyNode = Test-StringHashtableKey -Hashtable $Ht -KeyName 'Key'
        $KeyVal = if ($KeyNode) { Get-LiteralStringValue -Node $KeyNode } else { $null }
        if ($KeyVal -iin @('ReleaseNotes', 'ReleaseNotesUrl')) {
          $LocNode = Test-StringHashtableKey -Hashtable $Ht -KeyName 'Locale'
          if ($null -eq $LocNode) {
            Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Assign.Extent.StartLineNumber -Rule 'LocaleEntryMissingLocale' -Message "Locale += entry for '$KeyVal' must include explicit Locale (for example, Locale = 'en-US')."
            if ($KeyVal -ieq 'ReleaseNotesUrl') { $TaskHasUntargetedReleaseNotesUrl = $true }
          } else {
            $LocVal = Get-LiteralStringValue -Node $LocNode
            if (-not [string]::IsNullOrWhiteSpace($LocVal)) {
              if ($KeyVal -ieq 'ReleaseNotesUrl') { $null = $TaskReleaseNotesUrlLocales.Add($LocVal) }
              if ($KeyVal -ieq 'ReleaseNotes') { $null = $TaskReleaseNotesLocales.Add($LocVal) }
            }
          }
        }
      }
    }

    # 2g. Test-HasMeaningfulReleaseBody must have an else warning branch
    foreach ($IfAst in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] }, $true)) {
      foreach ($Clause in $IfAst.Clauses) {
        $HasMeaningfulCall = $Clause.Item1.Find({
            param($n)
            $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ieq 'Test-HasMeaningfulReleaseBody'
          }, $true)
        if ($HasMeaningfulCall) {
          if ($null -eq $IfAst.ElseClause) {
            Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $IfAst.Extent.StartLineNumber -Rule 'MissingReleaseBodyElseWarning' -Message 'Every if (Test-HasMeaningfulReleaseBody ...) block must include an else branch logging a warning via Write-DumplingsTaskLog -Level Warning.'
          } else {
            $HasWarningCall = $IfAst.ElseClause.Find({
                param($n)
                $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -iin @('Write-DumplingsTaskLog', 'Write-DumplingsTaskWarning')
              }, $true)
            if (-not $HasWarningCall) {
              Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $IfAst.ElseClause.Extent.StartLineNumber -Rule 'MissingReleaseBodyElseWarning' -Message 'The else branch of Test-HasMeaningfulReleaseBody must log a warning via Write-DumplingsTaskLog -Level Warning.'
            }
          }
          break
        }
      }
    }

    # 2h. latest.yml fetch inside a github-release task
    if ($IsGitHubReleaseProvider) {
      foreach ($StrAst in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $n -is [System.Management.Automation.Language.ExpandableStringExpressionAst] }, $true)) {
        if ($StrAst.Extent.Text -match 'latest\.yml') {
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $StrAst.Extent.StartLineNumber -Rule 'LatestYmlInGitHubReleaseTask' -Message 'Avoid fetching latest.yml inside a github-release task; read version and assets from the GitHub release directly.'
        }
      }
    }

    # 2i. Get-InnoInfo / Get-MsiInstallerInfo used solely for version instead of Read-ProductVersionFrom*
    foreach ($MemberAccess in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.MemberExpressionAst] }, $true)) {
      if ($MemberAccess -is [System.Management.Automation.Language.InvokeMemberExpressionAst]) { continue }
      $PropName = $MemberAccess.Member.Extent.Text
      if ($PropName -iin @('AppVersion', 'DisplayVersion', 'ProductVersion')) {
        $InnerCmd = $MemberAccess.Expression.Find({
            param($n)
            $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -iin @('Get-InnoInfo', 'Get-MsiInstallerInfo')
          }, $true)
        if ($InnerCmd) {
          $CmdCalled = $InnerCmd.GetCommandName()
          $Preferred = if ($CmdCalled -ieq 'Get-InnoInfo') { 'Read-ProductVersionFromInno' } else { 'Read-ProductVersionFromMsi' }
          Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $MemberAccess.Extent.StartLineNumber -Rule 'AggregateParserOnlyForVersion' -Message "Prefer $Preferred over ($CmdCalled ...).$PropName when only the version is needed."
        }
      }
    }
    foreach ($Assign in $Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
      if ($Assign.Left -isnot [System.Management.Automation.Language.VariableExpressionAst]) { continue }
      $DirectCmd = $Assign.Right.Find({
          param($n)
          $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -iin @('Get-InnoInfo', 'Get-MsiInstallerInfo')
        }, $true)
      if (-not $DirectCmd) { continue }
      $VarName = $Assign.Left.VariablePath.UserPath
      $AllRefs = @($Ast.FindAll({
            param($n)
            $n -is [System.Management.Automation.Language.VariableExpressionAst] -and
            $n.VariablePath.UserPath -ieq $VarName -and
            $n -ne $Assign.Left
          }, $true))
      if ($AllRefs.Count -eq 0) { continue }
      $OnlyVersionProps = $true
      foreach ($Ref in $AllRefs) {
        if ($Ref.Parent -is [System.Management.Automation.Language.MemberExpressionAst] -and
          $Ref.Parent.Expression -eq $Ref -and
          $Ref.Parent.Member.Extent.Text -iin @('AppVersion', 'DisplayVersion', 'ProductVersion')) {
          continue
        }
        $OnlyVersionProps = $false
        break
      }
      if ($OnlyVersionProps) {
        $CmdCalled = $DirectCmd.GetCommandName()
        $Preferred = if ($CmdCalled -ieq 'Get-InnoInfo') { 'Read-ProductVersionFromInno' } else { 'Read-ProductVersionFromMsi' }
        Add-ComplianceIssue -Scope 'Task' -File $ResolvedTaskScriptPath -Line $Assign.Extent.StartLineNumber -Rule 'AggregateParserOnlyForVersion' -Message "Prefer $Preferred over $CmdCalled when `$$VarName is only used for version."
      }
    }
  }
}

# ---------------------------------------------------------------------------
# 3. Cross-file parity checks (Manifest + Task together)
# ---------------------------------------------------------------------------
if ($null -ne $ResolvedManifestPath -and $null -ne $ResolvedTaskScriptPath -and $ManifestLocales.Count -gt 0) {
  foreach ($TaskLoc in $TaskReleaseNotesUrlLocales) {
    if (-not $ManifestLocales.Contains($TaskLoc)) {
      Add-ComplianceIssue -Scope 'CrossFile' -File $ResolvedTaskScriptPath -Line 1 -Rule 'TaskLocaleMissingInManifest' -Message "Script.ps1 targets Locale '$TaskLoc' for ReleaseNotesUrl, which does not exist in '$ResolvedManifestPath'."
    }
  }
  foreach ($TaskLoc in $TaskReleaseNotesLocales) {
    if (-not $ManifestLocales.Contains($TaskLoc)) {
      Add-ComplianceIssue -Scope 'CrossFile' -File $ResolvedTaskScriptPath -Line 1 -Rule 'TaskLocaleMissingInManifest' -Message "Script.ps1 targets Locale '$TaskLoc' for ReleaseNotes, which does not exist in '$ResolvedManifestPath'."
    }
  }
  if (-not $TaskHasUntargetedReleaseNotesUrl -and $TaskReleaseNotesUrlLocales.Count -gt 0) {
    foreach ($ManifestLoc in $ManifestLocaleHasReleaseNotesUrl.Keys) {
      if ($ManifestLocaleHasReleaseNotesUrl[$ManifestLoc] -and -not $TaskReleaseNotesUrlLocales.Contains($ManifestLoc)) {
        Add-ComplianceIssue -Scope 'CrossFile' -File $ResolvedManifestPath -Line 1 -Rule 'StaleLocaleReleaseNotesUrlOnUpdate' -Message "Manifest locale '$ManifestLoc' carries ReleaseNotesUrl, but Script.ps1 only updates ReleaseNotesUrl for [$($TaskReleaseNotesUrlLocales -join ', ')]."
      }
    }
  }
}

$Passed = ($Issues.Count -eq 0)
$Summary = [pscustomobject]@{
  Passed       = $Passed
  ManifestPath = $ResolvedManifestPath
  TaskPath     = $ResolvedTaskScriptPath
  IssueCount   = $Issues.Count
  Issues       = $Issues.ToArray()
}

if ($AsJson) {
  $Summary | ConvertTo-Json -Depth 6
} elseif ($PassThru) {
  Write-Output -InputObject $Summary
} else {
  foreach ($Issue in $Issues) {
    Write-Output "$($Issue.File):$($Issue.Line) [$($Issue.Scope)/$($Issue.Rule)] $($Issue.Message)"
  }
  Write-Output "Authoring compliance checked: $($Summary.IssueCount) issue(s)."
}

if (-not $Passed) { exit 1 }
exit 0

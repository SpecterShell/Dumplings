#Requires -Version 7.4
<#
.SYNOPSIS
  Validate Markdown documentation hygiene across repository files or directories.
.DESCRIPTION
  Checks Markdown files for UTF-8 without BOM, CRLF line endings, final newline,
  trailing whitespace, balanced fenced code blocks, valid local relative links,
  and common AI-generated prose clichés.
.PARAMETER Path
  One or more Markdown file paths or directories to scan recursively (excluding
  .git, node_modules, Sandbox, and Outputs directories).
.PARAMETER SkipProseCheck
  Skip prose-cliché detection (useful when checking external or third-party notices).
.PARAMETER PassThru
  Return a structured summary object containing Passed, CheckedFiles, IssueCount, and Issues.
.EXAMPLE
  ./Utilities/Testing/Test-DocumentationHygiene.ps1 -Path README.md, Core/README.md
.EXAMPLE
  ./Utilities/Testing/Test-DocumentationHygiene.ps1 -Path docs -PassThru
#>
[CmdletBinding()]
param (
  [Parameter(Position = 0)]
  [string[]]$Path = @('.'),

  [switch]$SkipProseCheck,
  [switch]$PassThru
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'

$ExcludedDirNames = [Collections.Generic.HashSet[string]]::new(
  [string[]]@('.git', 'node_modules', 'Sandbox', 'Outputs', 'bin', 'obj'),
  [StringComparer]::OrdinalIgnoreCase
)

$ProsePatterns = @(
  [pscustomobject]@{ Label = 'delve into'; Regex = [regex]::new('\bdelve\s+into\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'tapestry of'; Regex = [regex]::new('\btapestry\s+of\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'testament to'; Regex = [regex]::new('\btestament\s+to\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'worth noting'; Regex = [regex]::new('\bit(?:''s|\s+is)\s+worth\s+noting\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'in conclusion'; Regex = [regex]::new('\bin\s+conclusion,', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'in summary'; Regex = [regex]::new('\bin\s+summary,', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'seamlessly'; Regex = [regex]::new('\bseamlessly\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'game-changer'; Regex = [regex]::new('\bgame[- ]changer\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'pivotal role'; Regex = [regex]::new('\bpivotal\s+role\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'vibrant'; Regex = [regex]::new('\bvibrant\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'boasts a'; Regex = [regex]::new('\bboasts\s+a\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'underscore the importance'; Regex = [regex]::new('\bunderscore(?:s|d)?\s+the\s+importance\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
  [pscustomobject]@{ Label = 'fostering a'; Regex = [regex]::new('\bfostering\s+a\b', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
)

$InlineCodeRegex = [regex]::new('`[^`]*`', [Text.RegularExpressions.RegexOptions]::Compiled)
$MarkdownLinkRegex = [regex]::new('(?<!!)\[[^\]]*\]\((?<Target>[^)]+)\)', [Text.RegularExpressions.RegexOptions]::Compiled)
$FenceRegex = [regex]::new('^\s{0,3}(?<Fence>`{3,}|~{3,})(?<Info>.*)$', [Text.RegularExpressions.RegexOptions]::Compiled)
$SchemeRegex = [regex]::new('^[A-Za-z][A-Za-z0-9+.-]*:', [Text.RegularExpressions.RegexOptions]::Compiled)

function Get-MarkdownTargetFile {
  param ([string[]]$Inputs)
  $Comparer = if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
  $Seen = [Collections.Generic.HashSet[string]]::new($Comparer)
  $Files = [Collections.Generic.List[string]]::new()

  $Walk = {
    param ([string]$Dir)
    foreach ($File in [IO.Directory]::EnumerateFiles($Dir, '*.md')) {
      $Full = [IO.Path]::GetFullPath($File)
      if ($Seen.Add($Full)) { $Files.Add($Full) }
    }
    foreach ($Sub in [IO.Directory]::EnumerateDirectories($Dir)) {
      $Name = [IO.Path]::GetFileName($Sub)
      if ($ExcludedDirNames.Contains($Name)) { continue }
      & $Walk $Sub
    }
  }

  foreach ($Item in $Inputs) {
    $Resolved = [IO.Path]::GetFullPath($Item)
    if ([IO.File]::Exists($Resolved)) {
      if ($Seen.Add($Resolved)) { $Files.Add($Resolved) }
    } elseif ([IO.Directory]::Exists($Resolved)) {
      & $Walk $Resolved
    } else {
      throw [IO.FileNotFoundException]::new("Documentation path not found: '$Item'.", $Resolved)
    }
  }
  $Files.Sort($Comparer)
  return $Files
}

function Add-HygieneIssue {
  param (
    [Collections.Generic.List[object]]$List,
    [string]$File,
    [int]$Line,
    [string]$Rule,
    [string]$Message
  )
  $List.Add([pscustomobject]@{
      File    = $File
      Line    = $Line
      Rule    = $Rule
      Message = $Message
    })
}

$TargetFiles = @(Get-MarkdownTargetFile -Inputs $Path)
$Issues = [Collections.Generic.List[object]]::new()

foreach ($FilePath in $TargetFiles) {
  $Bytes = [IO.File]::ReadAllBytes($FilePath)
  if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) {
    Add-HygieneIssue -List $Issues -File $FilePath -Line 1 -Rule 'EncodingBom' -Message 'File has a UTF-8 BOM; expected UTF-8 without BOM.'
  }

  $Raw = [Text.Encoding]::UTF8.GetString($Bytes)
  if ($Raw.Length -eq 0) { continue }

  if ($Raw -match '(?<!\r)\n') {
    Add-HygieneIssue -List $Issues -File $FilePath -Line 1 -Rule 'BareLf' -Message 'File contains bare LF line endings; expected CRLF.'
  }
  if (-not $Raw.EndsWith("`r`n")) {
    Add-HygieneIssue -List $Issues -File $FilePath -Line 1 -Rule 'MissingFinalNewline' -Message 'File does not end with a final CRLF newline.'
  }

  $FileDir = [IO.Path]::GetDirectoryName($FilePath)
  $Normalized = $Raw.Replace("`r`n", "`n")
  $Lines = $Normalized.Split("`n")
  $LineCount = if ($Normalized.EndsWith("`n")) { $Lines.Length - 1 } else { $Lines.Length }

  $InFence = $false
  $FenceChar = [char]0
  $FenceLen = 0
  $FenceStartLine = 0

  for ($Idx = 0; $Idx -lt $LineCount; $Idx++) {
    $LineNo = $Idx + 1
    $Line = $Lines[$Idx]

    if ($Line -match '[ \t]+$') {
      Add-HygieneIssue -List $Issues -File $FilePath -Line $LineNo -Rule 'TrailingWhitespace' -Message 'Line contains trailing whitespace.'
    }

    $FenceMatch = $FenceRegex.Match($Line)
    if ($FenceMatch.Success) {
      $Token = $FenceMatch.Groups['Fence'].Value
      $Info = $FenceMatch.Groups['Info'].Value
      if (-not $InFence) {
        $InFence = $true
        $FenceChar = $Token[0]
        $FenceLen = $Token.Length
        $FenceStartLine = $LineNo
      } elseif ($Token[0] -eq $FenceChar -and $Token.Length -ge $FenceLen -and [string]::IsNullOrWhiteSpace($Info)) {
        $InFence = $false
        $FenceChar = [char]0
        $FenceLen = 0
        $FenceStartLine = 0
      }
      continue
    }

    if ($InFence) { continue }

    $Scrubbed = $InlineCodeRegex.Replace($Line, '')

    foreach ($LinkMatch in $MarkdownLinkRegex.Matches($Scrubbed)) {
      $RawTarget = $LinkMatch.Groups['Target'].Value.Trim()
      if ([string]::IsNullOrWhiteSpace($RawTarget)) { continue }

      # Strip optional Markdown link title: (path "title") or (<path with spaces> "title").
      if ($RawTarget.StartsWith('<')) {
        $Close = $RawTarget.IndexOf('>')
        if ($Close -gt 1) { $RawTarget = $RawTarget.Substring(1, $Close - 1) }
      } else {
        $Space = $RawTarget.IndexOfAny([char[]]@(' ', "`t"))
        if ($Space -gt 0) { $RawTarget = $RawTarget.Substring(0, $Space) }
      }

      if ([string]::IsNullOrWhiteSpace($RawTarget) -or $RawTarget.StartsWith('#')) { continue }
      if ($SchemeRegex.IsMatch($RawTarget)) { continue }
      if ($RawTarget.Contains('<') -or $RawTarget.Contains('>')) { continue }

      $HashIdx = $RawTarget.IndexOf('#')
      if ($HashIdx -ge 0) { $RawTarget = $RawTarget.Substring(0, $HashIdx) }
      $QueryIdx = $RawTarget.IndexOf('?')
      if ($QueryIdx -ge 0) { $RawTarget = $RawTarget.Substring(0, $QueryIdx) }
      if ([string]::IsNullOrWhiteSpace($RawTarget)) { continue }

      $Unescaped = [Uri]::UnescapeDataString($RawTarget)
      $Candidate = if ([IO.Path]::IsPathRooted($Unescaped)) {
        $Unescaped
      } else {
        [IO.Path]::GetFullPath((Join-Path $FileDir $Unescaped))
      }
      if (-not [IO.File]::Exists($Candidate) -and -not [IO.Directory]::Exists($Candidate)) {
        Add-HygieneIssue -List $Issues -File $FilePath -Line $LineNo -Rule 'BrokenLocalLink' -Message "Local link target does not exist: '$RawTarget'."
      }
    }

    if (-not $SkipProseCheck) {
      foreach ($Pat in $ProsePatterns) {
        if ($Pat.Regex.IsMatch($Scrubbed)) {
          Add-HygieneIssue -List $Issues -File $FilePath -Line $LineNo -Rule 'ProseHygiene' -Message "Matched prose cliché '$($Pat.Label)'."
        }
      }
    }
  }

  if ($InFence) {
    Add-HygieneIssue -List $Issues -File $FilePath -Line $FenceStartLine -Rule 'UnbalancedCodeFence' -Message "Fenced code block opened at line $FenceStartLine is never closed."
  }
}

$Passed = ($Issues.Count -eq 0)
$Summary = [pscustomobject]@{
  Passed       = $Passed
  CheckedFiles = $TargetFiles.Count
  IssueCount   = $Issues.Count
  Issues       = $Issues.ToArray()
}

if ($PassThru) {
  Write-Output -InputObject $Summary
} else {
  foreach ($Issue in $Issues) {
    Write-Output "$($Issue.File):$($Issue.Line) [$($Issue.Rule)] $($Issue.Message)"
  }
  Write-Output "Documentation hygiene checked $($Summary.CheckedFiles) file(s): $($Summary.IssueCount) issue(s)."
}

if (-not $Passed) { exit 1 }
exit 0

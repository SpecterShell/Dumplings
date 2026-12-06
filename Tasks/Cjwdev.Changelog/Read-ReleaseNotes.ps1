# SPDX-License-Identifier: Apache-2.0
<#
.SYNOPSIS
  Extract notes attributable to one Cjwdev product and release.
.PARAMETER Text
  VersionHistory text. The first nonblank line must be the expected product heading.
.PARAMETER Xml
  Parsed UpdateInformation XML for one product.
.PARAMETER FlatXml
  Read the legacy flat notes owned by the feed version rather than versioned NewFeature rows.
.PARAMETER Product
  Expected text heading or XML ProductName.
.PARAMETER Version
  Installer version. XML feed versions can have extra trailing zero components.
.OUTPUTS
  Formatted notes, or no output when the product or version cannot be verified.
#>
[CmdletBinding()]
[OutputType([string])]
param (
  [Parameter(Mandatory, ParameterSetName = 'Text')][AllowEmptyString()][string]$Text,
  [Parameter(Mandatory, ParameterSetName = 'Xml')][xml]$Xml,
  [Parameter(ParameterSetName = 'Xml')][switch]$FlatXml,
  [Parameter(Mandatory)][string]$Product,
  [Parameter(Mandatory)][ValidatePattern('^\d+(?:\.\d+)+$')][string]$Version
)

if ($PSCmdlet.ParameterSetName -eq 'Text') {
  $Lines = $Text -split '\r\n|\n|\r'
  $Heading = $Lines | Where-Object { ![string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1
  if (!$Heading -or $Heading.Trim() -cne $Product) { return }
  $Matched = $false
  $Notes = foreach ($Line in $Lines) {
    if ($Line -match '^Version \d+(?:\.\d+)+$') {
      if ($Matched) { break }
      $Matched = $Line -eq "Version $Version"
    } elseif ($Matched) {
      $Line -replace '^\t'
    }
  }
} else {
  $Update = $Xml.SelectSingleNode('/UpdateInformation')
  if (!$Update -or $Update.ProductName -cne $Product) { return }
  $FeedVersion = $Update.VersionString
  if ($FeedVersion -notmatch '^\d+(?:\.\d+)+$' -or
    ($FeedVersion -replace '(\.0+)+$') -ne ($Version -replace '(\.0+)+$')) { return }

  $Notes = if ($FlatXml) {
    $Update.SelectNodes('NewFeatures/string') | ForEach-Object InnerText
  } else {
    $Update.SelectNodes('NewFeatures/NewFeature') | Where-Object Version -CEQ $FeedVersion | ForEach-Object Details
  }
}

$Notes | Format-Text

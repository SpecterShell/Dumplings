param($Context)

$Prefix = 'https://imagemagick.org/archive/binaries/'

$InstallerObjects = $Global:DumplingsStorage.ImageMagickFileList.RDF.Content |
  Where-Object -FilterScript { $_.about -match '\.(exe|zip)' -and $_.about.Contains('Q16') -and -not $_.about.Contains('HDRI') } |
  Sort-Object -Property { [ChunkVersion]($_.about) }

$InstallerObjectX86 = $InstallerObjects.Where({ $_.about.Contains('x86') -and $_.about.Contains('dll') }, 'Last')[0]
$VersionX86 = [regex]::Match($InstallerObjectX86.about, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value

$InstallerObjectX64 = $InstallerObjects.Where({ $_.about.Contains('x64') -and $_.about.Contains('dll') }, 'Last')[0]
$VersionX64 = [regex]::Match($InstallerObjectX64.about, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value

$InstallerObjectArm64 = $InstallerObjects.Where({ $_.about.Contains('arm64') -and $_.about.Contains('dll') }, 'Last')[0]
$VersionArm64 = [regex]::Match($InstallerObjectArm64.about, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value

$InstallerObjectZipX86 = $InstallerObjects.Where({ $_.about.Contains('x86') -and $_.about.Contains('portable') }, 'Last')[0]
$VersionZipX86 = [regex]::Match($InstallerObjectZipX86.about, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value

$InstallerObjectZipX64 = $InstallerObjects.Where({ $_.about.Contains('x64') -and $_.about.Contains('portable') }, 'Last')[0]
$VersionZipX64 = [regex]::Match($InstallerObjectZipX64.about, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value

$InstallerObjectZipArm64 = $InstallerObjects.Where({ $_.about.Contains('arm64') -and $_.about.Contains('portable') }, 'Last')[0]
$VersionZipArm64 = [regex]::Match($InstallerObjectZipArm64.about, '(\d+\.\d+\.\d+-\d+)').Groups[1].Value

# $Object2 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/ImageMagick/ImageMagick/releases/latest'
# $VersionMSIX = $Object2.tag_name -creplace '^v'

# if (@(@($VersionX86, $VersionX64, $VersionArm64, $VersionMSIX, $VersionZipX86, $VersionZipX64, $VersionZipArm64) | Sort-Object -Unique).Count -gt 1) {
#   throw 'Inconsistent versions detected'
# }

if (@(@($VersionX86, $VersionX64, $VersionArm64, $VersionZipX86, $VersionZipX64, $VersionZipArm64) | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "Inno x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "Inno x64 version: ${VersionX64}"
  Write-DumplingsTaskLog -Context $Context -Message "Inno arm64 version: ${VersionArm64}"
  Write-DumplingsTaskLog -Context $Context -Message "Portable x86 version: ${VersionZipX86}"
  Write-DumplingsTaskLog -Context $Context -Message "Portable x64 version: ${VersionZipX64}"
  Write-DumplingsTaskLog -Context $Context -Message "Portable arm64 version: ${VersionZipArm64}"
  throw 'Inconsistent versions detected'
}

$Version = @($VersionX86, $VersionX64, $VersionArm64, $VersionZipX86, $VersionZipX64, $VersionZipArm64) | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1
$Commands = @('compare', 'composite', 'conjure', 'convert', 'identify', 'magick', 'mogrify', 'montage', 'stream')

# Version
$Context.CurrentState.Version = $Version.Replace('-', '.')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x86'
  InstallerType   = 'inno'
  InstallerUrl    = $Prefix + $InstallerObjectX86.about
  InstallerSha256 = $InstallerObjectX86.sha256.ToUpper()
  ProductCode     = "ImageMagick $($Version.Split('-')[0]) Q16 (32-bit)_is1"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerType   = 'inno'
  InstallerUrl    = $Prefix + $InstallerObjectX64.about
  InstallerSha256 = $InstallerObjectX64.sha256.ToUpper()
  ProductCode     = "ImageMagick $($Version.Split('-')[0]) Q16 (64-bit)_is1"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'arm64'
  InstallerType   = 'inno'
  InstallerUrl    = $Prefix + $InstallerObjectArm64.about
  InstallerSha256 = $InstallerObjectArm64.sha256.ToUpper()
  ProductCode     = "ImageMagick $($Version.Split('-')[0]) Q16 (arm64)_is1"
}
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerType = 'msix'
#   InstallerUrl  = $Object2.assets.Where({ $_.name.EndsWith('.msixbundle') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerFiles = $Commands | ForEach-Object -Process {
    [ordered]@{
      RelativeFilePath     = "$(Split-Path -Path $InstallerObjectZipX86.about -LeafBase)\${_}.exe"
      PortableCommandAlias = $_
    }
  }
  InstallerUrl         = $Prefix + $InstallerObjectZipX86.about
  InstallerSha256      = $InstallerObjectZipX86.sha256.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerFiles = $Commands | ForEach-Object -Process {
    [ordered]@{
      RelativeFilePath     = "$(Split-Path -Path $InstallerObjectZipX64.about -LeafBase)\${_}.exe"
      PortableCommandAlias = $_
    }
  }
  InstallerUrl         = $Prefix + $InstallerObjectZipX64.about
  InstallerSha256      = $InstallerObjectZipX64.sha256.ToUpper()
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'arm64'
  InstallerType        = 'zip'
  NestedInstallerFiles = $Commands | ForEach-Object -Process {
    [ordered]@{
      RelativeFilePath     = "$(Split-Path -Path $InstallerObjectZipArm64.about -LeafBase)\${_}.exe"
      PortableCommandAlias = $_
    }
  }
  InstallerUrl         = $Prefix + $InstallerObjectZipArm64.about
  InstallerSha256      = $InstallerObjectZipArm64.sha256.ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://github.com/ImageMagick/Website/blob/HEAD/docs/changelog/index.md'
    }

    $Object3 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/ImageMagick/Website/HEAD/docs/changelog/index.md' | Convert-MarkdownToHtml

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("/h2[contains(.//text(), '${Version}')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d{4}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + ($ReleaseNotesTitleNode.InnerText -creplace '[^a-zA-Z0-9\-\s]+', '' -creplace '\s+', '-').ToLower()
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotesUrl for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

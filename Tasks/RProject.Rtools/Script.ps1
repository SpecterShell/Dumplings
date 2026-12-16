param($Context)

$Prefix = 'https://cloud.r-project.org/bin/windows/Rtools/'

$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html

$MainVersion = [regex]::Match(
  $Object1.SelectSingleNode('/html/body/table/tr[contains(./td[2]/text(), "R-release") or contains(./td[2]/text(), "from 4.5.0")]/td[1]/a').InnerText,
  'RTools ([\d\.]+)'
).Groups[1].Value
$MainVersionShort = $MainVersion.Replace('.', '')

$Object2 = Invoke-WebRequest -Uri "${Prefix}rtools${MainVersionShort}/files/"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrlX64 = "${Prefix}rtools${MainVersionShort}/files/$($Object2.Links.Where({ try { $_.href.EndsWith('.exe') -and -not $_.href.Contains('aarch64') } catch {} }, 'First')[0].href)"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $InstallerUrlARM64 = "${Prefix}rtools${MainVersionShort}/files/$($Object2.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('aarch64') } catch {} }, 'First')[0].href)"
}

$BuildX64 = [regex]::Match($InstallerUrlX64, "rtools${MainVersionShort}-(\d+)").Groups[1].Value
$BuildARM64 = [regex]::Match($InstallerUrlARM64, "rtools${MainVersionShort}-aarch64-(\d+)").Groups[1].Value
$FullVersionX64 = "${MainVersion}.${BuildX64}"
$FullVersionARM64 = "${MainVersion}.${BuildARM64}"

if ($FullVersionX64 -ne $FullVersionARM64) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${FullVersionX64}"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: ${FullVersionARM64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $FullVersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # PackageUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'PackageUrl'
        Value = "${Prefix}rtools${MainVersionShort}/rtools.html"
      }

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl = "${Prefix}rtools${MainVersionShort}/news.html"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    try {
      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object3.SelectSingleNode("/html/body/h3[contains(text(), '${BuildX64}')]")
      if ($ReleaseNotesTitleNode) {
        # ReleaseNotes (en-US)
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    $SubmissionOptions = [ordered]@{}
    if ($Context.Status.Contains('New') -and ($Context.LastState.Version.Split('.')[0..1] -join '.') -eq $MainVersion) {
      $SubmissionOptions['RemoveLastVersion'] = $true
    }
    Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
  }
}

# The download page is server-rendered. Each platform card links to a content-addressed
# artifact, so the Windows href changes whenever the published bytes change.
$Object1 = Invoke-WebRequest -Uri 'https://vokeline.com/download' | ConvertFrom-Html

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = Join-Uri 'https://vokeline.com' $Object1.SelectNodes('//a[@download and contains(@download, "-windows-x86_64-setup.exe")]')[0].Attributes['href'].Value
}

$Result = $this.CheckInstallerUpdates(@{
    Validator   = 'Auto'
    ReadVersion = {
      param($Path, $Installer)
      # The artifact URL carries no version, so read it from Content-Disposition and
      # require the installer's own ProductVersion to agree.
      $Response = Get-WinGetWinINetResponseHeader -Uri $Installer.InstallerUrl -Method Head
      if ([string]$Response.Headers['Content-Disposition'] -notmatch 'filename="VokeLine-(\d+(?:\.\d+)+)-windows-x86_64-setup\.exe"') {
        throw 'The Windows installer version is absent from the Content-Disposition response header.'
      }
      $ContentDispositionVersion = $Matches[1]
      $ProductVersion = Read-ProductVersionFromExe -Path $Path
      if ($ProductVersion -ne $ContentDispositionVersion) {
        throw "Content-Disposition reports $ContentDispositionVersion but the installer reports ProductVersion $ProductVersion."
      }
      $ContentDispositionVersion
    }
  })

if ($Result.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $this.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://vokeline.com/download'
    }

    # ReleaseNotesUrl (zh-CN)
    $this.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://vokeline.com/zh-CN/download'
    }
  } catch {
    $_ | Out-Host
    $this.Log($_, 'Warning')
  }
}

$this.CompleteInstallerUpdates($Result)

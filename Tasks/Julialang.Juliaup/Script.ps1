param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://install.julialang.org/Julia.appinstaller'

$Prefix = $Object1.AppInstaller.MainBundle.Uri | Split-Uri -Parent

$BundleFile = Get-TempFile -Uri $Object1.AppInstaller.MainBundle.Uri
$Object2 = 7z.exe e -y -so $BundleFile 'AppxMetadata\AppxBundleManifest.xml' | ConvertFrom-Xml
Remove-Item -Path $BundleFile -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

# Version
$Context.CurrentState.Version = $Object2.Bundle.Identity.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Prefix + $Object2.Bundle.Packages.Package.Where({ $_.Architecture -eq 'x86' }, 'First')[0].FileName
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Prefix + $Object2.Bundle.Packages.Package.Where({ $_.Architecture -eq 'x64' }, 'First')[0].FileName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/JuliaLang/juliaup/releases/tags/v$($Context.CurrentState.Version.Split('.')[0..2] -join '.')"

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object2.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

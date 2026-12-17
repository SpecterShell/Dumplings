param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://h3c-magic.oss-cn-hangzhou.aliyuncs.com/apk/H3C Share Client for Windows.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'Header'
  HeaderName  = 'Content-MD5'
  ReadVersion = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'H3CClient.exe' | Out-Host
      Join-Path $InstallerFileExtracted 'H3CClient.exe' | Read-ProductVersionFromExe
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result

param($Context)

# The download URL is not versioned, so the official version endpoint is the version and hash source:
# it returns { version, size, sha256.windows } for the current Windows build.
$Object1 = Invoke-RestMethod -Uri 'https://www.plusapi.cn/api/desktop/version?platform=windows'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
# The NSIS installer supports both scopes: /CurrentUser installs under %LOCALAPPDATA%, /AllUsers under
# %ProgramFiles% and needs elevation, so both entries are declared.
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  Scope         = 'user'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://www.plusapi.cn/api/downloads/windows?source=web&entry=windows'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  Scope         = 'machine'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://www.plusapi.cn/api/downloads/windows?source=web&entry=windows'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState

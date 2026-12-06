# SPDX-License-Identifier: MIT
param($Context)

$candidate = @{
  Version = $Global:WorkerProfileFixture.ExpectedVersion; ReleaseTime = '2026-03-25'
  Installer = @(@{ InstallerUrl = $Global:WorkerProfileFixture.Url }); Locale = @()
}
$update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $candidate
Complete-DumplingsTaskUpdate -Context $Context -Update $update

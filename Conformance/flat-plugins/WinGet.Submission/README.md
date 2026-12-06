# Staged WinGet submission conformance

The [offline replay](../WinGet.SubmissionStage.Tests.ps1) builds `WinGet.Submission` with its declared dependencies, moves the installation, and imports it in a fresh PowerShell process. It runs the same [submission tests](../../../Modules/Dumplings.Plugins/Tests/WinGet/WinGetSubmission.Tests.ps1) and [pending PR tests](../../../Modules/Dumplings.Plugins/Tests/WinGet/WinGetPendingPackage.Tests.ps1) as the checkout. They verify that an identical PR stays open, an empty diff does not create a PR, and a changed head prevents an in-place write. A separate regression checks that a failed inferred deletion preserves the new-version commit and emits a warning.

```powershell
$config = New-PesterConfiguration
$config.Run.Path = './Conformance/flat-plugins/WinGet.SubmissionStage.Tests.ps1'
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The replay checks the paths of the loaded commands and rejects an umbrella module import. GitHub responses and mutations are mocked. Live permissions and branch protection still need a separate test in a disposable fork.

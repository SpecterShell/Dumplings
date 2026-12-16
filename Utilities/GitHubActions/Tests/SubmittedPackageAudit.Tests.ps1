BeforeAll {
  $Script:AuditModule = Join-Path $PSScriptRoot '..' 'SubmittedPackageAudit.psm1'
  $Script:AuditScript = Join-Path $PSScriptRoot '..' 'Invoke-SubmittedPackageAudit.ps1'
  Import-Module $Script:AuditModule -Force
}

Describe 'Submitted package audit' {
  BeforeEach {
    $CaseRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    $Script:StatusDirectory = Join-Path $CaseRoot 'status'
    $Script:TasksPath = Join-Path $CaseRoot 'Tasks'
    $null = New-Item -Path (Join-Path $Script:StatusDirectory 'history/runs') -ItemType Directory -Force
    $null = New-Item -Path $Script:TasksPath -ItemType Directory -Force
    $Current = [ordered]@{
      schemaVersion = 2
      runKey = 'run-current'
      run = [ordered]@{ runId = '2'; workflow = 'Automation' }
      tasks = @(
        [ordered]@{ name = 'Test.Clean'; identifier = 'Test.Clean'; version = '1.0.0'; packageVersion = '1.0.0'; submitted = $true; submissionStatus = 'Submitted' },
        [ordered]@{ name = 'Test.Legacy'; identifier = 'Test.Legacy'; version = '2.0.0'; packageVersion = '2.0.0'; submitted = $true; submissionStatus = 'Submitted' },
        [ordered]@{ name = 'Test.Pending'; identifier = 'Test.Pending'; version = '3.0.0'; packageVersion = '3.0.0'; submitted = $true; submissionStatus = 'Submitted' },
        [ordered]@{ name = 'Test.Missing'; identifier = 'Test.Missing'; version = '4.0.0'; packageVersion = '4.0.0'; submitted = $true; submissionStatus = 'Submitted' },
        [ordered]@{ name = 'Test.NotSubmitted'; identifier = 'Test.NotSubmitted'; version = '6.0.0'; packageVersion = '6.0.0'; submitted = $false; submissionStatus = 'NoChanges' }
      )
    }
    $Current | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Script:StatusDirectory 'status.json') -Encoding utf8NoBOM
    $History = [ordered]@{
      schemaVersion = 2
      runs = @(
        [ordered]@{ runKey = 'run-old'; path = 'history/runs/run-old.json' }
      )
    }
    $History | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Script:StatusDirectory 'history/index.json') -Encoding utf8NoBOM
    $HistoryRun = [ordered]@{
      schemaVersion = 2
      runKey = 'run-old'
      tasks = @(
        [ordered]@{ name = 'Test.History'; identifier = 'Test.History'; version = '5.0.0'; packageVersion = '5.0.0'; submitted = $true; submissionStatus = 'Submitted' },
        [ordered]@{ name = 'Test.Clean'; identifier = 'Test.Clean'; version = '1.0.0'; packageVersion = '1.0.0'; submitted = $true; submissionStatus = 'Submitted' }
      )
    }
    $HistoryRun | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Script:StatusDirectory 'history/runs/run-old.json') -Encoding utf8NoBOM

    $Clean = Join-Path $Script:TasksPath 'Test.Clean'
    $null = New-Item -Path $Clean -ItemType Directory -Force
    @(
      'Submissions:',
      '  Log_1:',
      '    PackageIdentifier: Test.Clean',
      '    PackageVersion: 1.0.0',
      '    Status: Submitted',
      '    PullRequestNumber: 111',
      'PendingMetadata: []'
    ) | Set-Content -LiteralPath (Join-Path $Clean 'Data.yaml') -Encoding utf8NoBOM
    @(
      'StateFormat: 2',
      'State:',
      '  Version: 1.0.0',
      '  ReleaseTime: 2026-12-16T00:00:00Z',
      '  Locale:',
      '  - Locale: en-US',
      '    Key: ReleaseNotes',
      '    Value: Clean release notes.',
      '  - Locale: en-US',
      '    Key: ReleaseNotesUrl',
      '    Value: https://example.test/releases/1.0.0'
    ) | Set-Content -LiteralPath (Join-Path $Clean 'Log_1.yaml') -Encoding utf8NoBOM

    $Legacy = Join-Path $Script:TasksPath 'Test.Legacy'
    $null = New-Item -Path $Legacy -ItemType Directory -Force
    @(
      'Version: 2.0.0',
      'Locale:',
      '- Locale: en-US',
      '  Key: ReleaseNotes',
      '  Value: |-',
      '    ## Heading',
      '    Download: https://example.test/app-2.0.0.exe',
      '    SHA256: 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      '    这是混入的中文说明。'
    ) | Set-Content -LiteralPath (Join-Path $Legacy 'Log_20261216T010203Z.yaml') -Encoding utf8NoBOM

    $Pending = Join-Path $Script:TasksPath 'Test.Pending'
    $null = New-Item -Path $Pending -ItemType Directory -Force
    @(
      'Submissions:',
      '  Log_1:',
      '    PackageIdentifier: Test.Pending',
      '    PackageVersion: 3.0.0',
      '    Status: Submitted',
      '    PullRequestNumber: 222',
      'PendingMetadata:',
      '- Target:',
      '    PackageVersion: 3.0.0',
      '  PendingFields:',
      '  - ReleaseNotes',
      '  PullRequestNumber: 222'
    ) | Set-Content -LiteralPath (Join-Path $Pending 'Data.yaml') -Encoding utf8NoBOM
    @(
      'StateFormat: 2',
      'State:',
      '  Version: 3.0.0',
      '  Locale: []',
      'IceSnapshot:',
      '  Target:',
      '    PackageLocale: en-US',
      '  MissingFields:',
      '  - ReleaseNotes'
    ) | Set-Content -LiteralPath (Join-Path $Pending 'Log_1.yaml') -Encoding utf8NoBOM

    $HistoryTask = Join-Path $Script:TasksPath 'Test.History'
    $null = New-Item -Path $HistoryTask -ItemType Directory -Force
    @(
      'Version: 5.0.0',
      'Locale:',
      '- Locale: en-US',
      '  Key: ReleaseNotes',
      '  Value: Short notes.',
      '- Locale: en-US',
      '  Key: ReleaseNotesUrl',
      '  Value: '
    ) | Set-Content -LiteralPath (Join-Path $HistoryTask 'Log_20261215T010203Z.yaml') -Encoding utf8NoBOM
  }

  It 'audits current and retained-history submissions and records finding codes' {
    $OutputFile = Join-Path $TestDrive 'audit.json'
    $Payload = Invoke-SubmittedPackageAudit -StatusDirectory $Script:StatusDirectory -TasksPath $Script:TasksPath -OutputFile $OutputFile -NowUtc ([datetimeoffset]'2026-12-16T00:00:00Z')

    $Payload.summary.runsScanned | Should -Be 2
    $Payload.summary.submittedPackages | Should -Be 5
    $Payload.summary.byCode['release-notes-too-long'] | Should -BeNullOrEmpty
    $Payload.summary.byCode['installer-link-in-release-notes'] | Should -Be 1
    $Payload.summary.byCode['hash-in-release-notes'] | Should -Be 1
    $Payload.summary.byCode['installer-metadata-in-release-notes'] | Should -Be 1
    $Payload.summary.byCode['mixed-language-release-notes'] | Should -Be 1
    $Payload.summary.byCode['raw-markdown-in-release-notes'] | Should -Be 1
    $Payload.summary.byCode['pending-metadata'] | Should -Be 1
    $Payload.summary.byCode['no-release-notes'] | Should -Be 1
    $Payload.summary.byCode['empty-release-notes-url'] | Should -Be 1
    $Payload.summary.byCode['snapshot-not-found'] | Should -Be 1
    $Payload.summary.byCode['missing-release-time'] | Should -BeGreaterThan 0
    $Payload.summary.byCode['missing-release-notes-url'] | Should -Be 1
    $Payload.summary.byCode['mixed-language-release-notes'] | Should -Be 1

    $Clean = @($Payload.packages | Where-Object { $_.task -eq 'Test.Clean' })
    $Clean.Count | Should -Be 1
    $Clean[0].prNumber | Should -Be 111
    $Clean[0].findingCodes | Should -BeNullOrEmpty

    $Pending = @($Payload.findings | Where-Object { $_.task -eq 'Test.Pending' -and $_.code -eq 'pending-metadata' })
    $Pending.Count | Should -Be 1
    $Pending[0].prNumber | Should -Be 222
    $Pending[0].locale | Should -Be 'en-US'

    $HistoryFinding = @($Payload.findings | Where-Object { $_.task -eq 'Test.History' -and $_.code -eq 'empty-release-notes-url' })
    $HistoryFinding.Count | Should -Be 1
    Test-Path -LiteralPath $OutputFile -PathType Leaf | Should -BeTrue
  }

  It 'writes markdown and the step summary and reports missing snapshots' {
    $OutputFile = Join-Path $TestDrive 'audit.json'
    $MarkdownFile = Join-Path $TestDrive 'audit.md'
    $SummaryFile = Join-Path $TestDrive 'summary.md'
    $Payload = Invoke-SubmittedPackageAudit -StatusDirectory $Script:StatusDirectory -TasksPath $Script:TasksPath -OutputFile $OutputFile -MarkdownFile $MarkdownFile -StepSummaryPath $SummaryFile

    $Payload.summary.byCode['snapshot-not-found'] | Should -Be 1
    (Get-Content -LiteralPath $MarkdownFile -Raw) | Should -Match '^# Submitted package audit'
    (Get-Content -LiteralPath $MarkdownFile -Raw) | Should -Match 'Test.Legacy'
    (Get-Content -LiteralPath $SummaryFile -Raw) | Should -Match 'Submitted package audit'
  }

  It 'caps the history runs it scans' {
    $OutputFile = Join-Path $TestDrive 'audit.json'
    $Payload = Invoke-SubmittedPackageAudit -StatusDirectory $Script:StatusDirectory -TasksPath $Script:TasksPath -OutputFile $OutputFile -MaxHistoryRuns 1
    $Payload.summary.runsScanned | Should -Be 2
    $Payload.summary.submittedPackages | Should -Be 5
  }
}

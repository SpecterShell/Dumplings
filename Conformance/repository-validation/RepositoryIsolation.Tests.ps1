#Requires -Version 7.4
Describe 'Staged repository-change isolation' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../..").Path
    $stage = & "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin Validation.Repository -Destination "$TestDrive/stage"
    $null = & (Join-Path $stage.FullName 'Import-Plugins.ps1')

    function Invoke-IsolationGit {
      $PSNativeCommandUseErrorActionPreference = $true
      $ErrorActionPreference = 'Stop'
      & git @args
    }

    function New-IsolationTree ([string]$Repository, [string[]]$Paths) {
      Invoke-IsolationGit -C $Repository read-tree --empty
      if ($Paths.Count) {
        $blob = Invoke-IsolationGit -C $Repository hash-object -w -- $fixture
        foreach ($path in $Paths) {
          Invoke-IsolationGit -C $Repository update-index --add --cacheinfo "100644,$blob,$path"
        }
      }
      Invoke-IsolationGit -C $Repository write-tree
    }

    $fixture = Join-Path $TestDrive 'manifest.txt'
    [IO.File]::WriteAllText($fixture, 'fixture')
    $manifest = 'manifests/a/Acme/Tool/1.0/Acme.Tool.yaml'
    $origin = Join-Path $TestDrive 'origin.git'
    Invoke-IsolationGit init --bare --quiet --initial-branch=main $origin
    $empty = New-IsolationTree $origin @()
    $valid = New-IsolationTree $origin @($manifest)
    $invalid = New-IsolationTree $origin @($manifest, 'README.md')
  }

  It 'validates the pinned tree rather than a local replacement object' {
    $repo = Join-Path $TestDrive 'replacements.git'
    Invoke-IsolationGit init --bare --quiet $repo
    $base = New-IsolationTree $repo @()
    $head = New-IsolationTree $repo @($manifest, 'README.md')
    $replacement = New-IsolationTree $repo @($manifest)
    Invoke-IsolationGit -C $repo replace $head $replacement

    $saved = $env:GIT_NO_REPLACE_OBJECTS
    try {
      $env:GIT_NO_REPLACE_OBJECTS = '0'
      $result = Get-WinGetRepositoryChange $repo $base $head
    } finally { $env:GIT_NO_REPLACE_OBJECTS = $saved }

    $result.HeadTree | Should -BeExactly $head
    $result.IsValid | Should -BeFalse
    $result.Diagnostics.Id | Should -Contain 'InvalidManifestPath'
  }

  It 'resolves named revisions in the explicit repository despite an inherited GIT_DIR' {
    $other = Join-Path $TestDrive 'other.git'
    Invoke-IsolationGit init --bare --quiet $other
    $otherBase = New-IsolationTree $other @()
    $otherHead = New-IsolationTree $other @('manifests/b/Beta/Tool/1.0/Beta.Tool.yaml')
    Invoke-IsolationGit -C $origin update-ref refs/tags/isolation-base $empty
    Invoke-IsolationGit -C $origin update-ref refs/tags/isolation-head $invalid
    Invoke-IsolationGit -C $other update-ref refs/tags/isolation-base $otherBase
    Invoke-IsolationGit -C $other update-ref refs/tags/isolation-head $otherHead

    $saved = $env:GIT_DIR
    try {
      $env:GIT_DIR = $other
      $result = Get-WinGetRepositoryChange $origin 'refs/tags/isolation-base' 'refs/tags/isolation-head'
    } finally { $env:GIT_DIR = $saved }

    $result.HeadTree | Should -BeExactly $invalid
    $result.IsValid | Should -BeFalse
    $result.Diagnostics.Id | Should -Contain 'InvalidManifestPath'
  }

  It 'fails closed on missing trees in a partial clone without adding a pack' {
    $commitOptions = @('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', '-c', 'commit.gpgSign=false')
    $base = Invoke-IsolationGit -C $origin @commitOptions commit-tree $empty -m 'Base'
    $head = Invoke-IsolationGit -C $origin @commitOptions commit-tree $valid -p $base -m 'Add manifest'
    Invoke-IsolationGit -C $origin update-ref refs/heads/main $head
    Invoke-IsolationGit -C $origin config --local uploadpack.allowFilter true
    Invoke-IsolationGit -C $origin config --local uploadpack.allowAnySHA1InWant true

    $repo = Join-Path $TestDrive 'partial.git'
    $savedProtocol = $env:GIT_ALLOW_PROTOCOL
    $savedLazyFetch = $env:GIT_NO_LAZY_FETCH
    try {
      # The fixture can serve missing objects, but only over a local file transport.
      $env:GIT_ALLOW_PROTOCOL = 'file'
      $env:GIT_NO_LAZY_FETCH = '0'
      Invoke-IsolationGit clone --bare --quiet --no-local --no-tags --filter=tree:0 ([uri]$origin).AbsoluteUri $repo
      $localObjects = Invoke-IsolationGit -C $repo cat-file --batch-all-objects '--batch-check=%(objectname)'
      $localObjects | Should -Contain $head
      $localObjects | Should -Not -Contain $valid

      $before = @(Get-ChildItem -LiteralPath "$repo/objects/pack" -Filter '*.pack' -File -Name | Sort-Object)
      { Get-WinGetRepositoryChange $repo $base $head } | Should -Throw '*git * failed*' -ErrorAction Continue
      $after = @(Get-ChildItem -LiteralPath "$repo/objects/pack" -Filter '*.pack' -File -Name | Sort-Object)
      ($after -join "`n") | Should -BeExactly ($before -join "`n")
    } finally {
      $env:GIT_ALLOW_PROTOCOL = $savedProtocol
      $env:GIT_NO_LAZY_FETCH = $savedLazyFetch
    }
  }
}

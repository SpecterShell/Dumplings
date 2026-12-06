#Requires -Version 7.4
Describe 'Staged repository-change policy' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../..").Path
    $stage = & "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin Validation.Repository -Destination "$TestDrive/stage"
    $null = & (Join-Path $stage.FullName 'Import-Plugins.ps1')
    $repo = "$TestDrive/repo.git"
    git init --bare -q $repo
    function New-TestTree ([string[]]$Paths) {
      $work = (New-Item -Path "$TestDrive/$([guid]::NewGuid())" -ItemType Directory).FullName
      git "--git-dir=$repo" read-tree --empty
      foreach ($relative in $Paths) {
        $file = Join-Path $work $relative
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
        [IO.File]::WriteAllText($file, 'fixture')
      }
      git -C $work "--git-dir=$repo" "--work-tree=$work" add -A -- .
      git "--git-dir=$repo" write-tree
    }
    $one = 'manifests/a/Acme/Tool/1.0/Acme.Tool.yaml'
    $locale = $one.Replace('.yaml', '.locale.zh-CN.yaml')
    $two = $one.Replace('1.0', '2.0')
    $three = $one.Replace('1.0', '3.0')
    $empty = New-TestTree @()
    $base = New-TestTree @($one)
    $withLocale = New-TestTree @($one, $locale)
    $update = New-TestTree @($two)
  }
  It 'classifies additions, removals and locale-only modifications from tree presence' {
    foreach ($case in @(@($empty, $base, 'Add'), @($base, $empty, 'Remove'), @($base, $withLocale, 'Modify'), @($withLocale, $base, 'Modify'))) {
      $r = Get-WinGetRepositoryChange $repo $case[0] $case[1]
      $r.IsValid | Should -BeTrue
      $r.Versions.Count | Should -Be 1
      $r.Versions[0].Action | Should -Be $case[2]
    }
  }
  It 'accepts an add and a removal for the same package only' {
    $r = Get-WinGetRepositoryChange $repo $base $update
    $r.IsValid | Should -BeTrue
    $r.Versions.Action | Should -Be @('Remove', 'Add')
    $mixed = New-TestTree @($two.Replace('Acme/Tool', 'Acme/Other').Replace('Acme.Tool', 'Acme.Other'))
    (Get-WinGetRepositoryChange $repo $base $mixed).Diagnostics.Id | Should -Contain 'MultiplePackages'
    $addTwo = New-TestTree @($two, $three)
    (Get-WinGetRepositoryChange $repo $empty $addTwo).Diagnostics.Id | Should -Contain 'UnsupportedVersionCombination'
  }
  It 'rejects an empty diff, repository files, wrong-case buckets and non-version-leaf YAML' {
    (Get-WinGetRepositoryChange $repo $base $base).Diagnostics.Id | Should -Contain 'EmptyChange'
    foreach ($path in 'README.md', $one.Replace('/a/', '/z/'), $one.Replace('/1.0', ''), $one.Replace('/Tool/', '/.Tool/')) {
      $tree = New-TestTree @($path)
      (Get-WinGetRepositoryChange $repo $empty $tree).Diagnostics.Id | Should -Contain 'InvalidManifestPath'
    }
  }
  It 'does not interpret a revision as a command-line switch' {
    { Get-WinGetRepositoryChange $repo '--help' $base } | Should -Throw '*rev-parse failed*'
  }
  It 'rejects creating a subpackage inside a version that contains a manifest' {
    $shallow = 'manifests/a/Acme/Tool/1/Acme.Tool.yaml'
    $deep = 'manifests/a/Acme/Tool/1/2/Acme.Tool.1.yaml'
    $mixed = New-TestTree @($shallow, $deep)
    foreach ($before in (New-TestTree @($shallow)), (New-TestTree @($deep))) {
      (Get-WinGetRepositoryChange $repo $before $mixed).Diagnostics.Id | Should -Contain 'NonLeafManifestDirectory'
      (Get-WinGetRepositoryChange $repo $mixed $before).IsValid | Should -BeTrue
    }
  }
  It 'rejects a symlink named like a manifest without checking it out' {
    git "--git-dir=$repo" read-tree $base
    $blob = git "--git-dir=$repo" rev-parse "${base}:$one"
    git "--git-dir=$repo" update-index --cacheinfo "120000,$blob,$one"
    $link = git "--git-dir=$repo" write-tree
    (Get-WinGetRepositoryChange $repo $base $link).Diagnostics.Id | Should -Contain 'UnsupportedFileMode'
  }
}

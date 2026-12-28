# OrphanDependencies.Tests.ps1
# 参照元が存在しなくなった非表示依存パッケージの削除処理に関する回帰テスト

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Remove-OrphanDependencies" {

    $packages = @(
        (New-TestPackage -ShortName "hidden-dep" -Extra @{ Hidden = $true }),
        (New-TestPackage -ShortName "app" -DependsOn @("hidden-dep")),
        (New-TestPackage -ShortName "other-app" -DependsOn @("hidden-dep")),
        (New-TestPackage -ShortName "visible-dep"),
        (New-TestPackage -ShortName "app2" -DependsOn @("visible-dep"))
    )

    It "誤った引数名で呼ぶと実行時エラーになる" {
        $manifest = New-TestManifest
        { Remove-OrphanDependencies -ShortName "app" -Packages $packages -InstallDir "C:\nonexistent" -Manifest $manifest -ErrorAction Stop } |
            Should Throw
    }

    It "他に依存元がない隠し依存を削除する" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $packages = @(
                (New-TestPackage -ShortName "hidden-dep" -Extra @{ Hidden = $true }),
                (New-TestPackage -ShortName "app" -DependsOn @("hidden-dep"))
            )
            $manifest = New-TestManifest -Components @{ "hidden-dep" = (New-TestManifestEntry) }

            Mock Uninstall-Component { return $true }
            Remove-OrphanDependencies -UninstalledShortName "app" -Packages $packages -InstallDir "C:\nonexistent" -Manifest $manifest
            Assert-MockCalled Uninstall-Component -Scope It -Times 1 -Exactly -ParameterFilter { $ShortName -eq "hidden-dep" }
        }
    }

    It "他の依存元が残っている隠し依存は削除しない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $packages = @(
                (New-TestPackage -ShortName "hidden-dep" -Extra @{ Hidden = $true }),
                (New-TestPackage -ShortName "app" -DependsOn @("hidden-dep")),
                (New-TestPackage -ShortName "other-app" -DependsOn @("hidden-dep"))
            )
            $manifest = New-TestManifest -Components @{
                "hidden-dep" = (New-TestManifestEntry)
                "other-app"  = (New-TestManifestEntry)
            }

            Mock Uninstall-Component { return $true }
            Remove-OrphanDependencies -UninstalledShortName "app" -Packages $packages -InstallDir "C:\nonexistent" -Manifest $manifest
            Assert-MockCalled Uninstall-Component -Scope It -Times 0 -Exactly
        }
    }

    It "Hidden でない依存先は削除しない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $packages = @(
                (New-TestPackage -ShortName "visible-dep"),
                (New-TestPackage -ShortName "app2" -DependsOn @("visible-dep"))
            )
            $manifest = New-TestManifest -Components @{ "visible-dep" = (New-TestManifestEntry) }

            Mock Uninstall-Component { return $true }
            Remove-OrphanDependencies -UninstalledShortName "app2" -Packages $packages -InstallDir "C:\nonexistent" -Manifest $manifest
            Assert-MockCalled Uninstall-Component -Scope It -Times 0 -Exactly
        }
    }
}

Describe "Remove-RetiredComponent" {

    # 環境変数と PATH の操作はモックで置き換え、利用者の環境を変更しません。
    function Register-TestEnvironmentMock {
        param([hashtable]$UserEnvironment = @{})

        $global:DevbinTestUserEnvironment = $UserEnvironment
        $global:DevbinTestRemovedPaths = @()
        Mock Get-DevbinUserEnvironmentValue -ModuleName Devbin { return $global:DevbinTestUserEnvironment[$Name] }
        Mock Set-DevbinUserEnvironmentValue -ModuleName Devbin { $global:DevbinTestUserEnvironment[$Name] = $Value }
        Mock Remove-FromUserPath -ModuleName Devbin { $global:DevbinTestRemovedPaths += $Directories }
        Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    }

    function New-TestInstallDir {
        param([string[]]$Files)

        $installDir = New-TestDirectory
        foreach ($file in $Files) {
            New-Item -ItemType File -Path (Join-Path $installDir $file) -Force | Out-Null
        }
        return $installDir
    }

    function Get-TestFileList {
        param([string]$InstallDir)
        # 導入の記録は、名前が . で始まり、OS によって一覧に出るかどうかが変わるため、-Force を付けて常に取得し、除きます。
        return (Get-ChildItem -LiteralPath $InstallDir -Recurse -File -Force | ForEach-Object {
            $_.FullName.Substring($InstallDir.Length + 1) -replace '/', '\'
        } | Where-Object { $_ -notmatch "manifest\.json$" } | Join-SortedText)
    }

    AfterEach {
        Remove-Variable -Name DevbinTestUserEnvironment, DevbinTestRemovedPaths, DevbinTestNpmPackages -Scope Global -ErrorAction SilentlyContinue
    }

    It "記録したファイルを削除し、ほかの部品の記録にもあるファイルと記録にないファイルを残す" {
        $installDir = New-TestInstallDir -Files @("old.dll", "shared.dll", "old[1].txt", "sub\a.txt", "user.txt")
        try {
            Register-TestEnvironmentMock
            $manifest = New-TestManifest -Components @{
                old = (New-TestManifestEntry -Files @("old.dll", "shared.dll", "old[1].txt", "sub\a.txt", "already-gone.dll"))
                app = (New-TestManifestEntry -Files @("shared.dll"))
            }

            Remove-RetiredComponent -ShortName "old" -Packages @() -InstallDir $installDir -Manifest $manifest | Should Be $true

            Get-TestFileList -InstallDir $installDir | Should Be "shared.dll,user.txt"
            Test-Path (Join-Path $installDir "sub") | Should Be $false
            (@($manifest.components.Keys) -join ",") | Should Be "app"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "ディレクトリだけを記録した部品は、配下にあるほかの部品のファイルを残して削除する" {
        $installDir = New-TestInstallDir -Files @("tools\old.exe", "tools\lib\old.dll", "tools\Scripts\app.exe", "tools\nested\x.txt")
        try {
            Register-TestEnvironmentMock
            $manifest = New-TestManifest -Components @{
                old    = (New-TestManifestEntry -Files @("tools"))
                app    = (New-TestManifestEntry -Files @("tools\Scripts\app.exe"))
                nested = (New-TestManifestEntry -Files @("tools\nested"))
            }

            Remove-RetiredComponent -ShortName "old" -Packages @() -InstallDir $installDir -Manifest $manifest | Should Be $true
            Get-TestFileList -InstallDir $installDir | Should Be "tools\Scripts\app.exe,tools\nested\x.txt"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "値が記録のままで、ほかの部品の記録にない環境変数だけを削除する" {
        $installDir = New-TestDirectory
        try {
            Register-TestEnvironmentMock -UserEnvironment @{ OWN = "1"; CHANGED = "user"; SHARED = "1" }
            $manifest = New-TestManifest -Components @{
                old = (New-TestManifestEntry -EnvVars @{ OWN = "1"; CHANGED = "1"; SHARED = "1" })
                app = (New-TestManifestEntry -EnvVars @{ SHARED = "1" })
            }

            Remove-RetiredComponent -ShortName "old" -Packages @() -InstallDir $installDir -Manifest $manifest | Should Be $true

            [string]$global:DevbinTestUserEnvironment["OWN"] | Should Be ""
            $global:DevbinTestUserEnvironment["CHANGED"] | Should Be "user"
            $global:DevbinTestUserEnvironment["SHARED"] | Should Be "1"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "部品が加えたフォルダーを PATH から外し、ほかの部品も使うフォルダーを残す" {
        $installDir = New-TestDirectory
        try {
            Register-TestEnvironmentMock
            $manifest = New-TestManifest -Components @{
                old = (New-TestManifestEntry -PathDirs @("old\bin", "common"))
                app = (New-TestManifestEntry -PathDirs @("Common"))
            }

            Remove-RetiredComponent -ShortName "old" -Packages @() -InstallDir $installDir -Manifest $manifest | Should Be $true

            ($global:DevbinTestRemovedPaths -join ",") | Should Be (Join-Path $installDir "old\bin")
            Assert-MockCalled Sync-ComponentManagerPath -ModuleName Devbin -Scope It -Times 1 -Exactly
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "npm で導入した部品は、ほかの部品の記録にないパッケージを npm uninstall -g で削除する" {
        $installDir = New-TestInstallDir -Files @("node_modules\@scope\old\package.json", "node_modules\shared\package.json")
        try {
            Register-TestEnvironmentMock
            Mock Uninstall-NpmGlobalPackages -ModuleName Devbin {
                $global:DevbinTestNpmPackages = $PackageNames -join ","
                Remove-Item -LiteralPath (Join-Path $BinDir "node_modules\@scope\old") -Recurse -Force
                return $true
            }
            $manifest = New-TestManifest -Components @{
                old = (New-TestManifestEntry -ArchiveFile "(npm install -g)" -Files @("node_modules\@scope\old", "node_modules\shared"))
                app = (New-TestManifestEntry -ArchiveFile "(npm install -g)" -Files @("node_modules\shared"))
            }

            Remove-RetiredComponent -ShortName "old" -Packages @() -InstallDir $installDir -Manifest $manifest | Should Be $true

            $global:DevbinTestNpmPackages | Should Be "@scope/old"
            Get-TestFileList -InstallDir $installDir | Should Be "node_modules\shared\package.json"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "ファイルの記録がない部品は、ファイルを変更せずに登録を解除する" {
        $installDir = New-TestInstallDir -Files @("old.exe")
        try {
            Register-TestEnvironmentMock
            $manifest = New-TestManifest -Components @{ old = (New-TestManifestEntry -Files @()) }

            Remove-RetiredComponent -ShortName "old" -Packages @() -InstallDir $installDir -Manifest $manifest | Should Be $true

            $manifest.components.Count | Should Be 0
            Get-TestFileList -InstallDir $installDir | Should Be "old.exe"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    # Remove-Item のモックが、ほかの検査へ影響しないように分けます。
    Context "ファイルを削除できない場合" {

        It "ファイルが残れば false を返し、記録と環境変数を残す" {
            $installDir = New-TestInstallDir -Files @("old.dll")
            try {
                Register-TestEnvironmentMock -UserEnvironment @{ OLD_HOME = "value" }
                Mock Remove-FileWithRetry -ModuleName Devbin { throw "The process cannot access the file" }
                $manifest = New-TestManifest -Components @{ old = (New-TestManifestEntry -Files @("old.dll") -EnvVars @{ OLD_HOME = "value" }) }

                Remove-RetiredComponent -ShortName "old" -Packages @() -InstallDir $installDir -Manifest $manifest | Should Be $false

                $manifest.components.ContainsKey("old") | Should Be $true
                $global:DevbinTestUserEnvironment["OLD_HOME"] | Should Be "value"
            } finally {
                Remove-TestDirectory -Path $installDir
            }
        }
    }
}

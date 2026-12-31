# ComponentInstall.Tests.ps1
# Install モジュールのコンポーネントインストールおよびアンインストール処理のテスト
# 実ファイル操作は一時ディレクトリ内に限定し、外部通信およびユーザー環境の変更は行いません。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Get-ComponentEnvVarValues" {

    It "相対値は InstallDir 基準の絶対パスにする" {
        $pkg = New-TestPackage -ShortName "tool" -Extra @{ EnvVars = @{ TOOL_HOME = "tool" } }
        $values = Get-ComponentEnvVarValues -InstallDir "C:\bin" -PackageConfig $pkg

        $values["TOOL_HOME"] | Should Be "C:\bin\tool"
    }

    It "空文字は InstallDir そのものを指す" {
        $pkg = New-TestPackage -ShortName "tool" -Extra @{ EnvVars = @{ TOOL_HOME = "" } }
        $values = Get-ComponentEnvVarValues -InstallDir "C:\bin" -PackageConfig $pkg

        $values["TOOL_HOME"] | Should Be "C:\bin"
    }

    It "EnvVarIsLiteral に挙げた項目はそのまま使う" {
        $pkg = New-TestPackage -ShortName "tool" -Extra @{
            EnvVars         = @{ TOOL_OPTS = "--flag" }
            EnvVarIsLiteral = @("TOOL_OPTS")
        }
        $values = Get-ComponentEnvVarValues -InstallDir "C:\bin" -PackageConfig $pkg

        $values["TOOL_OPTS"] | Should Be "--flag"
    }

    It "EnvVars がなければ空を返す" {
        $pkg = New-TestPackage -ShortName "tool"
        $values = Get-ComponentEnvVarValues -InstallDir "C:\bin" -PackageConfig $pkg

        $values.Count | Should Be 0
    }
}

Describe "Test-ComponentUsesEdge" {

    It "Browser = Edge のときだけ true を返す" {
        (Test-ComponentUsesEdge -PackageConfig (New-TestPackage -ShortName "a" -Extra @{ Browser = "Edge" })) | Should Be $true
        (Test-ComponentUsesEdge -PackageConfig (New-TestPackage -ShortName "b")) | Should Be $false
    }
}

Describe "Get-OtherComponentFiles" {

    It "対象コンポーネント自身のファイルは含めない" {
        $manifest = New-TestManifest -Components @{
            "a" = (New-TestManifestEntry -Files @("a.exe", "shared.dll"))
            "b" = (New-TestManifestEntry -Files @("b.exe", "shared.dll"))
        }
        $others = Get-OtherComponentFiles -Manifest $manifest -ShortName "a"

        $others.ContainsKey("a.exe") | Should Be $false
        $others.ContainsKey("b.exe") | Should Be $true
        $others.ContainsKey("shared.dll") | Should Be $true
    }

    It "空白のみの項目は無視する" {
        $manifest = New-TestManifest -Components @{
            "b" = (New-TestManifestEntry -Files @("b.exe", " "))
        }
        $others = Get-OtherComponentFiles -Manifest $manifest -ShortName "a"

        $others.Count | Should Be 1
    }
}

Describe "Get-ComponentRootDirectories" {

    It "先頭のディレクトリ名を重複なく返す" {
        $roots = @(Get-ComponentRootDirectories -Paths @("jdk-21\bin\java.exe", "jdk-21\lib\x.jar", "node\node.exe"))

        ($roots -join ",") | Should Be "jdk-21,node"
    }

    It "区切り文字はどちらでも扱える" {
        $roots = @(Get-ComponentRootDirectories -Paths @("cmake/bin/cmake.exe"))

        ($roots -join ",") | Should Be "cmake"
    }

    It "空の一覧では何も返さない" {
        $roots = @(Get-ComponentRootDirectories -Paths @())

        $roots.Count | Should Be 0
    }
}

Describe "Get-ComponentCleanupFiles" {

    It "CleanupPatterns に一致するファイルだけを返す" {
        $installDir = New-TestDirectory
        try {
            foreach ($name in @("app.exe", "app.exe.old-1-2", "app.exe.old-3-4", "other.exe")) {
                New-Item -ItemType File -Path (Join-Path $installDir $name) -Force | Out-Null
            }
            $pkg = New-TestPackage -ShortName "app" -Extra @{ CleanupPatterns = @("app.exe.old-*") }
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Files @("app.exe")) }

            $files = @(Get-ComponentCleanupFiles -ShortName "app" -PackageConfig $pkg -InstallDir $installDir -Manifest $manifest)

            ($files | Join-SortedText) | Should Be "app.exe.old-1-2,app.exe.old-3-4"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "他コンポーネントが記録しているファイルは返さない" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe.old-1-2") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "app" -Extra @{ CleanupPatterns = @("app.exe.old-*") }
            $manifest = New-TestManifest -Components @{ other = (New-TestManifestEntry -Files @("app.exe.old-1-2")) }

            @(Get-ComponentCleanupFiles -ShortName "app" -PackageConfig $pkg -InstallDir $installDir -Manifest $manifest).Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "アンインストール時のファイル削除で CleanupPatterns も削除する" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe.old-1-2") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "app" -Extra @{ CleanupPatterns = @("app.exe.old-*") }
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Files @("app.exe")) }

            Remove-ComponentInstalledFiles -ShortName "app" -PackageConfig $pkg -InstallDir $installDir -Manifest $manifest -Files @("app.exe") | Out-Null

            @(Get-ChildItem -LiteralPath $installDir).Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "Test-FileInUse" {

    It "共有違反だけを使用中とし、包まれた例外もたどる" {
        InModuleScope Devbin {
            # ERROR_SHARING_VIOLATION (32)、ERROR_LOCK_VIOLATION (33)、ERROR_ACCESS_DENIED (5) の HRESULT
            $sharing = New-Object System.IO.IOException("使用中", 0x80070020)
            Test-SharingViolation -Exception $sharing | Should Be $true
            Test-SharingViolation -Exception (New-Object System.InvalidOperationException("包んだ例外", $sharing)) | Should Be $true
            Test-SharingViolation -Exception (New-Object System.IO.IOException("ロック", 0x80070021)) | Should Be $false
            Test-SharingViolation -Exception (New-Object System.UnauthorizedAccessException("拒否")) | Should Be $false
        }
    }

    It "アクセス拒否を含める判定は、例外の文の言語に関係なく、種類と HRESULT で行う" {
        InModuleScope Devbin {
            $messages = @("パス 'C:\bin\node.exe' へのアクセスが拒否されました。", "Access to the path 'C:\bin\node.exe' is denied.", "?")
            foreach ($message in $messages) {
                $denied = New-Object System.UnauthorizedAccessException($message)
                $expected = [ordered]@{
                    "exe"     = $denied
                    "wrapped" = (New-Object System.InvalidOperationException("包んだ例外", $denied))
                    "sharing" = (New-Object System.IO.IOException($message, 0x80070020))
                    # Directory.Delete がアクセス拒否で返す例外 (COR_E_IO)
                    "folder"  = (New-Object System.IO.IOException($message))
                }
                foreach ($name in $expected.Keys) {
                    "$name $(Test-SharingViolation -Exception $expected[$name] -IncludeAccessDenied)" | Should Be "$name True"
                }
                # ERROR_DIR_NOT_EMPTY (145)
                Test-SharingViolation -Exception (New-Object System.IO.IOException($message, 0x80070091)) -IncludeAccessDenied | Should Be $false
                Test-SharingViolation -Exception (New-Object System.InvalidOperationException($message)) -IncludeAccessDenied | Should Be $false
            }
        }
    }

    It "使用中でないファイル、読み取り専用のファイル、ないファイルは使用中とせず、中身と日時を変えない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $dir = New-TestDirectory
            try {
                $path = Join-Path $dir "[.exe"
                [System.IO.File]::WriteAllText($path, "content")
                $timestamp = [DateTime]::SpecifyKind([DateTime]"2020-01-02T03:04:05", "Utc")
                [System.IO.File]::SetLastWriteTimeUtc($path, $timestamp)
                Test-FileInUse -Path $path | Should Be $false
                [System.IO.File]::ReadAllText($path) | Should Be "content"
                [System.IO.File]::GetLastWriteTimeUtc($path) | Should Be $timestamp

                [System.IO.File]::SetAttributes($path, [System.IO.FileAttributes]::ReadOnly)
                Test-FileInUse -Path $path | Should Be $false
                [System.IO.File]::SetAttributes($path, [System.IO.FileAttributes]::Normal)
                Test-FileInUse -Path (Join-Path $dir "missing.exe") | Should Be $false
            } finally {
                Remove-TestDirectory -Path $dir
            }
        }
    }
}

Describe "HOME 配下へ導入するコンポーネント (InstallRoot = Home)" {

    It "状態は HOME を基準に DetectFiles で判定する" {
        $installDir = New-TestDirectory
        $homeDir = New-TestDirectory
        try {
            $global:DevbinTestHomeDir = $homeDir
            Mock Get-DevbinHomeDirectory -ModuleName Devbin { $global:DevbinTestHomeDir }
            $pkg = New-TestPackage -ShortName "app" -DetectFiles @(".local\bin\app.exe") -Extra @{ InstallRoot = "Home"; SelfUpdating = $true }
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Files @()) }

            Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $pkg | Should Be "Broken"

            New-Item -ItemType File -Path (Join-Path $homeDir ".local\bin\app.exe") -Force | Out-Null
            Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $pkg | Should Be "Installed"
            # Legacy は devbin-win の配下 (bin) にだけ適用します。公式の導入先にある未登録のものは、メニューで External として扱います。
            Get-ComponentStatus -Manifest (New-TestManifest) -InstallDir $installDir -PackageConfig $pkg | Should Be "NotInstalled"
            $global:DevbinTestVersionPathParams = @{ InstallDir = $installDir; PackageConfig = $pkg }
            $versionPath = InModuleScope Devbin { Get-SelfUpdatingVersionPath @global:DevbinTestVersionPathParams }
            $versionPath | Should Be (Join-Path $homeDir ".local\bin\app.exe")
        } finally {
            Remove-Variable -Name DevbinTestVersionPathParams, DevbinTestHomeDir -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $installDir
            Remove-TestDirectory -Path $homeDir
        }
    }

    It "削除は DetectFiles と CleanupPatterns のファイルだけで、共有ディレクトリは残す" {
        $installDir = New-TestDirectory
        $homeDir = New-TestDirectory
        try {
            $global:DevbinTestHomeDir = $homeDir
            Mock Get-DevbinHomeDirectory -ModuleName Devbin { $global:DevbinTestHomeDir }
            foreach ($relative in @(".local\bin\app.exe", ".local\bin\other.exe", ".local\share\app\versions\1.0.0", ".local\share\other\data.txt")) {
                New-Item -ItemType File -Path (Join-Path $homeDir $relative) -Force | Out-Null
            }
            $pkg = New-TestPackage -ShortName "app" -DetectFiles @(".local\bin\app.exe") -Extra @{
                InstallRoot     = "Home"
                CleanupPatterns = @(".local\share\app\versions\*")
            }
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Files @()) }

            Remove-ComponentInstalledFiles -ShortName "app" -PackageConfig $pkg -InstallDir $installDir -Manifest $manifest -Files @() | Out-Null

            Test-Path (Join-Path $homeDir ".local\bin\app.exe") | Should Be $false
            Test-Path (Join-Path $homeDir ".local\share\app\versions\1.0.0") | Should Be $false
            Test-Path (Join-Path $homeDir ".local\bin\other.exe") | Should Be $true
            Test-Path (Join-Path $homeDir ".local\share\other\data.txt") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $installDir
            Remove-TestDirectory -Path $homeDir
        }
    }
}

Describe "Remove-ComponentInstalledFiles のルート ディレクトリの片付け" {

    It "記録にないファイルが残るルート ディレクトリは削除しない" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "node.exe") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $installDir "node_modules\npm") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $installDir "node_modules\npm\index.js") -Force | Out-Null
            # 利用者が npm -g で導入し、どのコンポーネントの記録にもないパッケージ
            New-Item -ItemType Directory -Path (Join-Path $installDir "node_modules\user-tool") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $installDir "node_modules\user-tool\index.js") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "nodejs"
            $files = @("node.exe", "node_modules\npm\index.js")
            $manifest = New-TestManifest -Components @{ nodejs = (New-TestManifestEntry -Files $files) }

            Remove-ComponentInstalledFiles -ShortName "nodejs" -PackageConfig $pkg -InstallDir $installDir -Manifest $manifest -Files $files | Out-Null

            (Test-Path (Join-Path $installDir "node_modules\npm\index.js")) | Should Be $false
            (Test-Path (Join-Path $installDir "node_modules\user-tool\index.js")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "ファイルが残らなかったルート ディレクトリは、空の配下ごと削除する" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $installDir "jdk-21\bin") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $installDir "jdk-21\bin\java.exe") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "jdk"
            $files = @("jdk-21\bin\java.exe")
            $manifest = New-TestManifest -Components @{ jdk = (New-TestManifestEntry -Files $files) }

            Remove-ComponentInstalledFiles -ShortName "jdk" -PackageConfig $pkg -InstallDir $installDir -Manifest $manifest -Files $files | Out-Null

            (Test-Path (Join-Path $installDir "jdk-21")) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "ファイル一覧のないレガシー導入は、DetectFiles のルート ディレクトリごと削除する" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $installDir "graphviz") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $installDir "graphviz\dot.exe") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $installDir "graphviz\cgraph.dll") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "graphviz" -DetectFiles @("graphviz\dot.exe")
            $manifest = New-TestManifest -Components @{ graphviz = (New-TestManifestEntry -Files @()) }

            Remove-ComponentInstalledFiles -ShortName "graphviz" -PackageConfig $pkg -InstallDir $installDir -Manifest $manifest -Files @() | Out-Null

            (Test-Path (Join-Path $installDir "graphviz")) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "bin に利用者のファイルやリンクがある場合の更新と削除" {

    function New-TestUserFixture {
        $root = New-TestDirectory
        $installDir = Join-Path $root "bin"
        New-Item -ItemType Directory -Path $installDir, (Join-Path $root "packages"), (Join-Path $root "project") -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $root "project\user.js") | Out-Null
        return @{ Root = $root; InstallDir = $installDir; ScriptDir = (Join-Path $root "subscripts") }
    }

    function New-TestFiles {
        param([string]$Directory, [string[]]$Names)
        foreach ($name in $Names) { New-Item -ItemType File -Path (Join-Path $Directory $name) -Force | Out-Null }
    }

    function Get-TestFileList {
        param([string]$Path)
        return ((Get-DirectorySnapshot -InstallDir $Path).Keys | ForEach-Object { $_ -replace '/', '\' } | Join-SortedText)
    }

    # 配置を bin の直下から cmake フォルダーへ変えた部品です。
    function New-TestCMakePackage {
        param([string]$Version)
        return (New-TestPackage -ShortName "cmake" -Version $Version -PathDirs @("cmake\bin") -DetectFiles @("cmake\bin\cmake.exe") -Extra @{
            ExtractStrategy = "SubdirectoryToTarget"; ExtractPath = ""; TargetDirectory = "cmake"; ArchivePattern = "^cmake-$Version\.zip$"
        })
    }

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }
    Mock Remove-DevbinComponentStorage -ModuleName Devbin { @() }

    It "旧配置からの更新で、利用者のフォルダーのファイルを残し、古いファイルを消す。次の更新と削除でも残す" {
        $fixture = New-TestUserFixture
        try {
            $installDir = $fixture.InstallDir
            New-TestFiles -Directory $installDir -Names @("cmake.exe", "ctest.exe", "cmake\my\toolchain.cmake")
            New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries @("cmake-2\bin\cmake.exe", "cmake-2\share\old.cmake")
            New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-3.0.0.zip") -Entries @("cmake-3\bin\cmake.exe", "cmake-3\share\new.cmake")
            $manifest = New-TestManifest -Components @{ cmake = (New-TestManifestEntry -Files @("cmake.exe", "ctest.exe")) }
            $common = @{ ShortName = "cmake"; InstallDir = $installDir; ScriptDir = $fixture.ScriptDir; Manifest = $manifest }

            Update-Component @common -Packages @((New-TestCMakePackage -Version "2.0.0")) | Should Be $true
            Get-TestFileList -Path $installDir | Should Be "cmake\bin\cmake.exe,cmake\my\toolchain.cmake,cmake\share\old.cmake"

            Update-Component @common -Packages @((New-TestCMakePackage -Version "3.0.0")) | Should Be $true
            Get-TestFileList -Path $installDir | Should Be "cmake\bin\cmake.exe,cmake\my\toolchain.cmake,cmake\share\new.cmake"

            Uninstall-Component @common -Packages @((New-TestCMakePackage -Version "3.0.0")) -Force | Should Be $true
            Get-TestFileList -Path $installDir | Should Be "cmake\my\toolchain.cmake"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "利用者のファイルがなければ、フォルダーを記録し、後から増えたファイルもフォルダーごと消す" {
        $fixture = New-TestUserFixture
        try {
            New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries @("cmake-2\bin\cmake.exe", "cmake-2\share\old.cmake")
            $manifest = New-TestManifest
            $common = @{ ShortName = "cmake"; Packages = @((New-TestCMakePackage -Version "2.0.0")); InstallDir = $fixture.InstallDir; ScriptDir = $fixture.ScriptDir; Manifest = $manifest }
            Install-Component @common | Should Be $true
            ($manifest.components["cmake"].files -join ",") | Should Be "cmake"

            New-TestFiles -Directory $fixture.InstallDir -Names @("cmake\cache.txt")
            Uninstall-Component @common -Force | Should Be $true
            Test-Path (Join-Path $fixture.InstallDir "cmake") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    # 空のフォルダーを調べるテストで使います。
    $emptyEntries = @("cmake-2\bin\cmake.exe", "cmake-2\bin\empty\", "cmake-2\plugins\exporter\", "cmake-2\plugins\other\deep\")

    function Get-TestDirectoryList {
        param([string]$Path)
        $rootPath = (Get-Item -LiteralPath $Path).FullName
        return (Get-ChildItem -LiteralPath $rootPath -Recurse -Directory -Force | ForEach-Object { $_.FullName.Substring($rootPath.Length + 1) -replace '/', '\' } | Join-SortedText)
    }

    It "空のフォルダーを記録し、更新で作り直し、選択を外すか廃止すると残さない。前からあったフォルダーは記録しない" {
        foreach ($action in @("Uninstall", "Retire")) {
            $fixture = New-TestUserFixture
            try {
                $installDir = $fixture.InstallDir
                New-TestFiles -Directory $installDir -Names @("cmake\user.txt")
                New-Item -ItemType Directory -Path (Join-Path $installDir "cmake\plugins\other") -Force | Out-Null
                New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries $emptyEntries
                $packages = @((New-TestCMakePackage -Version "2.0.0"))
                $manifest = New-TestManifest
                $common = @{ ShortName = "cmake"; InstallDir = $installDir; Manifest = $manifest }

                Install-Component @common -Packages $packages -ScriptDir $fixture.ScriptDir | Should Be $true
                $expected = "cmake\bin\empty,cmake\plugins\exporter,cmake\plugins\other\deep"
                $getRecord = { ($manifest.components["cmake"].emptyDirectories | ForEach-Object { $_ -replace '/', '\' } | Join-SortedText) }
                & $getRecord | Should Be $expected
                ($manifest.components["cmake"].files -join ",") -replace '/', '\' | Should Be "cmake\bin\cmake.exe"

                # 保存して読み戻しても同じで、更新の後も同じです。
                Write-Manifest -InstallDir $installDir -Manifest $manifest | Should Be $true
                $manifest = Read-Manifest -InstallDir $installDir
                $common.Manifest = $manifest
                & $getRecord | Should Be $expected
                Update-Component @common -Packages $packages -ScriptDir $fixture.ScriptDir | Should Be $true
                & $getRecord | Should Be $expected
                Get-TestDirectoryList -Path $installDir | Should Be "cmake,cmake\bin,cmake\bin\empty,cmake\plugins,cmake\plugins\exporter,cmake\plugins\other,cmake\plugins\other\deep"

                if ($action -eq "Uninstall") { Uninstall-Component @common -Packages $packages -Force | Should Be $true } else { Remove-RetiredComponent @common -Packages @() | Should Be $true }
                foreach ($name in $expected -split ",") { Test-Path -LiteralPath (Join-Path $installDir $name) | Should Be $false }
                Test-Path -LiteralPath (Join-Path $installDir "cmake\plugins\other") | Should Be $true
                Get-TestFileList -Path $installDir | Should Match "cmake\\user\.txt$"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "空のフォルダーに利用者かほかの部品のファイルがあれば残し、ファイルがなくなれば次の削除で取り除く" {
        $fixture = New-TestUserFixture
        try {
            $installDir = $fixture.InstallDir
            New-TestFiles -Directory $installDir -Names @("cmake\user.txt")
            New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries $emptyEntries
            $manifest = New-TestManifest
            $common = @{ ShortName = "cmake"; Packages = @((New-TestCMakePackage -Version "2.0.0")); InstallDir = $installDir; ScriptDir = $fixture.ScriptDir; Manifest = $manifest }
            Install-Component @common | Should Be $true
            New-TestFiles -Directory $installDir -Names @("cmake\plugins\exporter\mine.dll", "cmake\bin\empty\other.dll")
            $manifest.components["other"] = New-TestManifestEntry -Files @("cmake\bin\empty\other.dll")

            Update-Component @common | Should Be $true
            Remove-Item -LiteralPath (Join-Path $installDir "cmake\plugins\exporter\mine.dll")
            Uninstall-Component @common -Force | Should Be $true
            Get-TestFileList -Path $installDir | Should Be "cmake\bin\empty\other.dll,cmake\user.txt"
            Get-TestDirectoryList -Path $installDir | Should Be "cmake,cmake\bin,cmake\bin\empty"

            $manifest.components.Remove("other")
            Install-Component @common | Should Be $true
            New-TestFiles -Directory $installDir -Names @("cmake\plugins\exporter\mine.dll")
            Uninstall-Component @common -Force | Should Be $true
            Get-TestFileList -Path $installDir | Should Be "cmake\bin\empty\other.dll,cmake\plugins\exporter\mine.dll,cmake\user.txt"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "ファイルを消して空になったフォルダーだけを消し、もともと空のフォルダー、利用者のファイル、リンクは残す" {
        foreach ($action in @("Uninstall", "Retire")) {
            $fixture = New-TestUserFixture
            try {
                $installDir = $fixture.InstallDir
                New-TestFiles -Directory $installDir -Names @("cmake\Plugins\Exporter\user.dll")
                New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries @("cmake-2\bin\cmake.exe", "cmake-2\Template\a\b\c.html", "cmake-2\Template\a\d.html", "cmake-2\share\x\y.txt", "cmake-2\linked\z.txt", "cmake-2\Plugins\Exporter\Template\e.html")
                $packages = @((New-TestCMakePackage -Version "2.0.0"))
                $common = @{ ShortName = "cmake"; InstallDir = $installDir; Manifest = (New-TestManifest) }
                Install-Component @common -Packages $packages -ScriptDir $fixture.ScriptDir | Should Be $true

                New-Item -ItemType Directory -Path (Join-Path $installDir "cmake\share\mine"), (Join-Path $installDir "cmake\empty") | Out-Null
                New-TestDirectoryLink -Path (Join-Path $installDir "cmake\linked\link") -Target (Join-Path $fixture.Root "project")
                if ($action -eq "Uninstall") { Uninstall-Component @common -Packages $packages -Force | Should Be $true } else { Remove-RetiredComponent @common -Packages @() | Should Be $true }

                Get-TestFileList -Path $installDir | Should Match "^(\.devbin-manifest\.json,)?cmake\\Plugins\\Exporter\\user\.dll$"
                (@("Template", "share\x", "bin", "Plugins\Exporter\Template" | Where-Object { Test-Path -LiteralPath (Join-Path $installDir "cmake\$_") }) -join ",") | Should Be ""
                foreach ($name in @("share\mine", "empty", "linked\link\user.js")) { Test-Path -LiteralPath (Join-Path $installDir "cmake\$name") | Should Be $true }
            } finally {
                $link = Join-Path $fixture.InstallDir "cmake\linked\link"
                if (Test-Path -LiteralPath $link) { [System.IO.Directory]::Delete($link) }
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "260 文字を超えるパスでも、空になったフォルダーを残さず、中断した削除の続きでも残さない" {
        foreach ($interrupted in @($false, $true)) {
            $fixture = New-TestUserFixture
            try {
                $prefix = if ($env:OS -eq "Windows_NT") { "\\?\" } else { "" }
                $name = Join-Path (Join-Path "tool" ("d" * 100)) (Join-Path ("e" * 100) (Join-Path ("f" * 100) "long.txt"))
                $path = "$prefix$(Join-Path $fixture.InstallDir $name)"
                New-TestFiles -Directory $fixture.InstallDir -Names @("tool\user.txt")
                [System.IO.Directory]::CreateDirectory($path.Substring(0, $path.Length - 9)) | Out-Null
                if (-not $interrupted) { [System.IO.File]::WriteAllText($path, "x") }
                $manifest = New-TestManifest -Components @{ tool = (New-TestManifestEntry -Files @($name)) }
                Uninstall-Component -ShortName "tool" -Packages @((New-TestPackage -ShortName "tool")) -InstallDir $fixture.InstallDir -Manifest $manifest -Force | Should Be $true
                (@(Get-ChildItem -LiteralPath (Join-Path $fixture.InstallDir "tool") | ForEach-Object { $_.Name }) -join ",") | Should Be "user.txt"
            } finally {
                Remove-DirectoryTree -Path (Join-Path $fixture.InstallDir "tool") | Out-Null
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "ほかの部品が空のまま作ったフォルダーは、中のファイルを消して空になっても残す" {
        $fixture = New-TestUserFixture
        try {
            New-TestFiles -Directory $fixture.InstallDir -Names @("tool\tool.exe", "tool\plugins\addon\a.dll")
            $manifest = New-TestManifest -Components @{ tool = (New-TestManifestEntry -Files @("tool")); addon = (New-TestManifestEntry -Files @("tool\plugins\addon\a.dll")) }
            $manifest.components["tool"].emptyDirectories = @("tool\plugins")
            Uninstall-Component -ShortName "addon" -Packages @((New-TestPackage -ShortName "addon")) -InstallDir $fixture.InstallDir -Manifest $manifest -Force | Should Be $true
            Get-TestDirectoryList -Path $fixture.InstallDir | Should Be "tool,tool\plugins"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "空のフォルダーの項目がない記録を読み、更新で空のフォルダーを作る" {
        $fixture = New-TestUserFixture
        try {
            $installDir = $fixture.InstallDir
            New-TestFiles -Directory $installDir -Names @("cmake\bin\cmake.exe")
            New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries $emptyEntries
            $json = '{"version":1,"components":{"cmake":{"installedAt":"2026-12-29T00:00:00Z","version":"2.0.0","archiveFile":"cmake-2.0.0.zip","files":["cmake"],"pathDirs":[],"envVars":{}}}}'
            [System.IO.File]::WriteAllText((Get-ManifestPath -InstallDir $installDir), $json)
            $manifest = Read-Manifest -InstallDir $installDir
            @($manifest.components["cmake"].emptyDirectories).Count | Should Be 0
            $common = @{ ShortName = "cmake"; Packages = @((New-TestCMakePackage -Version "2.0.0")); InstallDir = $installDir; ScriptDir = $fixture.ScriptDir; Manifest = $manifest }
            Update-Component @common | Should Be $true
            Test-Path -LiteralPath (Join-Path $installDir "cmake\plugins\exporter") -PathType Container | Should Be $true
            Uninstall-Component @common -Force | Should Be $true
            Test-Path -LiteralPath (Join-Path $installDir "cmake") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "空のフォルダーの途中がリンクに置き換えられていたら、リンクの先のフォルダーを残す" {
        $fixture = New-TestUserFixture
        try {
            $installDir = $fixture.InstallDir
            New-TestFiles -Directory $installDir -Names @("cmake\user.txt")
            New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries @("cmake-2\bin\cmake.exe", "cmake-2\plugins\exporter\")
            $common = @{ ShortName = "cmake"; Packages = @((New-TestCMakePackage -Version "2.0.0")); InstallDir = $installDir; ScriptDir = $fixture.ScriptDir; Manifest = (New-TestManifest) }
            Install-Component @common | Should Be $true
            Remove-Item -LiteralPath (Join-Path $installDir "cmake\plugins") -Recurse
            New-Item -ItemType Directory -Path (Join-Path $fixture.Root "project\exporter") | Out-Null
            New-TestDirectoryLink -Path (Join-Path $installDir "cmake\plugins") -Target (Join-Path $fixture.Root "project")
            Uninstall-Component @common -Force | Should Be $true
            Test-Path -LiteralPath (Join-Path $fixture.Root "project\exporter") | Should Be $true
            Test-Path -LiteralPath (Join-Path $installDir "cmake\plugins\exporter") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "導入の前からあった同じ名前の検出用のファイルも記録し、アンインストールで残さない" {
        $fixture = New-TestUserFixture
        try {
            New-TestFiles -Directory $fixture.InstallDir -Names @("cmake\bin\cmake.exe", "cmake\user.txt")
            New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries @("cmake-2\bin\cmake.exe", "cmake-2\share\old.cmake")
            $common = @{ ShortName = "cmake"; Packages = @((New-TestCMakePackage -Version "2.0.0")); InstallDir = $fixture.InstallDir; ScriptDir = $fixture.ScriptDir; Manifest = (New-TestManifest) }
            Install-Component @common | Should Be $true
            Uninstall-Component @common -Force | Should Be $true
            Get-TestFileList -Path $fixture.InstallDir | Should Be "cmake\user.txt"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "ファイルの記録がない部品は、検出用のファイルか記録の PathDirs があるフォルダーだけを、その部品のものとする" {
        $fixture = New-TestUserFixture
        try {
            New-TestFiles -Directory $fixture.InstallDir -Names @("cmake\my\toolchain.cmake")
            foreach ($targetDirectory in @("cmake", "")) {
                $pkg = New-TestCMakePackage -Version "2.0.0"
                if (-not $targetDirectory) { $pkg.Remove("TargetDirectory") }
                $invoke = {
                    param([string[]]$PathDirs)
                    $parameters = @{ ShortName = "cmake"; PackageConfig = $pkg; InstallDir = $fixture.InstallDir; Manifest = (New-TestManifest); PathDirs = $PathDirs }
                    return (@(& (Get-Module Devbin) { param($p) Get-ComponentRemovalTargets @p } $parameters | ForEach-Object { $_.Name }) -join ",")
                }
                & $invoke @() | Should Be ""
                & $invoke @("tools") | Should Be ""
                & $invoke @("cmake\bin") | Should Be "cmake"
            }
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    foreach ($action in @("再インストール", "アンインストール")) {
        It "npm link で作ったリンクだけが残る node_modules と、リンクの先のファイルを残す ($action)" {
            $fixture = New-TestUserFixture
            try {
                $installDir = $fixture.InstallDir
                New-TestFiles -Directory $installDir -Names @("node.exe", "node_modules\npm\a.js")
                $link = Join-Path $installDir "node_modules\project"
                New-TestDirectoryLink -Path $link -Target (Join-Path $fixture.Root "project")
                New-TestArchive -Path (Join-Path $fixture.Root "packages\nodejs-1.zip") -Entries @("nodejs-1\node.exe", "nodejs-1\node_modules\npm\b.js")
                $common = @{
                    ShortName = "nodejs"; Packages = @((New-TestPackage -ShortName "nodejs" -DetectFiles @("node.exe"))); InstallDir = $installDir; ScriptDir = $fixture.ScriptDir
                    Manifest = (New-TestManifest -Components @{ nodejs = (New-TestManifestEntry -Files @("node.exe", "node_modules\npm\a.js")) })
                }
                if ($action -eq "再インストール") {
                    Update-Component @common | Should Be $true
                    ($common.Manifest.components["nodejs"].files | ForEach-Object { $_ -replace '/', '\' } | Join-SortedText) | Should Be "node.exe,node_modules\npm\b.js"
                } else {
                    Uninstall-Component @common -Force | Should Be $true
                }
                Test-Path -LiteralPath (Join-Path $link "user.js") | Should Be $true
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "記録したフォルダー自体がリンクなら、リンクだけを取り除く" {
        $fixture = New-TestUserFixture
        try {
            $link = Join-Path $fixture.InstallDir "tool"
            New-TestDirectoryLink -Path $link -Target (Join-Path $fixture.Root "project")
            $pkg = New-TestPackage -ShortName "tool" -DetectFiles @("tool\user.js") -Extra @{ TargetDirectory = "tool" }
            Remove-ComponentInstalledFiles -ShortName "tool" -PackageConfig $pkg -InstallDir $fixture.InstallDir -Manifest (New-TestManifest) `
                -Files @("tool") | Should Be $true
            Test-Path -LiteralPath $link | Should Be $false
            Test-Path -LiteralPath (Join-Path $fixture.Root "project\user.js") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "npm を使わずにパッケージを削除する場合も、リンクの先のファイルを残す" {
        $fixture = New-TestUserFixture
        try {
            $link = Join-Path $fixture.InstallDir "node_modules\project"
            New-TestDirectoryLink -Path $link -Target (Join-Path $fixture.Root "project")
            $global:DevbinTestBinDir = $fixture.InstallDir
            InModuleScope DevbinNpm { Remove-NpmGlobalPackageFiles -BinDir $global:DevbinTestBinDir -PackageName "project" }
            Test-Path -LiteralPath $link | Should Be $false
            Test-Path -LiteralPath (Join-Path $fixture.Root "project\user.js") | Should Be $true
        } finally {
            Remove-Variable -Name DevbinTestBinDir -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "bin の中のフォルダーを、リンクを考えない Remove-Item -Recurse で削除しない" {
        # 一時フォルダー、packages の中のキャッシュ、bin の外の vswhere の登録だけに使います。
        $allowed = @("ArchiveExtraction.ps1", "InstallerStrategy.ps1", "NpmCacheBuild.ps1", "NpmGlobalPackages.ps1", "PipCache.ps1", "TempDirectory.ps1", "Vswhere.ps1", "python-setup.ps1")
        $hits = @(Get-ChildItem (Get-DevbinSubscriptsDir) -Recurse -File -Include *.ps1, *.psm1 | ForEach-Object {
            Select-String -LiteralPath $_.FullName -Pattern 'Remove-Item\b.*-Recurse' |
                Where-Object { $allowed -notcontains $_.Filename -or $_.Line -match '\$(targetPath|packageDirectory|InstallDir|BinDir)\b' } |
                ForEach-Object { "$($_.Filename):$($_.LineNumber)" }
        })
        ($hits -join ",") | Should Be ""
    }

    Context "導入の途中で失敗した場合" {
        It "作った空のフォルダーを残さず、前からあったフォルダーと利用者のファイルを残す" {
            Mock Copy-ComponentFile -ModuleName Devbin { throw "コピーの失敗" }
            $fixture = New-TestUserFixture
            try {
                $installDir = $fixture.InstallDir
                New-TestFiles -Directory $installDir -Names @("cmake\user.txt")
                New-Item -ItemType Directory -Path (Join-Path $installDir "cmake\plugins\other") -Force | Out-Null
                New-TestArchive -Path (Join-Path $fixture.Root "packages\cmake-2.0.0.zip") -Entries $emptyEntries
                $manifest = New-TestManifest
                Install-Component -ShortName "cmake" -Packages @((New-TestCMakePackage -Version "2.0.0")) -InstallDir $installDir -ScriptDir $fixture.ScriptDir -Manifest $manifest | Should Be $false
                Get-TestFileList -Path (Join-Path $installDir "cmake") | Should Be "user.txt"
                Get-TestDirectoryList -Path $installDir | Should Be "cmake,cmake\bin,cmake\plugins,cmake\plugins\other"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }
}

Describe "部品のファイルの場所が、bin の中のリンクの先になる場合" {

    # リンクの種類。Windows のシンボリック リンクは、作成に権限が要るため、作成できる場合だけ確かめます。
    $linkTypes = @("SymbolicLink")
    if ($env:OS -eq "Windows_NT") {
        $linkTypes = @("Junction")
        $probeRoot = New-TestDirectory
        try {
            New-Item -ItemType SymbolicLink -Path (Join-Path $probeRoot "link") -Value $probeRoot -ErrorAction Stop | Out-Null
            $linkTypes += "SymbolicLink"
        } catch {
            Write-Verbose "シンボリック リンクを作成できないため、ジャンクションだけを確かめます: $($_.Exception.Message)"
        } finally {
            if (Test-Path -LiteralPath (Join-Path $probeRoot "link")) { [System.IO.Directory]::Delete((Join-Path $probeRoot "link")) }
            Remove-TestDirectory -Path $probeRoot
        }
    }

    # 部品 tool の配布物と、利用者のフォルダー project を用意します。利用者のファイルは、部品のファイルと同じ名前で、中身だけが違います。
    function New-TestLinkFixture {
        param([hashtable]$Extra = @{}, [string[]]$DetectFiles = @("tool.exe"), [string[]]$Entries, [string[]]$RecordedFiles = @())

        $root = New-TestDirectory
        $installDir = Join-Path $root "bin"
        New-Item -ItemType Directory -Path $installDir, (Join-Path $root "packages") -Force | Out-Null
        foreach ($name in @("a.txt", "bin\tool.exe", "tool.exe", "a.js")) {
            New-Item -ItemType File -Path (Join-Path $root "project\$name") -Value "user" -Force | Out-Null
        }
        New-TestArchive -Path (Join-Path $root "packages\tool-1.zip") -Entries $Entries
        New-Item -ItemType File -Path (Join-Path $root "subscripts\config\templates\setup.ps1") -Value "exit 1" -Force | Out-Null
        $manifest = New-TestManifest -Components $(if ($RecordedFiles.Count -gt 0) { @{ tool = (New-TestManifestEntry -Files $RecordedFiles) } } else { @{} })
        Write-Manifest -InstallDir $installDir -Manifest $manifest | Out-Null
        return @{
            Root = $root; InstallDir = $installDir; Manifest = $manifest
            Packages = @((New-TestPackage -ShortName "tool" -DetectFiles $DetectFiles -Extra $Extra))
        }
    }

    function New-TestLink {
        param([hashtable]$Fixture, [string]$Name, [string]$LinkType)
        $path = Join-Path $Fixture.InstallDir $Name
        New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null
        New-Item -ItemType $LinkType -Path $path -Value (Join-Path $Fixture.Root "project") | Out-Null
    }

    function Invoke-TestLinkPlan {
        param([hashtable]$Fixture, [string]$Action, [string]$InstallDir = $Fixture.InstallDir)
        $plan = [PSCustomObject]@{ Success = $true; Errors = @(); IsEmpty = $false; Retire = @(); Install = @(); Reinstall = @(); Uninstall = @(); Forget = @() }
        $plan.$Action = @([PSCustomObject]@{ Action = $Action; ShortName = "tool"; Name = "Tool"; IsLegacy = $false })
        $packages = @(if ($Action -ne "Retire") { $Fixture.Packages })
        return Invoke-ComponentChangePlan -Plan $plan -Packages $packages -InstallDir $InstallDir -ScriptDir (Join-Path $Fixture.Root "subscripts") -Manifest $Fixture.Manifest
    }

    function Get-TestLinkResult {
        param([PSCustomObject]$Outcome)
        return "$([bool]$Outcome.NotStarted):" + ((@($Outcome.LinkedPaths | Where-Object { $_ } | ForEach-Object { "$($_.Name)=$($_.Item -replace '/', '\')" }) + @($Outcome.Results | ForEach-Object { $_.Status })) -join ",")
    }

    function Get-TestTreeText {
        param([string]$Path)
        return (@(Get-ChildItem -LiteralPath $Path -Recurse -File -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName)=$(Get-Content -LiteralPath $_.FullName -Raw)" }) -join "`n")
    }

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }

    $standardEntries = @("tool-1\tool.exe", "tool-1\share\a.txt")
    $nodeEntries = @("tool-1\tool.exe", "tool-1\node_modules\npm\a.js")
    $directoryPackage = @{ ExtractStrategy = "SubdirectoryToTarget"; ExtractPath = ""; TargetDirectory = "tool" }
    $directoryEntries = @("tool-1\bin\tool.exe", "tool-1\a.txt")
    $cases = @(
        @{ Name = "記録したファイルの途中"; Link = "share"; Actions = @("Reinstall", "Uninstall", "Retire"); Fixture = @{ Entries = $standardEntries; RecordedFiles = @("tool.exe", "share\a.txt") } }
        @{ Name = "導入後の設定が失敗する部品"; Link = "share"; Actions = @("Reinstall"); Fixture = @{ Entries = $standardEntries; RecordedFiles = @("tool.exe", "share\a.txt"); Extra = @{ PostSetupScript = "setup.ps1" } } }
        @{ Name = "これから置くファイルの途中"; Link = "share"; Actions = @("Install"); Fixture = @{ Entries = $standardEntries } }
        @{ Name = "これから作る空のフォルダーの途中"; Link = "plugins"; Actions = @("Install", "Reinstall"); Fixture = @{ Entries = @("tool-1\tool.exe", "tool-1\plugins\exporter\"); RecordedFiles = @("tool.exe") } }
        @{ Name = "これから作る空のフォルダー自体"; Link = "plugins\exporter"; Actions = @("Reinstall"); Fixture = @{ Entries = @("tool-1\tool.exe", "tool-1\plugins\exporter\"); RecordedFiles = @("tool.exe") } }
        @{ Name = "新しい版だけが置くファイルの途中"; Link = "share"; Actions = @("Reinstall"); Fixture = @{ Entries = $standardEntries; RecordedFiles = @("tool.exe") } }
        @{ Name = "部品のフォルダー"; Link = "tool"; Actions = @("Install"); Fixture = @{ Entries = $directoryEntries; Extra = $directoryPackage; DetectFiles = @("tool\bin\tool.exe") } }
        @{ Name = "部品のフォルダーの中で、記録したファイルの途中"; Link = "tool\bin"; Actions = @("Reinstall", "Uninstall"); Fixture = @{ Entries = $directoryEntries; Extra = $directoryPackage; DetectFiles = @("tool\bin\tool.exe"); RecordedFiles = @("tool\bin\tool.exe", "tool\a.txt") } }
        @{ Name = "node_modules のパッケージ"; Link = "node_modules\npm"; Actions = @("Reinstall", "Uninstall"); Fixture = @{ Entries = $nodeEntries; RecordedFiles = @("tool.exe", "node_modules\npm\a.js") } }
        @{ Name = "まだ記録のない node_modules のパッケージ"; Link = "node_modules\npm"; Actions = @("Install"); Fixture = @{ Entries = $nodeEntries } }
    )

    foreach ($linkType in $linkTypes) {
        foreach ($case in $cases) {
            foreach ($action in $case.Actions) {
                It "リンクの場所と先を示し、何も変えない ($($case.Name)、$action、$linkType)" {
                    $fixtureParameters = $case.Fixture
                    $fixture = New-TestLinkFixture @fixtureParameters
                    try {
                        New-TestLink -Fixture $fixture -Name $case.Link -LinkType $linkType
                        if ($action -ne "Install") { New-Item -ItemType File -Path (Join-Path $fixture.InstallDir "tool.exe") -Value "old" | Out-Null }
                        $before = Get-TestTreeText -Path $fixture.Root

                        $outcome = Invoke-TestLinkPlan -Fixture $fixture -Action $action

                        Get-TestLinkResult -Outcome $outcome | Should Be "True:Tool=$($case.Link)"
                        $outcome.LinkedPaths[0].Target.TrimEnd('\', '/') | Should Be (Join-Path $fixture.Root "project")
                        Get-TestTreeText -Path $fixture.Root | Should Be $before
                        Test-Path -LiteralPath (Join-Path $fixture.InstallDir $case.Link) | Should Be $true
                    } finally {
                        Remove-TestDirectory -Path $fixture.Root
                    }
                }
            }
        }

        It "記録したフォルダー自体か、その中がリンクなら、リンクだけを取り除き、同じ場所の新しいフォルダーへ置く ($linkType)" {
            foreach ($link in @("tool", "tool\bin")) {
                $fixture = New-TestLinkFixture -Entries $directoryEntries -Extra $directoryPackage -DetectFiles @("tool\bin\tool.exe") -RecordedFiles @("tool")
                try {
                    New-TestLink -Fixture $fixture -Name $link -LinkType $linkType
                    $before = Get-TestTreeText -Path (Join-Path $fixture.Root "project")
                    Get-TestLinkResult -Outcome (Invoke-TestLinkPlan -Fixture $fixture -Action "Reinstall") | Should Be "False:Reinstalled"
                    Get-TestTreeText -Path (Join-Path $fixture.Root "project") | Should Be $before
                    ((Get-Item -LiteralPath (Join-Path $fixture.InstallDir $link) -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0 | Should Be $true
                    Get-Content -LiteralPath (Join-Path $fixture.InstallDir "tool\bin\tool.exe") | Should Not Be "user"

                    Get-TestLinkResult -Outcome (Invoke-TestLinkPlan -Fixture $fixture -Action "Uninstall") | Should Be "False:Uninstalled"
                    Get-TestTreeText -Path (Join-Path $fixture.Root "project") | Should Be $before
                } finally {
                    Remove-TestDirectory -Path $fixture.Root
                }
            }
        }

        It "部品のファイルと重ならないリンクと、bin 自体のリンクは、操作を妨げない ($linkType)" {
            $fixture = New-TestLinkFixture -Entries $nodeEntries
            try {
                New-TestLink -Fixture $fixture -Name "node_modules\project" -LinkType $linkType
                $linkedInstallDir = Join-Path $fixture.Root "linked\bin"
                New-Item -ItemType Directory -Path (Split-Path $linkedInstallDir -Parent) | Out-Null
                New-Item -ItemType $linkType -Path $linkedInstallDir -Value $fixture.InstallDir | Out-Null
                $before = Get-TestTreeText -Path (Join-Path $fixture.Root "project")
                foreach ($step in @("Install=Installed", "Reinstall=Reinstalled", "Uninstall=Uninstalled")) {
                    $action, $status = $step -split "="
                    Get-TestLinkResult -Outcome (Invoke-TestLinkPlan -Fixture $fixture -Action $action -InstallDir $linkedInstallDir) | Should Be "False:$status"
                    Test-Path -LiteralPath (Join-Path $fixture.InstallDir "node_modules\npm\a.js") | Should Be ($action -ne "Uninstall")
                }
                Get-TestTreeText -Path (Join-Path $fixture.Root "project") | Should Be $before
                Test-Path -LiteralPath (Join-Path $fixture.InstallDir "node_modules\project\a.js") | Should Be $true
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    if ($linkTypes -contains "SymbolicLink") {
        It "置くファイル自体がリンクの場合も、リンクの先のファイルを書き換えない" {
            $fixture = New-TestLinkFixture -Entries $standardEntries -DetectFiles @("other.exe")
            try {
                New-Item -ItemType SymbolicLink -Path (Join-Path $fixture.InstallDir "tool.exe") -Value (Join-Path $fixture.Root "project\tool.exe") | Out-Null
                $before = Get-TestTreeText -Path $fixture.Root
                Get-TestLinkResult -Outcome (Invoke-TestLinkPlan -Fixture $fixture -Action "Install") | Should Be "True:Tool=tool.exe"
                Get-TestTreeText -Path $fixture.Root | Should Be $before
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "リンクがなければ、配布物の中を調べない" {
        $fixture = New-TestLinkFixture -Entries $standardEntries
        try {
            Mock Get-ArchivePlacementPaths -ModuleName Devbin { throw "リンクがないため、調べてはいけません" }
            Get-TestLinkResult -Outcome (Invoke-TestLinkPlan -Fixture $fixture -Action "Install") | Should Be "False:Installed"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    Context "始める前に、置くファイルが分からない場合" {
        Mock Get-ArchivePlacementPaths -ModuleName Devbin { }

        It "ファイルを置く直前に確かめ、リンクの先へ書き込まず、その部品の失敗とする" {
            foreach ($link in @("share", "node_modules\npm")) {
                $fixture = New-TestLinkFixture -Entries @($standardEntries + $nodeEntries | Select-Object -Unique)
                try {
                    New-TestDirectoryLink -Path (Join-Path $fixture.InstallDir $link) -Target (Join-Path $fixture.Root "project")
                    $before = Get-TestTreeText -Path (Join-Path $fixture.Root "project")

                    $outcome = Invoke-TestLinkPlan -Fixture $fixture -Action "Install"

                    Get-TestLinkResult -Outcome $outcome | Should Be "False:Failed"
                    ($outcome.Results[0].Message -replace '/', '\') | Should Match ("^ファイルを置く場所がリンクの先になります: " + [regex]::Escape("$link (リンクの先: "))
                    Get-TestTreeText -Path (Join-Path $fixture.Root "project") | Should Be $before
                    Test-Path -LiteralPath (Join-Path $fixture.InstallDir $link) | Should Be $true
                    Test-Path -LiteralPath (Join-Path $fixture.InstallDir "tool.exe") | Should Be $false
                } finally {
                    Remove-TestDirectory -Path $fixture.Root
                }
            }
        }
    }

    Context "別のプログラムがフォルダーへ直接書き込む部品" {
        Mock Get-ChangePlanLinkedPaths -ModuleName Devbin { }
        Mock Start-Process -ModuleName Devbin { throw "起動してはいけません" }

        It "フォルダーがリンクなら、プログラムを起動せずに失敗とする" {
            $fixture = New-TestLinkFixture -Entries $directoryEntries -DetectFiles @("tool\bin\tool.exe") -Extra @{ ExtractStrategy = "SelfExtractingArchive"; TargetDirectory = "tool"; ExtractArgs = @("-o{TargetPath}") }
            try {
                New-TestDirectoryLink -Path (Join-Path $fixture.InstallDir "tool") -Target (Join-Path $fixture.Root "project")
                $outcome = Invoke-TestLinkPlan -Fixture $fixture -Action "Install"
                $outcome.Results[0].Message | Should Match "^ファイルを置く場所がリンクの先になります: tool \(リンクの先: "
                Assert-MockCalled Start-Process -ModuleName Devbin -Scope It -Times 0 -Exactly
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "計画を通さない削除でも、リンクの先のファイルを消さずに失敗とする" {
        $fixture = New-TestLinkFixture -Entries $standardEntries -RecordedFiles @("tool.exe", "share\a.txt")
        try {
            New-TestDirectoryLink -Path (Join-Path $fixture.InstallDir "share") -Target (Join-Path $fixture.Root "project")
            $before = Get-TestTreeText -Path (Join-Path $fixture.Root "project")
            $outcome = @{}
            Uninstall-Component -ShortName "tool" -Packages $fixture.Packages -InstallDir $fixture.InstallDir -Manifest $fixture.Manifest -Force -Outcome $outcome | Should Be $false
            $outcome.RemovalFailed | Should Be $true
            Get-TestTreeText -Path (Join-Path $fixture.Root "project") | Should Be $before
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "npm の部品は、node_modules がリンクの場合と、同じ名前のパッケージのリンクへ導入する場合に止める" {
        $fixture = New-TestLinkFixture -Entries $standardEntries
        try {
            $packages = @((New-TestPackage -ShortName "lint" -DetectFiles @("lint.cmd") -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "@scope/lint" }))
            $results = @(foreach ($link in @("node_modules\@scope\lint", "node_modules")) {
                if ($link -eq "node_modules") {
                    Remove-DirectoryTree -Path (Join-Path $fixture.InstallDir "node_modules") | Out-Null
                    New-Item -ItemType File -Path (Join-Path $fixture.Root "project\@scope\lint\package.json") -Force | Out-Null
                }
                New-TestDirectoryLink -Path (Join-Path $fixture.InstallDir $link) -Target (Join-Path $fixture.Root "project")
                foreach ($action in @("Install", "Reinstall", "Uninstall")) {
                    $plan = [PSCustomObject]@{ Retire = @(); Install = @(); Reinstall = @(); Uninstall = @() }
                    $plan.$action = @([PSCustomObject]@{ Action = $action; ShortName = "lint"; Name = "Lint" })
                    $parameters = @{ Plan = $plan; Packages = $packages; InstallDir = $fixture.InstallDir; ScriptDir = (Join-Path $fixture.Root "subscripts"); Manifest = (New-TestManifest) }
                    $items = @(& (Get-Module Devbin) { param($Parameters) Get-ChangePlanLinkedPaths @Parameters } $parameters)
                    "$action=" + (@($items | ForEach-Object { $_.Item -replace '/', '\' }) -join ",")
                }
            })
            ($results -join "|") | Should Be ("Install=node_modules\@scope\lint|Reinstall=node_modules\@scope\lint|Uninstall=|" +
                "Install=node_modules|Reinstall=node_modules|Uninstall=node_modules")
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "廃止した部品の削除で取り除かれるリンクは、同じ場所へ置く部品の導入を妨げない" {
        $fixture = New-TestLinkFixture -Entries $directoryEntries -Extra $directoryPackage -DetectFiles @("tool\bin\tool.exe")
        try {
            New-TestDirectoryLink -Path (Join-Path $fixture.InstallDir "tool") -Target (Join-Path $fixture.Root "project")
            $before = Get-TestTreeText -Path (Join-Path $fixture.Root "project")
            $fixture.Manifest.components["gone"] = New-TestManifestEntry -Files @("tool")
            $entry = { param($Action, $ShortName) [PSCustomObject]@{ Action = $Action; ShortName = $ShortName; Name = $ShortName; IsLegacy = $false } }
            $plan = [PSCustomObject]@{ Success = $true; Errors = @(); IsEmpty = $false; Retire = @((& $entry "Retire" "gone")); Install = @((& $entry "Install" "tool")); Reinstall = @(); Uninstall = @(); Forget = @() }
            $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $fixture.Packages -InstallDir $fixture.InstallDir -ScriptDir (Join-Path $fixture.Root "subscripts") -Manifest $fixture.Manifest
            Get-TestLinkResult -Outcome $outcome | Should Be "False:Retired,Installed"
            Get-TestTreeText -Path (Join-Path $fixture.Root "project") | Should Be $before
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }
}

Describe "登録済みのフォントの更新と削除" {

    # HKCU の代わりに使う登録の一覧です。登録されているファイルは、OS が開いているものとして扱います。
    function New-TestFontFixture {
        $root = New-TestDirectory
        $installDir = Join-Path $root "bin"
        $global:DevbinTestFonts = [ordered]@{ "Other (TrueType)" = (Join-Path $root "other.ttf") }
        $global:DevbinTestFontPath = Join-Path $installDir "fonts\sample\sample.ttf"
        $global:DevbinTestSetupFails = $false
        New-Item -ItemType File -Path (Join-Path $root "other.ttf"), (Join-Path $installDir "keep.txt") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $root "packages") -Force | Out-Null
        New-TestArchive -Path (Join-Path $root "packages\font-1.zip") -Entries @("sample.ttf")
        $package = New-TestPackage -ShortName "font" -DetectFiles @("fonts\sample\sample.ttf") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "fonts\sample"; PostSetupScript = "setup.ps1" }
        New-Item -ItemType File -Path (Join-Path $root "subscripts\config\templates\setup.ps1") -Force | Out-Null
        return @{ Root = $root; InstallDir = $installDir; Package = $package; Manifest = (New-TestManifest) }
    }

    function Invoke-TestFontPlan {
        param([hashtable]$Fixture, [string]$Action)
        $plan = [PSCustomObject]@{ Success = $true; Errors = @(); IsEmpty = $false; Retire = @(); Install = @(); Reinstall = @(); Uninstall = @(); Forget = @() }
        $plan.$Action = @([PSCustomObject]@{ Action = $Action; ShortName = "font"; Name = "font"; IsLegacy = $false })
        $packages = @(if ($Action -ne "Retire") { $Fixture.Package })
        $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $packages -InstallDir $Fixture.InstallDir -ScriptDir (Join-Path $Fixture.Root "subscripts") -Manifest $Fixture.Manifest
        return "$($outcome.NotStarted)$($outcome.Results[0].Status):$(@($global:DevbinTestFonts.Keys) -join ','):$(Test-Path -LiteralPath $global:DevbinTestFontPath)"
    }

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Get-UserFontRegistrations -ModuleName Devbin {
        foreach ($name in $global:DevbinTestFonts.Keys) { [PSCustomObject]@{ Name = $name; Path = $global:DevbinTestFonts[$name] } }
    }
    Mock Remove-ItemProperty -ModuleName Devbin { foreach ($fontName in $Name) { $global:DevbinTestFonts.Remove($fontName) } }
    Mock Test-FileInUse -ModuleName Devbin { return (@($global:DevbinTestFonts.Values) -contains $Path) }
    # 登録されているフォントは、上書きできません。
    Mock Copy-ComponentFile -ModuleName Devbin -ParameterFilter { @($global:DevbinTestFonts.Values) -contains $DestinationPath } { throw "使用中のため上書きできません" }
    Mock Invoke-ExternalCommand -ModuleName Devbin {
        $global:DevbinTestFonts["Sample (TrueType)"] = $global:DevbinTestFontPath
        if ($global:DevbinTestSetupFails) { return 1 }
        return 0
    }

    $installed = "Other (TrueType),Sample (TrueType):True"
    $removed = "Other (TrueType):False"

    AfterEach { Remove-Variable -Name DevbinTestFonts, DevbinTestFontPath, DevbinTestSetupFails -Scope Global -ErrorAction SilentlyContinue }

    It "登録されたままでも変更を始め、更新では登録し直し、アンインストールと廃止では登録を残さない" {
        foreach ($action in @("Uninstall", "Retire")) {
            $fixture = New-TestFontFixture
            try {
                Invoke-TestFontPlan -Fixture $fixture -Action "Install" | Should Be "Installed:$installed"
                Invoke-TestFontPlan -Fixture $fixture -Action "Reinstall" | Should Be "Reinstalled:$installed"
                Invoke-TestFontPlan -Fixture $fixture -Action $action | Should Be "$(if ($action -eq "Retire") { "Retired" } else { "Uninstalled" }):$removed"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "導入に失敗したら登録を残さず、適用し直すと登録まで戻る" {
        $fixture = New-TestFontFixture
        try {
            $global:DevbinTestSetupFails = $true
            Invoke-TestFontPlan -Fixture $fixture -Action "Install" | Should Be "Failed:$removed"
            $global:DevbinTestSetupFails = $false
            Invoke-TestFontPlan -Fixture $fixture -Action "Install" | Should Be "Installed:$installed"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "導入先に登録済みの古いファイルだけが残っていても、登録を外して導入する" {
        $fixture = New-TestFontFixture
        try {
            New-Item -ItemType File -Path $global:DevbinTestFontPath -Force | Out-Null
            $global:DevbinTestFonts["Sample (TrueType)"] = $global:DevbinTestFontPath
            Invoke-TestFontPlan -Fixture $fixture -Action "Install" | Should Be "Installed:$installed"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "指定したパスの配下を指す登録だけを、パスの書き方の違いに関係なく外す" {
        $fixture = New-TestFontFixture
        try {
            $fonts = Join-Path $fixture.InstallDir "fonts"
            $global:DevbinTestFonts["Sample (TrueType)"] = $global:DevbinTestFontPath
            $global:DevbinTestFonts["Neighbor (TrueType)"] = Join-Path $fixture.InstallDir "fonts2\sample.ttf"
            $global:DevbinTestFontArgument = Join-Path $fonts "sample\..\..\fonts"
            InModuleScope Devbin { Remove-FontRegistrationsPointingToPath -Path @("", $global:DevbinTestFontArgument) }
            (@($global:DevbinTestFonts.Keys) -join ",") | Should Be "Other (TrueType),Neighbor (TrueType)"
        } finally {
            Remove-Variable -Name DevbinTestFontArgument -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "ファイルがすでにない場合も、アンインストールで登録を残さない" {
        $fixture = New-TestFontFixture
        try {
            Invoke-TestFontPlan -Fixture $fixture -Action "Install" | Should Be "Installed:$installed"
            Remove-DirectoryTree -Path (Join-Path $fixture.InstallDir "fonts") | Out-Null
            Invoke-TestFontPlan -Fixture $fixture -Action "Uninstall" | Should Be "Uninstalled:$removed"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    Context "削除の途中で失敗した場合" {
        It "適用し直すと登録まで戻る" {
            $fixture = New-TestFontFixture
            try {
                Invoke-TestFontPlan -Fixture $fixture -Action "Install" | Should Be "Installed:$installed"
                Mock Remove-ComponentPath -ModuleName Devbin { return $false }
                Invoke-TestFontPlan -Fixture $fixture -Action "Reinstall" | Should Be "Failed:Other (TrueType):True"
                Mock Remove-ComponentPath -ModuleName Devbin { return (Remove-DirectoryTree -Path (Split-Path $global:DevbinTestFontPath)).Success -or $true }
                Invoke-TestFontPlan -Fixture $fixture -Action "Reinstall" | Should Be "Reinstalled:$installed"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }
}

Describe "ファイルの記録がない pip の部品の削除" {

    foreach ($pipPackage in @("demo-tool", "demo-tool[all]")) {
        It "Python のフォルダーを残し、DetectFiles と pip の導入の記録だけを削除する ($pipPackage)" {
            $dir = New-TestDirectory
            try {
                $sitePackages = "python3\Lib\site-packages"
                foreach ($file in @("python3\python.exe", "python3\Scripts\demo.exe", "$sitePackages\demo_tool-1.0.0.dist-info\METADATA", "$sitePackages\demo_tool_extra-1.0.0.dist-info\METADATA")) {
                    New-Item -ItemType File -Path (Join-Path $dir $file) -Force | Out-Null
                }
                $global:DevbinTestPipRemoval = @{
                    ShortName = "demo"; InstallDir = $dir; Files = @()
                    PackageConfig = (New-TestPackage -ShortName "demo" -DetectFiles @("python3\Scripts\demo.exe") -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = $pipPackage })
                    Manifest = (New-TestManifest -Components @{ python = (New-TestManifestEntry -Files @("python3")) })
                }
                InModuleScope Devbin { $parameters = $global:DevbinTestPipRemoval; Remove-ComponentInstalledFiles @parameters } | Should Be $true

                (Get-ChildItem -LiteralPath $dir -Recurse -File | ForEach-Object { $_.Name } | Join-SortedText) | Should Be "METADATA,python.exe"
                Test-Path (Join-Path $dir "$sitePackages\demo_tool_extra-1.0.0.dist-info\METADATA") | Should Be $true
            } finally {
                Remove-Variable -Name DevbinTestPipRemoval -Scope Global -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $dir
            }
        }
    }
}

Describe "pip の部品の再インストールと更新" {

    $sitePackages = "python3\Lib\site-packages"

    # pip と同じ判定をします。導入済みかは .dist-info のフォルダーの名前だけで決め、版を変えるときに RECORD がなければ失敗します。
    $global:DevbinTestPip = {
        param([string]$PythonDir, [string]$Name, [string]$Version)
        if ($global:DevbinTestPipMode -eq "Skip") { return 0 }
        $library = Join-Path $PythonDir "Lib\site-packages"
        New-Item -ItemType Directory -Path $library -Force | Out-Null
        $targets = @(@{ Name = $Name; Version = $Version })
        if ($Name -ne "lonely") { $targets += @{ Name = "pathspec"; Version = "" }, @{ Name = "pyyaml"; Version = "" } }
        $pending = @()
        foreach ($target in $targets) {
            $installed = Get-ChildItem -LiteralPath $library -Filter "$($target.Name)-*.dist-info" -Directory | Select-Object -First 1
            if ($installed -and (-not $target.Version -or $installed.Name -eq "$($target.Name)-$($target.Version).dist-info")) { continue }
            if ($installed -and -not (Test-Path -LiteralPath (Join-Path $installed.FullName "RECORD"))) { return 1 }
            $pending += $target
        }
        foreach ($target in $pending) {
            $info = "$($target.Name)-$(if ($target.Version) { $target.Version } else { '1.0.0' }).dist-info"
            $names = @("$($target.Name)\__init__.py", "$info\METADATA", "$info\licenses\LICENSE") + @(if ($global:DevbinTestPipMode -ne "NoRecord") { "$info\RECORD" })
            foreach ($file in $names) { New-Item -ItemType File -Path (Join-Path $library $file) -Force | Out-Null }
            if ($target.Name -eq $Name -and $global:DevbinTestPipMode -ne "NoScript") { New-Item -ItemType File -Path (Join-Path $PythonDir "Scripts\$Name.exe") -Force | Out-Null }
        }
        return 0
    }
    Mock Invoke-ExternalCommand -ModuleName Devbin {
        $name, $version = $ArgumentList[-1] -split "==", 2
        return (& $global:DevbinTestPip -PythonDir (Split-Path $FilePath -Parent) -Name $name -Version $version)
    }
    Mock Test-PipCommand -ModuleName Devbin { return $true }
    Mock Test-PipWheelPackages -ModuleName Devbin { return @() }
    Mock Resolve-ComponentSource -ModuleName Devbin { return [PSCustomObject]@{ Success = $true; ArchiveFile = $null } }
    Mock Get-ChangePlanMissingSources -ModuleName Devbin { }
    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }
    Mock Remove-DevbinComponentStorage -ModuleName Devbin { @() }

    function New-TestPipPackage {
        param([string]$Name, [string]$Version = "1.0.0")
        return (New-TestPackage -ShortName $Name -Version $Version -DependsOn @("python") -DetectFiles @("python3\Scripts\$Name.exe") -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = $Name })
    }

    # yamllint、mkdocs の順に導入した環境です。共有する pathspec と pyyaml は、yamllint の記録にだけ入ります。
    function New-TestPipFixture {
        $global:DevbinTestPipMode = ""
        $installDir = New-TestDirectory
        New-Item -ItemType File -Path (Join-Path $installDir "python3\python.exe") -Force | Out-Null
        $fixture = @{
            InstallDir = $installDir
            Manifest = (New-TestManifest -Components @{ python = (New-TestManifestEntry -Files @("python3")) })
            Packages = @((New-TestPackage -ShortName "python" -DetectFiles @("python3\python.exe") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "python3" }), (New-TestPipPackage "yamllint"), (New-TestPipPackage "mkdocs"))
        }
        # Should は合格の場合に値を出力し、関数の戻り値に混ざるため、使いません。
        foreach ($name in @("yamllint", "mkdocs")) { if (-not (Install-Component @fixture -ShortName $name -ScriptDir $installDir)) { throw "導入に失敗しました: $name" } }
        return $fixture
    }

    # 使える部品の名前を返します。本体と、依存する 2 つのパッケージがそろっている場合だけ使えます。
    function Get-TestUsableNames {
        param([string]$InstallDir)
        $library = Join-Path $InstallDir $sitePackages
        $missing = @("pathspec", "pyyaml" | Where-Object { -not (Test-Path -LiteralPath (Join-Path $library "$_\__init__.py")) })
        return (@("yamllint", "mkdocs" | Where-Object { $missing.Count -eq 0 -and (Test-Path -LiteralPath (Join-Path $library "$_\__init__.py")) }) -join ",")
    }

    function Get-TestDistInfo {
        param([string]$InstallDir)
        return (Get-ChildItem -LiteralPath (Join-Path $InstallDir $sitePackages) -Filter "*.dist-info" -Directory | ForEach-Object { $_.Name -replace '\.dist-info$', '' } | Join-SortedText)
    }

    # 以前の版で再インストールした環境と同じく、ファイルだけを消し、フォルダーを残します。
    function Clear-TestPipFiles {
        param([hashtable]$Fixture, [string[]]$Names, [string]$ShortName)
        foreach ($name in $Names) {
            Get-ChildItem -LiteralPath (Join-Path $Fixture.InstallDir $sitePackages) -Directory | Where-Object { $_.Name -match "^$name(-|$)" } |
                ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Recurse -File } | ForEach-Object { [System.IO.File]::Delete($_.FullName) }
        }
        [System.IO.File]::Delete((Join-Path $Fixture.InstallDir "python3\Scripts\$ShortName.exe"))
        $Fixture.Manifest.components[$ShortName].files = @()
    }

    It "1 つの部品だけを再インストールしても、その部品と、依存を共有する部品が使える" {
        foreach ($name in @("yamllint", "mkdocs")) {
            $fixture = New-TestPipFixture
            try {
                Update-Component @fixture -ShortName $name -ScriptDir $fixture.InstallDir | Should Be $true
                Get-TestUsableNames -InstallDir $fixture.InstallDir | Should Be "yamllint,mkdocs"
                Get-TestDistInfo -InstallDir $fixture.InstallDir | Should Be "mkdocs-1.0.0,pathspec-1.0.0,pyyaml-1.0.0,yamllint-1.0.0"
            } finally {
                Remove-TestDirectory -Path $fixture.InstallDir
            }
        }
    }

    It "版が上がる更新で、版の変わらない依存のパッケージも欠けない" {
        $fixture = New-TestPipFixture
        try {
            $fixture.Packages[1] = New-TestPipPackage "yamllint" -Version "2.0.0"
            Update-Component @fixture -ShortName "yamllint" -ScriptDir $fixture.InstallDir | Should Be $true
            Get-TestUsableNames -InstallDir $fixture.InstallDir | Should Be "yamllint,mkdocs"
            Get-TestDistInfo -InstallDir $fixture.InstallDir | Should Be "mkdocs-1.0.0,pathspec-1.0.0,pyyaml-1.0.0,yamllint-2.0.0"
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    foreach ($version in @("1.0.0", "2.0.0")) {
        foreach ($names in @(@("yamllint", "pathspec", "pyyaml"), @("pathspec", "pyyaml"))) {
            It "空の .dist-info ($($names -join '、')) が残る環境を、要修復の適用で、依存のパッケージも含めて直す (版 $version)" {
                $fixture = New-TestPipFixture
                try {
                    Clear-TestPipFiles -Fixture $fixture -Names @("yamllint", "pathspec", "pyyaml") -ShortName "yamllint"
                    if ($names -notcontains "yamllint") { Remove-TestDirectory -Path (Join-Path $fixture.InstallDir "$sitePackages\yamllint-1.0.0.dist-info") }
                    New-Item -ItemType Directory -Path (Join-Path $fixture.InstallDir "$sitePackages\mine") | Out-Null
                    $fixture.Packages[1] = New-TestPipPackage "yamllint" -Version $version
                    Get-TestUsableNames -InstallDir $fixture.InstallDir | Should Be ""

                    $state = New-TestMenuState -Fixture $fixture
                    "$($state.Statuses['yamllint']) $($state.Reinstall['yamllint'])" | Should Be "Broken True"
                    (Invoke-TestMenuApply -State $state).Success | Should Be $true
                    $state.Statuses["yamllint"] | Should Be "Installed"
                    Get-TestUsableNames -InstallDir $fixture.InstallDir | Should Be "yamllint,mkdocs"
                    Get-TestDistInfo -InstallDir $fixture.InstallDir | Should Be "mkdocs-1.0.0,pathspec-1.0.0,pyyaml-1.0.0,yamllint-$version"
                    Test-Path -LiteralPath (Join-Path $fixture.InstallDir "$sitePackages\mine") | Should Be $true
                } finally {
                    Remove-TestDirectory -Path $fixture.InstallDir
                }
            }
        }
    }

    It "依存を共有する部品を外した後に、残した部品を再インストールすると使える" {
        $fixture = New-TestPipFixture
        try {
            Uninstall-Component @fixture -ShortName "yamllint" -Force | Should Be $true
            Update-Component @fixture -ShortName "mkdocs" -ScriptDir $fixture.InstallDir | Should Be $true
            Get-TestUsableNames -InstallDir $fixture.InstallDir | Should Be "mkdocs"
            Get-TestDistInfo -InstallDir $fixture.InstallDir | Should Be "mkdocs-1.0.0,pathspec-1.0.0,pyyaml-1.0.0"
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    It "pip が成功で終わっても、導入されていなければ失敗とし、理由を示して、導入済みと記録しない" {
        foreach ($mode in @("Skip", "NoRecord", "NoScript")) {
            $fixture = New-TestPipFixture
            try {
                $global:DevbinTestPipMode = $mode
                $state = New-TestMenuState -Fixture $fixture
                $state.Reinstall["yamllint"] = $true
                $outcome = Invoke-TestMenuApply -State $state
                $failed = @($outcome.Results | Where-Object { $_.Status -eq "Failed" })
                (@($failed | ForEach-Object { $_.ShortName }) -join ",") | Should Be "yamllint"
                $failed[0].Message | Should Match $(if ($mode -eq "NoScript") { "yamllint\.exe" } else { "RECORD.*yamllint" })
                $state.Statuses["yamllint"] | Should Be "Broken"
                $fixture.Manifest.components["yamllint"].inProgress | Should Be $true

                $global:DevbinTestPipMode = ""
                (Invoke-TestMenuApply -State $state).Success | Should Be $true
                Get-TestUsableNames -InstallDir $fixture.InstallDir | Should Be "yamllint,mkdocs"
            } finally {
                $global:DevbinTestPipMode = ""
                Remove-TestDirectory -Path $fixture.InstallDir
            }
        }
    }

    It "空の .dist-info を消すときに、リンクとその先を残す" {
        $fixture = New-TestPipFixture
        $target = New-TestDirectory
        $library = Join-Path $fixture.InstallDir $sitePackages
        try {
            New-Item -ItemType Directory -Path (Join-Path $target "inner"), (Join-Path $library "old-1.0.dist-info\licenses") -Force | Out-Null
            New-TestDirectoryLink -Path (Join-Path $library "linked-1.0.dist-info") -Target $target
            Remove-EmptyPipDistInfo -PythonDir (Join-Path $fixture.InstallDir "python3")
            Get-TestDistInfo -InstallDir $fixture.InstallDir | Should Be "linked-1.0,mkdocs-1.0.0,pathspec-1.0.0,pyyaml-1.0.0,yamllint-1.0.0"
            Test-Path -LiteralPath (Join-Path $target "inner") | Should Be $true
        } finally {
            [System.IO.Directory]::Delete((Join-Path $library "linked-1.0.dist-info"))
            Remove-TestDirectory -Path $fixture.InstallDir
            Remove-TestDirectory -Path $target
        }
    }

    Remove-Variable -Name DevbinTestState, DevbinTestFixture, DevbinTestPip, DevbinTestPipMode -Scope Global -ErrorAction SilentlyContinue
}

Describe "Update-Component" {

    It "再インストールでは生成ファイルを削除してからパッケージから導入する" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $installDir = New-TestDirectory
            try {
                New-Item -ItemType File -Path (Join-Path $installDir "app.exe.old-1-2") -Force | Out-Null
                $packages = @(New-TestPackage -ShortName "app" -Extra @{ SelfUpdating = $true; CleanupPatterns = @("app.exe.old-*") })
                $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Files @("app.exe")) }

                Mock Sync-ComponentManagerPath { }
                Mock Install-Component { return $true }

                Update-Component -ShortName "app" -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest |
                    Should Be $true
                Test-Path (Join-Path $installDir "app.exe.old-1-2") | Should Be $false
                Assert-MockCalled Install-Component -Scope It -Times 1 -Exactly -ParameterFilter { $ShortName -eq "app" }
            } finally {
                Remove-TestDirectory -Path $installDir
            }
        }
    }

    It "再インストールではマニフェストの既存ファイルを先に削除する" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $installDir = New-TestDirectory
            try {
                New-Item -ItemType File -Path (Join-Path $installDir "node.exe") -Force | Out-Null
                New-Item -ItemType Directory -Path (Join-Path $installDir "node_modules\npm") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $installDir "node_modules\npm\old.js") -Force | Out-Null
                New-Item -ItemType Directory -Path (Join-Path $installDir "node_modules\pnpm") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $installDir "node_modules\pnpm\keep.js") -Force | Out-Null
                $packages = @(New-TestPackage -ShortName "nodejs")
                $manifest = New-TestManifest -Components @{
                    nodejs = (New-TestManifestEntry -Files @("node.exe", "node_modules\npm\old.js"))
                    pnpm   = (New-TestManifestEntry -Files @("node_modules\pnpm\keep.js"))
                }

                Mock Sync-ComponentManagerPath { }
                Mock Install-Component { return $true }

                Update-Component -ShortName "nodejs" -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest |
                    Should Be $true
                (Test-Path (Join-Path $installDir "node.exe")) | Should Be $false
                (Test-Path (Join-Path $installDir "node_modules\npm\old.js")) | Should Be $false
                (Test-Path (Join-Path $installDir "node_modules\pnpm\keep.js")) | Should Be $true
            } finally {
                Remove-TestDirectory -Path $installDir
            }
        }
    }
}

Describe "改訂番号の記録" {

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }

    It "版を変えずに改訂番号を増やした部品を、画面から入れ直すと、新しい番号を記録し、次は変更がない" {
        $root = New-TestDirectory
        try {
            $installDir = Join-Path $root "bin"
            foreach ($name in @("app", "lib", "same")) {
                New-Item -ItemType File -Path (Join-Path $installDir "$name\old.txt") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $installDir "$name\$name.exe") -Force | Out-Null
            }
            New-Item -ItemType Directory -Path (Join-Path $installDir "packages") | Out-Null
            $newPackage = {
                param($Name, $Extra, $DependsOn = @())
                New-TestArchive -Path (Join-Path $installDir "packages\$Name-1.0.0.zip") -Entries @("$Name-1\$Name.exe", "$Name-1\new.txt")
                New-TestPackage -ShortName $Name -DependsOn $DependsOn -DetectFiles @("$Name\$Name.exe") -Extra (@{
                    ExtractStrategy = "SubdirectoryToTarget"; ExtractPath = ""; TargetDirectory = $Name; ArchivePattern = "^$Name-1\.0\.0\.zip$"
                } + $Extra)
            }
            # lib はメニューに表示しない依存部品です。same には改訂番号がありません。
            $packages = @(
                (& $newPackage "lib" @{ Hidden = $true; Revision = 1 }),
                (& $newPackage "app" @{ Revision = 2 } @("lib")),
                (& $newPackage "same" @{})
            )
            # 以前の版が作った、改訂番号のない記録です。
            $old = New-TestManifest
            foreach ($name in @("app", "lib", "same")) { $old.components[$name] = New-TestManifestEntry -Files @($name) }
            Write-Manifest -InstallDir $installDir -Manifest $old | Should Be $true

            $newState = { New-TestMenuState -Fixture @{ Packages = $packages; InstallDir = $installDir; Manifest = (Read-Manifest -InstallDir $installDir) } }
            $state = & $newState
            "$($state.Statuses["app"]):$($state.Reinstall["app"]),$($state.Statuses["same"]):$($state.Reinstall["same"])" | Should Be "Updateable:True,Installed:False"
            $state.Versions["app"] | Should Be "1.0.0 -> 1.0.0"

            $outcome = Invoke-TestMenuApply -State $state
            ($outcome.Results | ForEach-Object { "$($_.Status):$($_.ShortName)" } | Join-SortedText) | Should Be "Reinstalled:app,Reinstalled:lib"
            foreach ($name in @("app", "lib")) {
                Test-Path (Join-Path $installDir "$name\new.txt") | Should Be $true
                Test-Path (Join-Path $installDir "$name\old.txt") | Should Be $false
            }
            $components = (Read-Manifest -InstallDir $installDir).components
            "$($components["app"].revision),$($components["lib"].revision),$($components["same"].revision)" | Should Be "2,1,0"

            # もう一度画面を開くと、変更はありません。
            $state = & $newState
            $state.Statuses["app"] | Should Be "Installed"
            $global:DevbinTestState = $state
            InModuleScope Devbin {
                $state = $global:DevbinTestState
                $plan = New-ComponentChangePlan -Packages $state.Packages -Items $state.Items -Checked $state.Checked -Reinstall $state.Reinstall `
                    -Statuses $state.Statuses -Manifest $state.Manifest -InstallDir $state.InstallDir -PackagesDir $state.PackagesDir -DisableReasons $state.DisableReasons
                $plan.IsEmpty
            } | Should Be $true
        } finally {
            Remove-Variable -Name DevbinTestState -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $root
        }
    }

    It "新しく導入した部品と、展開しない部品 (CopyToPackages) にも改訂番号を記録する" {
        $root = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $root "packages") | Out-Null
            New-TestArchive -Path (Join-Path $root "packages\app-1.0.0.zip") -Entries @("app-1\app.exe")
            $packages = @(
                (New-TestPackage -ShortName "app" -DetectFiles @("app\app.exe") -Extra @{
                    ExtractStrategy = "SubdirectoryToTarget"; ExtractPath = ""; TargetDirectory = "app"; ArchivePattern = "^app-1\.0\.0\.zip$"; Revision = 4
                }),
                (New-TestPackage -ShortName "kept" -Extra @{ ExtractStrategy = "CopyToPackages"; Revision = 5 })
            )
            $manifest = New-TestManifest
            foreach ($name in @("app", "kept")) {
                Install-Component -ShortName $name -Packages $packages -InstallDir (Join-Path $root "bin") -ScriptDir (Join-Path $root "subscripts") -Manifest $manifest | Should Be $true
            }
            "$($manifest.components["app"].revision),$($manifest.components["kept"].revision)" | Should Be "4,5"
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "記録のない環境から作った記録には、改訂番号を記録しない" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe") | Out-Null
            $package = New-TestPackage -ShortName "app" -DetectFiles @("app.exe") -Extra @{ Revision = 1 }
            $manifest = (Initialize-ComponentManifest -InstallDir $installDir -Packages @($package)).Manifest
            $manifest.components["app"].revision | Should Be 0
            Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir | Should Be "Updateable"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "Resolve-ComponentSource" {

    It "ArchivePattern に一致するファイルを見つける" {
        $packagesDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $packagesDir "tool-1.0.0.zip") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ArchivePattern = "^tool-.*\.zip$" }

            $source = Resolve-ComponentSource `
                -ShortName "tool" `
                -PackageConfig $pkg `
                -Packages @($pkg) `
                -InstallDir $packagesDir `
                -ScriptDir "" `
                -PackagesDir $packagesDir

            $source.Success | Should Be $true
            (Split-Path $source.ArchiveFile -Leaf) | Should Be "tool-1.0.0.zip"
        } finally {
            Remove-TestDirectory -Path $packagesDir
        }
    }

    It "版を含まない元のファイル名は、版が分からないため使わない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $packagesDir = New-TestDirectory
            try {
                New-Item -ItemType File -Path (Join-Path $packagesDir "tool.zip") -Force | Out-Null
                $pkg = New-TestPackage -ShortName "tool" -Extra @{
                    ArchivePattern = "^tool-[0-9].*\.zip$"
                    DownloadUrl    = "https://example.invalid/dist/tool.zip"
                }

                (Find-ComponentArchiveFile -PackageConfig $pkg -PackagesDir $packagesDir) | Should BeNullOrEmpty
            } finally {
                Remove-TestDirectory -Path $packagesDir
            }
        }
    }

    Context "packages.psd1 と版が異なるアーカイブは使わず、定義の版を取得してから使う" {
        It "packages.psd1 と版が異なるアーカイブは使わず、定義の版を取得してから使う" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $packagesDir = New-TestDirectory
                try {
                    New-Item -ItemType File -Path (Join-Path $packagesDir "tool-1.0.0.zip") -Force | Out-Null
                    $pkg = New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                        ArchivePattern = "^tool-.*\.zip$"
                        DownloadUrl    = "https://example.invalid/dist/tool-2.0.0.zip"
                    }
                    (Find-ComponentArchiveFile -PackageConfig $pkg -PackagesDir $packagesDir) | Should BeNullOrEmpty
                    @(Get-MismatchedComponentArchiveNames -PackageConfig $pkg -PackagesDir $packagesDir) | Should Be @("tool-1.0.0.zip")

                    Mock Test-DevbinOfflineMode { return $false }
                    Mock Write-Host { }
                    Mock Invoke-PackageAcquisitionForShortNames {
                        New-Item -ItemType File -Path (Join-Path $packagesDir "tool-2.0.0.zip") -Force | Out-Null
                    }

                    $source = Resolve-ComponentSource `
                        -ShortName "tool" `
                        -PackageConfig $pkg `
                        -Packages @($pkg) `
                        -InstallDir $packagesDir `
                        -ScriptDir "" `
                        -PackagesDir $packagesDir

                    $source.Success | Should Be $true
                    (Split-Path $source.ArchiveFile -Leaf) | Should Be "tool-2.0.0.zip"
                    Assert-MockCalled Invoke-PackageAcquisitionForShortNames -Scope It -Times 1 -Exactly
                } finally {
                    Remove-TestDirectory -Path $packagesDir
                }
            }
        }
    }

    Context "オフラインでは、版が異なるアーカイブしか無ければ取得元不足として扱う" {
        It "オフラインでは、版が異なるアーカイブしか無ければ取得元不足として扱う" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $packagesDir = New-TestDirectory
                try {
                    New-Item -ItemType File -Path (Join-Path $packagesDir "tool-1.0.0.zip") -Force | Out-Null
                    $pkg = New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                        ArchivePattern = "^tool-.*\.zip$"
                        DownloadUrl    = "https://example.invalid/dist/tool-2.0.0.zip"
                    }

                    Mock Test-DevbinOfflineMode { return $true }
                    Mock Write-Host { }
                    Mock Write-ComponentSourceMissing { }

                    $source = Resolve-ComponentSource `
                        -ShortName "tool" `
                        -PackageConfig $pkg `
                        -Packages @($pkg) `
                        -InstallDir $packagesDir `
                        -ScriptDir "" `
                        -PackagesDir $packagesDir

                    $source.Success | Should Be $false
                    Assert-MockCalled Write-ComponentSourceMissing -Scope It -Times 1 -Exactly
                } finally {
                    Remove-TestDirectory -Path $packagesDir
                }
            }
        }
    }

    It "VSBuildTools はアーカイブを探さない" {
        $pkg = New-TestPackage -ShortName "vsbt" -Extra @{ ExtractStrategy = "VSBuildTools" }

        $source = Resolve-ComponentSource `
            -ShortName "vsbt" `
            -PackageConfig $pkg `
            -Packages @($pkg) `
            -InstallDir "C:\nonexistent" `
            -ScriptDir "" `
            -PackagesDir "C:\nonexistent"

        $source.Success | Should Be $true
        $source.ArchiveFile | Should BeNullOrEmpty
    }
}

Describe "配布物の取得に使う npm と Python" {

    It "npm と pip を実際に動かして確かめ、ファイルだけが残ったものを使えるものとしない" {
        $savedExitCode = $env:DEVBIN_TEST_EXIT_CODE
        $installDir = New-TestDirectory
        try {
            $command = Join-Path $installDir "python.exe"
            New-TestConsoleCommand -Path $command
            foreach ($case in @(@{ ExitCode = "0"; Expected = $true }, @{ ExitCode = "1"; Expected = $false })) {
                $env:DEVBIN_TEST_EXIT_CODE = $case.ExitCode
                $result = @(& (Get-Module Devbin) { param($Path) Test-NpmCommand -NpmCommandPath $Path; Test-PipCommand -PythonCommandPath $Path } $command)
                ($result -join ",") | Should Be "$($case.Expected),$($case.Expected)"
            }
            # 起動できない場合も、以前の終了コードでは判定しません。
            $global:LASTEXITCODE = 0
            (@(& (Get-Module Devbin) { param($Path) Test-NpmCommand -NpmCommandPath $Path; Test-PipCommand -PythonCommandPath $Path } (Join-Path $installDir "missing.exe")) -join ",") | Should Be "False,False"
        } finally {
            $env:DEVBIN_TEST_EXIT_CODE = $savedExitCode
            Remove-TestDirectory -Path $installDir
        }
    }

    Context "導入した直後の取得" {
        It "取得の間だけ、使える npm と Python を PATH の先頭に加え、動かないものは加えない" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $root = New-TestDirectory
                try {
                    $installDir = Join-Path $root "bin"
                    $pythonDir = Join-Path $installDir "python3"
                    New-Item -ItemType Directory -Path (Join-Path $pythonDir "Scripts") -Force | Out-Null
                    New-Item -ItemType File -Path (Join-Path $installDir "npm.cmd"), (Join-Path $pythonDir "python.exe") | Out-Null
                    $package = New-TestPackage -ShortName "npm-tool" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "npm-tool" }
                    $packages = @($package, (New-TestPackage -ShortName "python" -Extra @{ TargetDirectory = "python3" }))
                    $global:DevbinTestPath = ""
                    $global:DevbinTestUsable = $false
                    Mock Test-NpmCommand { return $global:DevbinTestUsable }
                    Mock Test-PipCommand { return $global:DevbinTestUsable }
                    Mock Invoke-PackageAcquisition { $global:DevbinTestPath = $env:PATH; [PSCustomObject]@{ Success = $false; Messages = @(); FailedShortNames = @() } }
                    $before = $env:PATH

                    foreach ($case in @(@{ Usable = $false; Prefix = "" }, @{ Usable = $true; Prefix = "$pythonDir;$(Join-Path $pythonDir "Scripts");$installDir;" })) {
                        $global:DevbinTestUsable = $case.Usable
                        (Resolve-ComponentSource -ShortName "npm-tool" -PackageConfig $package -Packages $packages -InstallDir $installDir `
                            -ScriptDir (Join-Path $root "subscripts") -PackagesDir (Join-Path $root "packages")).Success | Should Be $false
                        $global:DevbinTestPath | Should Be "$($case.Prefix)$before"
                        $env:PATH | Should Be $before
                    }
                } finally {
                    Remove-Variable -Name DevbinTestPath, DevbinTestUsable -Scope Global -ErrorAction SilentlyContinue
                    Remove-TestDirectory -Path $root
                }
            }
        }
    }
}

Describe "導入処理の分割" {

    $subscriptsDir = Get-DevbinSubscriptsDir

    It "Setup-Components.psm1 が残っていない" {
        (Test-Path (Join-Path $subscriptsDir "Setup-Components.psm1")) | Should Be $false
    }

    It "Install が責務ごとのファイルに分かれている" {
        $installDir = Join-Path $subscriptsDir "Devbin\Install"
        $files = Get-ChildItem $installDir -Filter "*.ps1" | ForEach-Object { $_.Name } | Join-SortedText

        $files | Should Be "CiInstall.ps1,ComponentChangePlan.ps1,ComponentEnvironment.ps1,ComponentFileRemoval.ps1,ComponentInstall.ps1,ComponentPath.ps1,ComponentSource.ps1,ComponentUninstall.ps1,LifecycleScript.ps1"
    }

    It "環境変数の値の計算が一箇所にまとまっている" {
        $installDir = Join-Path $subscriptsDir "Devbin\Install"
        $hits = @()
        foreach ($file in (Get-ChildItem $installDir -Filter "*.ps1")) {
            if ($file.Name -eq "ComponentEnvironment.ps1") { continue }
            if (Select-String -Path $file.FullName -Pattern 'EnvVarIsLiteral' -Quiet) {
                $hits += $file.Name
            }
        }
        ($hits -join ", ") | Should Be ""
    }

    It "Edge の App Paths が無くてもエラーにしない" {
        $source = Get-Content (Join-Path $subscriptsDir "Devbin\Install\ComponentEnvironment.ps1") -Raw
        $source | Should Match 'Get-Item -LiteralPath \$registryPath -ErrorAction SilentlyContinue'
        $source | Should Not Match 'Get-Item -LiteralPath \$registryPath -ErrorAction Stop'
    }
}

Describe "npm -g との相互運用" {

    Context "表示は npm のグローバル ツリーの実物から求め、マニフェストは変更しない" {
        It "表示は npm のグローバル ツリーの実物から求め、マニフェストは変更しない" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    foreach ($entry in @(@("widdershins", "4.0.2"), @("minimist", "1.2.7"))) {
                        $directory = Join-Path $installDir ("node_modules\" + $entry[0])
                        New-Item -ItemType Directory -Path $directory -Force | Out-Null
                        Set-Content -Path (Join-Path $directory "package.json") -Value ("{`"name`":`"" + $entry[0] + "`",`"version`":`"" + $entry[1] + "`"}")
                    }
                    $widdershins = New-TestPackage -ShortName "widdershins" -Version "4.0.1" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "widdershins" }
                    $minimist = New-TestPackage -ShortName "minimist" -Version "1.2.8" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "minimist" }
                    $puppeteer = New-TestPackage -ShortName "puppeteer" -Version "25.11.0" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "puppeteer" }
                    # devbin が最後に操作した結果: puppeteer だけを導入済み
                    $manifest = New-TestManifest -Components @{ puppeteer = (New-TestManifestEntry -Version "25.11.0" -Files @("node_modules\puppeteer")) }

                    # npm -g で導入 (定義より新しい版)
                    Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $widdershins | Should Be "Installed"
                    # npm -g で導入 (定義より古い版)
                    Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $minimist | Should Be "Updateable"
                    # npm -g で削除
                    Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $puppeteer | Should Be "NotInstalled"

                    (@($manifest.components.Keys) -join ",") | Should Be "puppeteer"
                    $manifest.components["puppeteer"].version | Should Be "25.11.0"
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "導入済みかの判定は、インストール先を渡すと npm のグローバル ツリーの実物で行う" {
        It "導入済みかの判定は、インストール先を渡すと npm のグローバル ツリーの実物で行う" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $directory = Join-Path $installDir "node_modules\pnpm"
                    New-Item -ItemType Directory -Path $directory -Force | Out-Null
                    Set-Content -Path (Join-Path $directory "package.json") -Value '{"name":"pnpm","version":"12.5.1"}'
                    $packages = @(
                        New-TestPackage -ShortName "pnpm" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "pnpm" }
                        New-TestPackage -ShortName "antfu-ni" -DependsOn @("pnpm") -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "@antfu/ni" }
                        New-TestPackage -ShortName "tool"
                    )
                    $manifest = New-TestManifest -Components @{
                        "antfu-ni" = (New-TestManifestEntry -Files @("node_modules\@antfu\ni"))
                        tool       = (New-TestManifestEntry -Files @("tool.exe"))
                    }

                    # npm -g で導入され、マニフェストに記録がない
                    (Test-ComponentInstalled -Manifest $manifest -ShortName "pnpm" -Packages $packages -InstallDir $installDir) | Should Be $true
                    # マニフェストに記録があるが、npm -g で削除された
                    (Test-ComponentInstalled -Manifest $manifest -ShortName "antfu-ni" -Packages $packages -InstallDir $installDir) | Should Be $false
                    # npm 以外はマニフェストで判定する
                    (Test-ComponentInstalled -Manifest $manifest -ShortName "tool" -Packages $packages -InstallDir $installDir) | Should Be $true
                    # インストール先を渡さない場合は従来どおりマニフェストで判定する
                    (Test-ComponentInstalled -Manifest $manifest -ShortName "antfu-ni") | Should Be $true
                    # 依存元も実物で判定する (antfu-ni は削除済みなので pnpm の依存元にならない)
                    @(Get-Dependents -ShortName "pnpm" -Packages $packages -Manifest $manifest -InstallDir $installDir).Count | Should Be 0
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "Manage-Bin の起動時に npm -g の状態をマニフェストへ書き込まない" {
        It "Manage-Bin の起動時に npm -g の状態をマニフェストへ書き込まない" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    Set-Content -Path (Join-Path $installDir ".devbin-manifest.json") -Value '{"version":1,"components":{}}'
                    $directory = Join-Path $installDir "node_modules\minimist"
                    New-Item -ItemType Directory -Path $directory -Force | Out-Null
                    Set-Content -Path (Join-Path $directory "package.json") -Value '{"name":"minimist","version":"1.2.8"}'
                    $packages = @(New-TestPackage -ShortName "minimist" -Version "1.2.8" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "minimist" })

                    Mock Write-Manifest { $true }

                    $initialized = Initialize-ComponentManifest -InstallDir $installDir -Packages $packages
                    $initialized.Manifest.components.Count | Should Be 0
                    Assert-MockCalled Write-Manifest -Times 0 -Exactly -Scope It
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "npm -g で導入されたパッケージも Manage-Bin からアンインストールできる" {
        It "npm -g で導入されたパッケージも Manage-Bin からアンインストールできる" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $directory = Join-Path $installDir "node_modules\widdershins"
                    New-Item -ItemType Directory -Path $directory -Force | Out-Null
                    Set-Content -Path (Join-Path $directory "package.json") -Value '{"name":"widdershins","version":"4.0.1"}'
                    $packages = @(New-TestPackage -ShortName "widdershins" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "widdershins" })
                    $manifest = New-TestManifest

                    Mock Uninstall-NpmGlobalPackages { $true }
                    Mock Remove-DevbinComponentStorage { @() }
                    Mock Sync-ComponentManagerPath { }

                    Uninstall-Component -ShortName "widdershins" -Packages $packages -InstallDir $installDir -Manifest $manifest | Should Be $true
                    Assert-MockCalled Uninstall-NpmGlobalPackages -Times 1 -Exactly -Scope It
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "npm -g で削除されたパッケージは、記録が残っていても Manage-Bin から導入できる" {
        It "npm -g で削除されたパッケージは、記録が残っていても Manage-Bin から導入できる" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $packages = @(New-TestPackage -ShortName "widdershins" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "widdershins" })
                    $manifest = New-TestManifest -Components @{ widdershins = (New-TestManifestEntry -Files @("node_modules\widdershins")) }

                    Mock Resolve-ComponentSource { [pscustomobject]@{ Success = $false; ArchiveFile = $null } }

                    # 既にインストール済みとして省略されず、導入処理 (資材の確認) に進む
                    Install-Component -ShortName "widdershins" -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest -SkipDeps | Should Be $false
                    Assert-MockCalled Resolve-ComponentSource -Times 1 -Exactly -Scope It
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "アンインストールは要求したパッケージを npm uninstall -g で削除し、ファイル一覧による削除は行わない" {
        It "アンインストールは要求したパッケージを npm uninstall -g で削除し、ファイル一覧による削除は行わない" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $directory = Join-Path $installDir "node_modules\textlint"
                    New-Item -ItemType Directory -Path $directory -Force | Out-Null
                    Set-Content -Path (Join-Path $directory "package.json") -Value '{"name":"textlint","version":"15.8.0"}'
                    $packages = @(New-TestPackage -ShortName "textlint" -Extra @{
                        ExtractStrategy = "NpmInstall"
                        NpmPackage      = "textlint"
                        NpmDependencies = @("textlint-rule-preset-ja-spacing@^3.0.3")
                    })
                    $manifest = New-TestManifest -Components @{ textlint = (New-TestManifestEntry -Files @("node_modules\textlint")) }

                    Mock Uninstall-NpmGlobalPackages { $true }
                    Mock Remove-ComponentInstalledFiles { }
                    Mock Remove-DevbinComponentStorage { @() }
                    Mock Sync-ComponentManagerPath { }

                    Uninstall-Component -ShortName "textlint" -Packages $packages -InstallDir $installDir -Manifest $manifest | Should Be $true
                    Assert-MockCalled Uninstall-NpmGlobalPackages -Times 1 -Exactly -ParameterFilter {
                        ($PackageNames -join ",") -eq "textlint,textlint-rule-preset-ja-spacing"
                    }
                    Assert-MockCalled Remove-ComponentInstalledFiles -Times 0 -Exactly
                    $manifest.components.ContainsKey("textlint") | Should Be $false
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "npm のパッケージを削除できなければ、記録を残して失敗を返す" {
        It "npm のパッケージを削除できなければ、記録を残して失敗を返す" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $directory = Join-Path $installDir "node_modules\widdershins"
                    New-Item -ItemType Directory -Path $directory -Force | Out-Null
                    Set-Content -Path (Join-Path $directory "package.json") -Value '{"name":"widdershins","version":"4.0.1"}'
                    $packages = @(New-TestPackage -ShortName "widdershins" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "widdershins" })
                    $manifest = New-TestManifest -Components @{ widdershins = (New-TestManifestEntry -Files @("node_modules\widdershins")) }

                    Mock Uninstall-NpmGlobalPackages { $false }
                    Mock Remove-DevbinComponentStorage { @() }
                    Mock Sync-ComponentManagerPath { }

                    Uninstall-Component -ShortName "widdershins" -Packages $packages -InstallDir $installDir -Manifest $manifest | Should Be $false
                    $manifest.components.ContainsKey("widdershins") | Should Be $true
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "再インストールは npm に置き換えを任せ、先にファイルを削除しない" {
        It "再インストールは npm に置き換えを任せ、先にファイルを削除しない" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $packages = @(New-TestPackage -ShortName "widdershins" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "widdershins" })
                    $manifest = New-TestManifest -Components @{ widdershins = (New-TestManifestEntry -Files @("node_modules\widdershins")) }

                    Mock Sync-ComponentManagerPath { }
                    Mock Remove-ComponentInstalledFiles { }
                    Mock Install-Component { return $true }

                    Update-Component -ShortName "widdershins" -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest |
                        Should Be $true
                    Assert-MockCalled Remove-ComponentInstalledFiles -Times 0 -Exactly
                    Assert-MockCalled Install-Component -Times 1 -Exactly -ParameterFilter { $ShortName -eq "widdershins" }
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "導入はファイルの差分ではなく、要求したパッケージのディレクトリと実際の版を記録する" {
        It "導入はファイルの差分ではなく、要求したパッケージのディレクトリと実際の版を記録する" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $packages = @(New-TestPackage -ShortName "demo" -Version "1.0.0" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "@scope/demo" })
                    $manifest = New-TestManifest

                    Mock Resolve-ComponentSource { [pscustomobject]@{ Success = $true; ArchiveFile = $null } }
                    Mock Get-DirectorySnapshot { throw "snapshot must not be taken" }
                    Mock Initialize-DevbinComponentStorage { @() }
                    Mock Sync-ComponentManagerPath { }
                    Mock Invoke-PackageLifecycleScripts { }
                    Mock Invoke-ExtractStrategy {
                        $directory = Join-Path $BinDir "node_modules\@scope\demo"
                        New-Item -ItemType Directory -Path $directory -Force | Out-Null
                        Set-Content -Path (Join-Path $directory "package.json") -Value '{"name":"@scope/demo","version":"1.0.0"}'
                        return $true
                    }

                    Install-Component -ShortName "demo" -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest -SkipDeps |
                        Should Be $true
                    (@($manifest.components["demo"].files) -join ",") | Should Be "node_modules\@scope\demo"
                    $manifest.components["demo"].version | Should Be "1.0.0"
                    $manifest.components["demo"].archiveFile | Should Be "(npm install -g)"
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }

    Context "保存先の環境変数は配置より前に設定し、配置に失敗したら解除する" {
        It "配置より前に保存先を設定する" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $packages = @(New-TestPackage -ShortName "app")
                    $manifest = New-TestManifest
                    $global:DevbinTestCallOrder = New-Object System.Collections.ArrayList

                    Mock Resolve-ComponentSource { [pscustomobject]@{ Success = $true; ArchiveFile = $null } }
                    Mock Initialize-DevbinComponentStorage { [void]$global:DevbinTestCallOrder.Add("storage"); @("APP_HOME") }
                    Mock Sync-EnvironmentVariables { }
                    Mock Invoke-ExtractStrategy { [void]$global:DevbinTestCallOrder.Add("extract"); return $true }
                    Mock Sync-ComponentManagerPath { }
                    Mock Invoke-PackageLifecycleScripts { }

                    Install-Component -ShortName "app" -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest -SkipDeps |
                        Should Be $true
                    ($global:DevbinTestCallOrder -join ",") | Should Be "storage,extract"
                } finally {
                    Remove-Variable -Name DevbinTestCallOrder -Scope Global -ErrorAction SilentlyContinue
                    Remove-TestDirectory -Path $installDir
                }
            }
        }

        It "配置に失敗したら今回設定した保存先を解除する" {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                $installDir = New-TestDirectory
                try {
                    $packages = @(New-TestPackage -ShortName "app")
                    $manifest = New-TestManifest

                    Mock Resolve-ComponentSource { [pscustomobject]@{ Success = $true; ArchiveFile = $null } }
                    Mock Initialize-DevbinComponentStorage { @("APP_HOME") }
                    Mock Sync-EnvironmentVariables { }
                    Mock Set-DevbinUserEnvironmentValue { }
                    Mock Invoke-ExtractStrategy { return $false }

                    Install-Component -ShortName "app" -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest -SkipDeps |
                        Should Be $false
                    Assert-MockCalled Set-DevbinUserEnvironmentValue -Scope It -Times 1 -Exactly -ParameterFilter { $Name -eq "APP_HOME" -and [string]::IsNullOrEmpty($Value) }
                    $manifest.components["app"].inProgress | Should Be $true
                } finally {
                    Remove-TestDirectory -Path $installDir
                }
            }
        }
    }
}

Describe "-SkipRegistration" {

    # ユーザーの設定を変える関数の呼び出しを記録し、実際には何も変えません。
    function Register-TestRegistrationMocks {
        $global:DevbinTestCalls = New-Object System.Collections.ArrayList
        Mock Initialize-DevbinComponentStorage -ModuleName Devbin { [void]$global:DevbinTestCalls.Add("storage"); return @("APP_DATA") }
        Mock Sync-EnvironmentVariables -ModuleName Devbin { }
        Mock Set-ComponentEnvVars -ModuleName Devbin { [void]$global:DevbinTestCalls.Add("env") }
        Mock Sync-ComponentManagerPath -ModuleName Devbin { [void]$global:DevbinTestCalls.Add("path") }
        Mock Set-DevbinUserEnvironmentValue -ModuleName Devbin { [void]$global:DevbinTestCalls.Add("user") }
    }

    # app を計画から導入し、続けて再インストールします。戻り値: 導入と再インストールで呼ばれた関数、ファイル、記録
    function Invoke-TestRegistration {
        param([bool]$SkipRegistration)

        $root = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $root "subscripts"), (Join-Path $root "packages") -Force | Out-Null
            New-TestArchive -Path (Join-Path $root "packages\app-1.0.0.zip") -Entries @("app.exe")
            $installDir = Join-Path $root "bin"
            $manifest = New-TestManifest
            $arguments = @{
                Packages   = @(New-TestPackage -ShortName "app" -PathDirs @("app") -DetectFiles @("app\app.exe") -Extra @{
                    ExtractStrategy = "TargetDirectory"; TargetDirectory = "app"; EnvVars = @{ APP_HOME = "app" }
                })
                InstallDir = $installDir
                ScriptDir  = (Join-Path $root "subscripts")
                Manifest   = $manifest
            }
            # 指定しない呼び出しは、引数を渡さない形で確かめます。
            if ($SkipRegistration) { $arguments.SkipRegistration = $true }

            $states = foreach ($action in @("Install", "Reinstall")) {
                $global:DevbinTestCalls.Clear()
                $entry = [PSCustomObject]@{ Action = $action; ShortName = "app"; Name = "app"; IsLegacy = $false; KeepNames = @(); ReplacesRetired = $false; IsBroken = $false }
                $plan = [PSCustomObject]@{ Success = $true; Errors = @(); Retire = @(); Install = @(); Reinstall = @(); Uninstall = @(); Forget = @(); IsEmpty = $false }
                $plan.$action = @($entry)
                $outcome = Invoke-ComponentChangePlan -Plan $plan @arguments
                $saved = (Read-Manifest -InstallDir $installDir).components["app"]
                "${action}:$($outcome.Success):$($global:DevbinTestCalls -join '+')"
                "file=$(Test-Path (Join-Path $installDir 'app\app.exe')),version=$($saved.version),env=$(@($saved.envVars.Keys) -join '+'),inProgress=$([bool]$saved.inProgress)"
            }
            return ($states -join "|")
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    Register-TestRegistrationMocks
    $record = "file=True,version=1.0.0,env=APP_HOME,inProgress=False"

    It "指定した場合は、ユーザーの環境変数、PATH、データの保存先を設定せず、ファイルと記録は残す" {
        Invoke-TestRegistration -SkipRegistration $true | Should Be "Install:True:|$record|Reinstall:True:|$record"
    }

    It "指定しない場合は、これまでと同じく設定する" {
        Invoke-TestRegistration -SkipRegistration $false | Should Be "Install:True:storage+env+path|$record|Reinstall:True:path+storage+env+path|$record"
    }

    Remove-Variable -Name DevbinTestCalls -Scope Global -ErrorAction SilentlyContinue
}

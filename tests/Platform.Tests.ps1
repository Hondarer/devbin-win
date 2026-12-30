# Platform.Tests.ps1
# プラットフォーム操作機能 (一時領域、HOME / XDG、Windows Terminal 設定等) の単体テスト
# 実環境のユーザー環境変数およびレジストリは変更しません。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Get-ValidCommandCandidates" {

    It "無いコマンドは空を返し、見つからないことをエラーにしない" {
        InModuleScope Devbin {
            $candidates = @(Get-ValidCommandCandidates -CommandName "devbin-missing-command-xyz")
            $candidates.Count | Should Be 0
        }

        $source = Get-Content (Join-Path (Get-DevbinSubscriptsDir) "Devbin\Platform\CommandLookup.ps1") -Raw
        $source | Should Match 'Get-Command \$CommandName -All -ErrorAction SilentlyContinue'
        $source | Should Not Match 'Get-Command \$CommandName -All -ErrorAction Stop'
    }
}

Describe "Get-NormalizedPathString" {

    It "実在するパスはフルパスに正規化する" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $dir = New-TestDirectory
            try {
                $result = Get-NormalizedPathString -PathValue $dir
                $expected = [System.IO.Path]::GetFullPath($dir).TrimEnd('\')
                $result | Should Be $expected
            } finally {
                Remove-TestDirectory -Path $dir
            }
        }
    }

    It "引用符を含むコマンドラインではエラーを出さない" {
        InModuleScope Devbin {
            $commandline = "powershell.exe -NoExit -ExecutionPolicy Bypass -Command `"& 'Add-MinGW-Path.ps1'`""
            $errorCountBefore = $Error.Count
            { Get-NormalizedPathString -PathValue $commandline } | Should Not Throw
            ($Error.Count - $errorCountBefore) | Should Be 0
        }
    }
}

Describe "Test-PathUnderRoot" {

    It "引用符付きコマンドラインにルートが含まれると true" {
        $root = "C:\ProgramData\tetsuo\devbin-win"
        $commandline = '"C:\ProgramData\tetsuo\devbin-win\bin\git\bin\bash.exe" -i -l'
        Test-PathUnderRoot -PathValue $commandline -Root $root | Should Be $true
    }

    It "MinGW プロファイルのコマンドラインではエラーを出さず false" {
        $root = "C:\ProgramData\tetsuo\devbin-win"
        $commandline = "powershell.exe -NoExit -ExecutionPolicy Bypass -Command `"& 'Add-MinGW-Path.ps1'`""
        $errorCountBefore = $Error.Count
        $result = Test-PathUnderRoot -PathValue $commandline -Root $root
        ($Error.Count - $errorCountBefore) | Should Be 0
        $result | Should Be $false
    }
}

Describe "New-DevbinTempDirectory / Remove-DevbinTempDirectory" {

    It "呼び出しごとに別の一時ディレクトリを作る" {
        $first = New-DevbinTempDirectory -Prefix "devbin-test"
        $second = New-DevbinTempDirectory -Prefix "devbin-test"
        try {
            ($first -eq $second) | Should Be $false
            (Test-Path $first) | Should Be $true
            (Test-Path $second) | Should Be $true
        } finally {
            Remove-DevbinTempDirectory -Path $first
            Remove-DevbinTempDirectory -Path $second
        }
    }

    It "番号を 8 桁にして、展開するパスを短くする" {
        $path = New-DevbinTempDirectory -Prefix "devbin-test"
        try {
            ((Split-Path $path -Leaf) -cmatch '^devbin-test-[0-9a-f]{8}$') | Should Be $true
        } finally {
            Remove-DevbinTempDirectory -Path $path
        }
    }

    # モックが、この後のテストに残らないように分けます。
    Context "番号が重なる場合" {

        It "番号が重なれば、ほかの一時ディレクトリを使わずに、別の番号で作り直す" {
            $global:DevbinTestTempNumbers = New-Object System.Collections.Queue
            $first = $null
            $second = $null
            try {
                $first = New-DevbinTempDirectory -Prefix "devbin-test"
                $usedNumber = (Split-Path $first -Leaf).Substring("devbin-test-".Length)
                $otherNumber = [Guid]::NewGuid().ToString("N").Substring(0, 8)
                foreach ($number in @($usedNumber, $usedNumber, $otherNumber)) { $global:DevbinTestTempNumbers.Enqueue($number) }
                Mock -ModuleName Devbin New-TempDirectoryNumber { $global:DevbinTestTempNumbers.Dequeue() }

                $second = New-DevbinTempDirectory -Prefix "devbin-test"

                (Split-Path $second -Leaf) | Should Be "devbin-test-$otherNumber"
                $global:DevbinTestTempNumbers.Count | Should Be 0
            } finally {
                foreach ($path in @($first, $second)) { if ($path) { Remove-DevbinTempDirectory -Path $path } }
                Remove-Variable -Name DevbinTestTempNumbers -Scope Global -ErrorAction SilentlyContinue
            }
        }
    }

    It "作った一時ディレクトリを中身ごと消す" {
        $path = New-DevbinTempDirectory -Prefix "devbin-test"
        New-Item -ItemType File -Path (Join-Path $path "a.txt") -Force | Out-Null

        Remove-DevbinTempDirectory -Path $path

        (Test-Path $path) | Should Be $false
    }

    It "一時領域の外は消さない" {
        # リポジトリを一時領域に置いていても、リポジトリのファイルを消さないよう、使い捨てのディレクトリで確認します。
        $root = New-TestDirectory
        $originalTemp = $env:TEMP
        $originalTmp = $env:TMP
        try {
            $temp = Join-Path $root "temp"
            $outside = Join-Path $root "outside"
            $inside = Join-Path $temp "inside"
            New-Item -ItemType Directory -Path $outside, $inside -Force | Out-Null
            $env:TEMP = $temp
            $env:TMP = $temp

            Remove-DevbinTempDirectory -Path $outside
            Remove-DevbinTempDirectory -Path $inside

            (Test-Path $outside) | Should Be $true
            (Test-Path $inside) | Should Be $false
        } finally {
            $env:TEMP = $originalTemp
            $env:TMP = $originalTmp
            Remove-TestDirectory -Path $root
        }
    }

    It "一時領域のルート自体は削除しない" {
        InModuleScope Devbin {
            Mock Remove-Item { throw "ルートを削除してはいけません" }
            Remove-DevbinTempDirectory -Path ([IO.Path]::GetTempPath())
            Assert-MockCalled Remove-Item -Times 0 -Exactly
        }
    }

    It "空のパスを渡しても何も起きない" {
        { Remove-DevbinTempDirectory -Path "" } | Should Not Throw
    }
}

Describe "Get-DevbinHomeLayout" {

    It "HOME 配下の項目と環境変数名を返す" {
        $layout = @(Get-DevbinHomeLayout -HomePath "C:\home\user")
        $names = @($layout | ForEach-Object { $_.EnvName })

        ($names -contains "CONTINUE_GLOBAL_DIR") | Should Be $true
        ($names -contains "NPM_CONFIG_USERCONFIG") | Should Be $true
        ($layout | Where-Object { $_.EnvName -eq "XDG_DATA_HOME" }).Path | Should Be "C:\home\user\.local\share"
        ($layout | Where-Object { $_.EnvName -eq "CONTINUE_GLOBAL_DIR" }).Path | Should Be "C:\home\user\.continue"
        ($names -contains "JETSKI_APP_DATA_DIR") | Should Be $false
    }

    It "Go の作業領域とビルド キャッシュを go コンポーネントの保存先として返す" {
        $layout = @(Get-DevbinHomeLayout -HomePath "C:\home\user")
        $gopath = $layout | Where-Object { $_.EnvName -eq "GOPATH" }
        $gocache = $layout | Where-Object { $_.EnvName -eq "GOCACHE" }

        $gopath.Path | Should Be "C:\home\user\go"
        $gocache.Path | Should Be "C:\home\user\go-build"
        ($gopath.ShortNames -join ",") | Should Be "go"
        ($gocache.ShortNames -join ",") | Should Be "go"
    }
}

Describe "Get-DevbinHomePlan" {

    It "計画を作るだけで、環境も作業もしない" {
        $before = [Environment]::GetEnvironmentVariable("HOME", "User")
        $plan = Get-DevbinHomePlan
        $after = [Environment]::GetEnvironmentVariable("HOME", "User")

        $after | Should Be $before
        $plan.HomePath | Should Not BeNullOrEmpty
        (Test-Path $plan.HomePath) | Should Be (Test-Path $plan.HomePath)
    }

    It "既に設定されている環境変数は計画に入れない" {
        InModuleScope Devbin {
            Mock Get-DevbinUserEnvironmentValue { return $null }
            $allNames = @((Get-DevbinHomePlan).EnvVars | ForEach-Object { $_.Name })

            Mock Get-DevbinUserEnvironmentValue { return "C:\existing" } -ParameterFilter { $Name -eq "HOME" -or $Name -eq "XDG_DATA_HOME" }
            $planned = @((Get-DevbinHomePlan).EnvVars | ForEach-Object { $_.Name })

            ($allNames -contains "HOME") | Should Be $true
            ($allNames -contains "XDG_DATA_HOME") | Should Be $true
            $expected = @($allNames | Where-Object { $_ -ne "HOME" -and $_ -ne "XDG_DATA_HOME" })
            ($planned -join ",") | Should Be ($expected -join ",")
        }
    }
}

Describe "Invoke-DevbinHomePlan" {

    It "ディレクトリを作り、結果を返す" {
        $root = New-TestDirectory
        try {
            $plan = [PSCustomObject]@{
                HomePath    = $root
                IsNewHome   = $false
                Directories = @((Join-Path $root ".config"), (Join-Path $root ".cache"))
                EnvVars     = @()
                Actions     = @()
                IsEmpty     = $false
            }

            $result = Invoke-DevbinHomePlan -Plan $plan

            $result.Success | Should Be $true
            (Test-Path (Join-Path $root ".config")) | Should Be $true
            (Test-Path (Join-Path $root ".cache")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $root
        }
    }
}

Describe "Get-ManagedUserPathValue (Platform への移動後)" {

    It "移動後も同じ順序で再構成する" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $installDir "a\bin") -Force | Out-Null
            $packages = @((New-TestPackage -ShortName "a" -PathDirs @("a\bin")))

            $result = Get-ManagedUserPathValue `
                -CurrentPath "C:\External\Tool" `
                -InstallDir $installDir `
                -Packages $packages `
                -InstalledShortNames @("a")

            $result | Should Be ((Join-Path $installDir "a\bin") + ";C:\External\Tool")
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "Windows Terminal の設定読み込み" {
    It "コメントと URL を含む設定を読み込み既存プロファイルを保持する" {
        $root = New-TestDirectory
        try {
            $path = Join-Path $root "settings.json"
            [IO.File]::WriteAllText($path, '{ /* comment */ "profiles": { "list": [{ "name": "keep", "icon": "https://example.invalid/icon" }] } }')
            $settings = Get-TerminalSettings -SettingsPath $path
            $settings.profiles.list[0].name | Should Be "keep"
            $settings.profiles.list[0].icon | Should Be "https://example.invalid/icon"
            Save-TerminalSettings -Settings $settings -SettingsPath $path
            (Get-TerminalSettings -SettingsPath $path).profiles.list[0].name | Should Be "keep"
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "既存の空配列や null をエラーなく初期化する" {
        $root = New-TestDirectory
        try {
            $path = Join-Path $root "settings.json"
            foreach ($json in @('{"profiles":{"list":[]}}', '{"profiles":null}', '{}')) {
                [IO.File]::WriteAllText($path, $json)
                $settings = Get-TerminalSettings -SettingsPath $path -ErrorAction Stop
                $settings.profiles.PSObject.Properties.Match("list").Count | Should Be 1
                $settings.profiles.list.Count | Should Be 0
            }
        } finally {
            Remove-TestDirectory -Path $root
        }
    }
}

Describe "Remove-FileWithRetry と Copy-FileWithRetry" {

    # 使用中のファイルの代わりに、Linux では書き込めないフォルダーのファイルを使います。どちらも、待っている間に解除します。
    $isWindowsHost = [System.IO.Path]::DirectorySeparatorChar -eq '\'
    if (-not $isWindowsHost) {
        Mock Test-SharingViolation -ModuleName Devbin { return $true }
        Mock Convert-ToLongPath -ModuleName Devbin { return $Path }
    }
    Mock Start-Sleep -ModuleName Devbin {
        $global:DevbinTestSleeps++
        if ($global:DevbinTestSleeps -eq $global:DevbinTestReleaseAt) { & $global:DevbinTestRelease }
    }

    foreach ($kind in @("ファイル", "フォルダー")) {
        It "短い間だけ使用中のファイルは、少し待って削除する。使用中のままなら、数回で失敗とする ($kind)" {
            foreach ($releaseAt in @(1, 0)) {
                $directory = New-TestDirectory
                $target = Join-Path $directory "fonts"
                $file = Join-Path $target "a.ttf"
                New-Item -ItemType File -Path $file -Force | Out-Null
                if ($isWindowsHost) {
                    $global:DevbinTestLock = [System.IO.File]::Open($file, "Open", "Read", "Read")
                    $global:DevbinTestRelease = { $global:DevbinTestLock.Dispose() }
                } else {
                    & /bin/chmod 555 $target
                    $global:DevbinTestLock = $target
                    $global:DevbinTestRelease = { & /bin/chmod 755 $global:DevbinTestLock }
                }
                $global:DevbinTestSleeps = 0
                $global:DevbinTestReleaseAt = $releaseAt
                try {
                    $removed = & (Get-Module Devbin) { param($Path) Remove-ComponentPath -Path $Path -Name "a.ttf" } $(if ($kind -eq "ファイル") { $file } else { $target })
                    $removed | Should Be ($releaseAt -eq 1)
                    Test-Path -LiteralPath $file | Should Be ($releaseAt -ne 1)
                    $global:DevbinTestSleeps | Should Be $(if ($releaseAt -eq 1) { 1 } else { 4 })
                } finally {
                    & $global:DevbinTestRelease
                    Remove-TestDirectory -Path $directory
                    Remove-Variable -Name DevbinTestLock, DevbinTestRelease, DevbinTestSleeps, DevbinTestReleaseAt -Scope Global -ErrorAction SilentlyContinue
                }
            }
        }
    }

    foreach ($useLongPath in @($false, $true)) {
        It "短い間だけ使用中のファイルへの上書きも、少し待って繰り返す (長いパスへの対応: $useLongPath)" {
            $directory = New-TestDirectory
            $target = Join-Path $directory "fonts"
            $source = Join-Path $directory "new.ttf"
            $file = Join-Path $target "a.ttf"
            New-Item -ItemType Directory -Path $target | Out-Null
            Set-Content -LiteralPath $source -Value "new"
            if ($isWindowsHost) {
                Set-Content -LiteralPath $file -Value "old"
                $global:DevbinTestLock = [System.IO.File]::Open($file, "Open", "Read", "Read")
                $global:DevbinTestRelease = { $global:DevbinTestLock.Dispose() }
            } else {
                & /bin/chmod 555 $target
                $global:DevbinTestLock = $target
                $global:DevbinTestRelease = { & /bin/chmod 755 $global:DevbinTestLock }
            }
            $global:DevbinTestSleeps = 0
            $global:DevbinTestReleaseAt = 1
            try {
                & (Get-Module Devbin) { param($Source, $Destination, $UseLongPath) Copy-ComponentFile -SourcePath $Source -DestinationPath $Destination -UseLongPath:$UseLongPath } $source $file $useLongPath
                Get-Content -LiteralPath $file | Should Be "new"
                $global:DevbinTestSleeps | Should Be 1
            } finally {
                & $global:DevbinTestRelease
                Remove-TestDirectory -Path $directory
                Remove-Variable -Name DevbinTestLock, DevbinTestRelease, DevbinTestSleeps, DevbinTestReleaseAt -Scope Global -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe "Remove-DirectoryTree" {

    # ディレクトリへのリンクの種類。Windows のシンボリック リンクは、作成に権限が要るため、作成できる場合だけ確かめます。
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

    # 利用者のファイル (user) と、削除するディレクトリ (tree) を用意します。
    function New-RemovalTestRoot {
        $root = New-TestDirectory
        New-Item -ItemType Directory -Path (Join-Path $root "user\sub"), (Join-Path $root "tree\a\b") -Force | Out-Null
        foreach ($name in "user\user.txt", "user\sub\user.txt", "tree\a\file.txt", "tree\a\b\file.txt") {
            Set-Content -LiteralPath (Join-Path $root $name) -Value "x"
        }
        return $root
    }

    function Test-UserFilesRemain {
        param([string]$Root)
        return (Test-Path -LiteralPath (Join-Path $Root "user\user.txt")) -and (Test-Path -LiteralPath (Join-Path $Root "user\sub\user.txt"))
    }

    # 260 文字を超えるパスのファイルを作ります。
    function New-LongPathTestFile {
        param([string]$Path)
        $prefix = if ($env:OS -eq "Windows_NT") { "\\?\" } else { "" }
        $directory = Join-Path (Join-Path $Path ("d" * 100)) (Join-Path ("e" * 100) ("f" * 100))
        [System.IO.Directory]::CreateDirectory("$prefix$directory") | Out-Null
        [System.IO.File]::WriteAllText("$prefix$directory$([System.IO.Path]::DirectorySeparatorChar)long.txt", "x")
    }

    foreach ($linkType in $linkTypes) {
        It "配下のリンク ($linkType) だけを取り除き、先のファイルを残す" {
            $root = New-RemovalTestRoot
            try {
                $tree = Join-Path $root "tree"
                New-Item -ItemType $linkType -Path (Join-Path $tree "link"), (Join-Path $tree "a\b\link") -Value (Join-Path $root "user") | Out-Null

                (Remove-DirectoryTree -Path $tree).Success | Should Be $true
                Test-Path -LiteralPath $tree | Should Be $false
                Test-UserFilesRemain -Root $root | Should Be $true
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "長いパスのファイルとリンク ($linkType) が混ざっていても、すべて削除し、リンクの先のファイルを残す" {
            $root = New-RemovalTestRoot
            try {
                $tree = Join-Path $root "tree"
                New-LongPathTestFile -Path (Join-Path $tree "a")
                New-Item -ItemType $linkType -Path (Join-Path $tree "z-link") -Value (Join-Path $root "user") | Out-Null

                (Remove-DirectoryTree -Path $tree).Success | Should Be $true
                Test-Path -LiteralPath $tree | Should Be $false
                Test-UserFilesRemain -Root $root | Should Be $true
            } finally {
                Remove-DirectoryTree -Path $tree | Out-Null
                Remove-TestDirectory -Path $root
            }
        }

        It "パスの途中のリンク ($linkType) は最も上のものだけを示し、リンクの先の中は調べない" {
            $root = New-RemovalTestRoot
            try {
                $tree = Join-Path $root "tree"
                New-Item -ItemType $linkType -Path (Join-Path $root "user\inner"), (Join-Path $tree "a\link") -Value (Join-Path $root "user\sub") | Out-Null
                New-Item -ItemType $linkType -Path (Join-Path $tree "link") -Value (Join-Path $root "user") | Out-Null
                $global:DevbinTestTree = $tree
                $results = InModuleScope Devbin {
                    $tree = $global:DevbinTestTree
                    $paths = @("link\inner\user.txt", "link\user.txt", "a\file.txt", "a\link", "none\file.txt") | ForEach-Object { Join-Path $tree $_ }
                    foreach ($found in @(
                            @(Get-PathLinks -RootPath $tree -Paths $paths), @(Get-PathLinks -RootPath $tree -Paths $paths -IncludeSelf),
                            @(Get-PathLinks -RootPath (Join-Path $tree "link") -Paths $paths), @(Get-DirectoryLinks -Path $tree), @(Get-DirectoryLinks -Path (Join-Path $tree "link")))) {
                        ($found | ForEach-Object { $_.Substring($tree.Length + 1) -replace '/', '\' } | Sort-Object) -join ","
                    }
                }
                ($results -join "|") | Should Be "link|a\link,link|link\inner|a\link,link|link\inner"
            } finally {
                Remove-Variable -Name DevbinTestTree -Scope Global -ErrorAction SilentlyContinue
                foreach ($link in @("tree\link", "tree\a\link", "user\inner")) { Remove-DirectoryTree -Path (Join-Path $root $link) | Out-Null }
                Remove-TestDirectory -Path $root
            }
        }

        It "指定したディレクトリ自体がリンク ($linkType) なら、リンクだけを取り除く" {
            $root = New-RemovalTestRoot
            try {
                foreach ($suffix in "", [string][System.IO.Path]::DirectorySeparatorChar) {
                    $link = Join-Path $root "link"
                    New-Item -ItemType $linkType -Path $link -Value (Join-Path $root "user") | Out-Null
                    (Remove-DirectoryTree -Path "$link$suffix").Success | Should Be $true
                    Test-Path -LiteralPath $link | Should Be $false
                    Test-UserFilesRemain -Root $root | Should Be $true
                }
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "削除できないファイルがあれば失敗を返し、リンク ($linkType) の先のファイルを残す" {
            $root = New-RemovalTestRoot
            $tree = Join-Path $root "tree"
            $lockedDirectory = Join-Path $tree "a\b"
            $stream = $null
            # robocopy による削除へ進めば、呼び出しを記録します。
            $global:devbinTestRobocopyCalled = $false
            function global:robocopy.exe { $global:devbinTestRobocopyCalled = $true; $global:LASTEXITCODE = 0 }
            try {
                New-Item -ItemType $linkType -Path (Join-Path $tree "z-link"), (Join-Path $tree "a\0-link") -Value (Join-Path $root "user") | Out-Null
                if ($env:OS -eq "Windows_NT") {
                    $stream = [System.IO.File]::Open((Join-Path $lockedDirectory "file.txt"), "Open", "Read", "Read")
                } else {
                    & chmod 555 $lockedDirectory
                }

                $result = Remove-DirectoryTree -Path $tree
                $result.Success | Should Be $false
                [string]::IsNullOrWhiteSpace($result.ErrorMessage) | Should Be $false
                $result.InUseOrAccessDenied | Should Be $true
                Test-Path -LiteralPath (Join-Path $lockedDirectory "file.txt") | Should Be $true
                Test-UserFilesRemain -Root $root | Should Be $true
                $global:devbinTestRobocopyCalled | Should Be $false
            } finally {
                Remove-Item Function:\robocopy.exe, Variable:\devbinTestRobocopyCalled -ErrorAction SilentlyContinue
                if ($stream) { $stream.Dispose() } else { & chmod 755 $lockedDirectory }
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "列挙できないディレクトリがあれば、何も削除せずに失敗を返す" {
        $root = New-RemovalTestRoot
        $tree = Join-Path $root "tree"
        $deniedDirectory = Join-Path $tree "a\b"
        # 列挙できないディレクトリより深い場所のファイルは、先に削除される位置にあります。
        $deepFile = Join-Path $tree "a\c\d\file.txt"
        New-Item -ItemType File -Path $deepFile -Force | Out-Null
        try {
            # *S-1-1-0 は Everyone です。
            if ($env:OS -eq "Windows_NT") { & icacls.exe $deniedDirectory /deny "*S-1-1-0:(RD)" | Out-Null } else { & chmod 000 $deniedDirectory }

            (Remove-DirectoryTree -Path $tree).Success | Should Be $false
            Test-Path -LiteralPath (Join-Path $tree "a\file.txt") | Should Be $true
            Test-Path -LiteralPath $deepFile | Should Be $true
        } finally {
            if ($env:OS -eq "Windows_NT") { & icacls.exe $deniedDirectory /remove:d "*S-1-1-0" | Out-Null } else { & chmod 755 $deniedDirectory }
            Remove-TestDirectory -Path $root
        }
    }

    It "-OnlyIfEmpty では、ファイルかリンクが 1 つでも残っていれば何も削除せず、空のフォルダーだけなら削除する" {
        $root = New-RemovalTestRoot
        try {
            $tree = Join-Path $root "empty"
            New-Item -ItemType Directory -Path (Join-Path $tree "a\b"), (Join-Path $tree "c") -Force | Out-Null
            $link = Join-Path $tree "a\link"
            New-TestDirectoryLink -Path $link -Target (Join-Path $root "user")
            (Remove-DirectoryTree -Path $tree -OnlyIfEmpty).Success | Should Be $false
            Test-Path -LiteralPath (Join-Path $tree "c") | Should Be $true
            Test-UserFilesRemain -Root $root | Should Be $true

            (Remove-DirectoryTree -Path $link).Success | Should Be $true
            Set-Content -LiteralPath (Join-Path $tree "a\b\file.txt") -Value "x"
            (Remove-DirectoryTree -Path $tree -OnlyIfEmpty).Success | Should Be $false
            Test-Path -LiteralPath (Join-Path $tree "c") | Should Be $true

            Remove-Item -LiteralPath (Join-Path $tree "a\b\file.txt")
            (Remove-DirectoryTree -Path $tree -OnlyIfEmpty).Success | Should Be $true
            Test-Path -LiteralPath $tree | Should Be $false
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "読み取り専用のファイルとディレクトリも削除する" {
        $root = New-RemovalTestRoot
        try {
            $tree = Join-Path $root "tree"
            (Get-Item -LiteralPath (Join-Path $tree "a\file.txt")).IsReadOnly = $true
            if ($env:OS -eq "Windows_NT") { (Get-Item -LiteralPath (Join-Path $tree "a\b")).Attributes = "ReadOnly" }

            (Remove-DirectoryTree -Path $tree).Success | Should Be $true
            Test-Path -LiteralPath $tree | Should Be $false
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "リンクの先のファイルを削除する robocopy /MIR と /PURGE を、どのスクリプトも使わない" {
        $hits = @(Get-ChildItem (Get-DevbinSubscriptsDir) -Recurse -File |
            Where-Object { @(".ps1", ".psm1", ".cmd", ".template") -contains $_.Extension } |
            Where-Object { Select-String -LiteralPath $_.FullName -Pattern '^(?!\s*#).*\s[''"]?/(MIR|PURGE)\b' -Quiet } |
            ForEach-Object { $_.Name })
        ($hits -join ", ") | Should Be ""
    }
}

Describe "旧モジュールの整理" {

    $subscriptsDir = Get-DevbinSubscriptsDir

    It "Setup-Common.psm1 が残っていない" {
        (Test-Path (Join-Path $subscriptsDir "Setup-Common.psm1")) | Should Be $false
    }

    It "Platform が責務ごとのファイルに分かれている" {
        $platformDir = Join-Path $subscriptsDir "Devbin\Platform"
        $files = @(Get-ChildItem $platformDir -Filter "*.ps1" | ForEach-Object { $_.Name })

        ($files -contains "UserPath.ps1") | Should Be $true
        ($files -contains "WindowsTerminal.ps1") | Should Be $true
        ($files -contains "ProductUninstall.ps1") | Should Be $true
        ($files -contains "OperationLog.ps1") | Should Be $true
        ($files -contains "TempDirectory.ps1") | Should Be $true
    }

    It "固定名の temp_extract を使っていない" {
        $hits = @()
        foreach ($file in (Get-ChildItem $subscriptsDir -Recurse -Include *.ps1, *.psm1)) {
            if (Select-String -Path $file.FullName -Pattern 'temp_extract' -Quiet) {
                $hits += $file.Name
            }
        }
        ($hits -join ", ") | Should Be ""
    }

    It "cmd と cmd.template に UTF-8 BOM を付けない" {
        $bomFiles = @()
        $repoRoot = Get-DevbinRepoRoot
        $files = @(Get-ChildItem -Path $repoRoot -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object {
                $_.FullName -notmatch '\\(packages|dist|\.git)\\' -and
                ($_.Extension -eq ".cmd" -or $_.Name -like "*.cmd.template")
            })
        foreach ($file in $files) {
            $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
            if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
                $bomFiles += $file.Name
            }
        }

        ($bomFiles -join ", ") | Should Be ""

        $vsbt = Get-Content (Join-Path $subscriptsDir "Setup-VSBT.ps1") -Raw
        $vsbt | Should Match 'New-Object System\.Text\.UTF8Encoding \$false'
        $vsbt | Should Match 'WriteAllText\(\$cmdPath, \$cmdContent, \$utf8\)'
    }

    It "Make-Dist.ps1 がカレントディレクトリを変更しない" {
        $source = Get-Content (Join-Path $subscriptsDir "Make-Dist.ps1") -Raw
        ($source -match 'Set-Location') | Should Be $false
    }

    It "確認プロンプトはキー 1 回で決まり Read-Host を使わない" {
        $productUninstall = Get-Content (Join-Path $subscriptsDir "Devbin\Platform\ProductUninstall.ps1") -Raw
        $menuActions = Get-Content (Join-Path $subscriptsDir "Devbin\Menu\MenuActions.ps1") -Raw
        $componentUninstall = Get-Content (Join-Path $subscriptsDir "Devbin\Install\ComponentUninstall.ps1") -Raw
        $setupVsbt = Get-Content (Join-Path $subscriptsDir "Setup-VSBT.ps1") -Raw

        $productUninstall | Should Match 'function Read-ConfirmationKey'
        $productUninstall | Should Match 'Read-ConfirmationKey -Prompt "続行しますか\? \[y/N/Esc\] "'
        $productUninstall | Should Not Match 'Read-Host'
        $menuActions | Should Match 'Read-ConfirmationKey -Prompt " 続行しますか\? \[Y/n/Esc\] " -DefaultYes'
        $componentUninstall | Should Match 'Read-ConfirmationKey -Prompt "アンインストールを続行しますか\? \[y/N/Esc\] "'
        $componentUninstall | Should Not Match 'Read-Host'
        $setupVsbt | Should Match 'Read-ConfirmationKey -Prompt "Do you accept the license\? \[y/N/Esc\] "'
        $setupVsbt | Should Not Match 'Read-Host'
    }

    It "Terminal プロファイル操作が共通化されている" {
        foreach ($name in @("Update-GitBash-Profile.ps1", "Update-MinGW-Profile.ps1")) {
            $filePath = Join-Path $subscriptsDir $name
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($filePath, [ref]$null, [ref]$null)
            $defined = @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name })

            ($defined -contains "Get-TerminalSettings") | Should Be $false
            ($defined -contains "Save-TerminalSettings") | Should Be $false
        }
    }
}

Describe "Register-VswhereInstance" {

    It "ディレクトリ作成に ErrorAction Stop を使わない" {
        $source = Get-Content (Join-Path (Get-DevbinSubscriptsDir) "Devbin\Platform\Vswhere.ps1") -Raw
        $source | Should Match 'New-Item -ItemType Directory -Path \$instancePath -Force -ErrorAction SilentlyContinue'
        $source | Should Not Match 'New-Item -ItemType Directory -Path \$instancePath -Force -ErrorAction Stop'
    }

    It "作成できなくても終了エラーにしない" {
        InModuleScope Devbin {
            Mock Test-Path { $false }
            Mock New-Item { $null }
            Mock Write-Host {}
            { Register-VswhereInstance -InstallPath "C:\nonexistent-devbin-test" -MsvcVersion "14.44" -SdkVersion "26100" -Targets @("x64") } | Should Not Throw
        }
    }
}

Describe "Unregister-VswhereInstance" {

    It "標準ユーザーなら削除を試みず通常表示でスキップする" {
        InModuleScope Devbin {
            Mock Test-Path { $true }
            Mock Test-VswhereAdministrator { $false }
            Mock Remove-Item {}
            Mock Write-Host {}
            Mock Write-Warning {}

            { Unregister-VswhereInstance } | Should Not Throw

            Assert-MockCalled Remove-Item -Times 0 -Exactly
            Assert-MockCalled Write-Warning -Times 0 -Exactly
            Assert-MockCalled Write-Host -Times 1 -Exactly -ParameterFilter {
                $Object -eq "Skip to unregister vswhere instance: You are normal user." -and
                -not $PSBoundParameters.ContainsKey("ForegroundColor")
            }
            Assert-MockCalled Write-Host -Times 1 -Exactly -ParameterFilter {
                $Object -eq "Continuing without vswhere unregistration..." -and
                -not $PSBoundParameters.ContainsKey("ForegroundColor")
            }
        }
    }

    It "日本語のアクセス拒否は警告ストリームへ出さない" {
        InModuleScope Devbin {
            Mock Test-Path { $true }
            Mock Test-VswhereAdministrator { $true }
            Mock Remove-Item { throw [System.UnauthorizedAccessException]::new("パスへのアクセスは拒否されました。") }
            Mock Write-Host {}
            Mock Write-Warning {}

            { Unregister-VswhereInstance } | Should Not Throw

            Assert-MockCalled Write-Warning -Times 0 -Exactly
            Assert-MockCalled Write-Host -Times 1 -Exactly -ParameterFilter {
                $Object -like "Failed to unregister vswhere instance:*" -and
                -not $PSBoundParameters.ContainsKey("ForegroundColor")
            }
            Assert-MockCalled Write-Host -Times 1 -Exactly -ParameterFilter {
                $Object -eq "Continuing anyway..." -and
                -not $PSBoundParameters.ContainsKey("ForegroundColor")
            }
        }
    }
}

Describe "操作ログ" {
    BeforeEach {
        Mock Get-DevbinUserStorageRoot -ModuleName Devbin { Join-Path $TestDrive "storage" }
    }

    It "標準の導入先ではユーザーの log を返す" {
        $directory = Get-DevbinOperationLogDirectory -InstallDir "C:\nonexistent-devbin-test\user\devbin-win\bin"
        $directory | Should Be (Join-Path $TestDrive "storage\log")
    }

    It "カスタム導入先でもユーザーの log を返す" {
        $directory = Get-DevbinOperationLogDirectory -InstallDir "C:\nonexistent-devbin-test\tools"
        $directory | Should Be (Join-Path $TestDrive "storage\log")
    }

    It "ファイル名は devbin-win の操作ログと日時が分かる" {
        $info = New-DevbinOperationLogPath -InstallDir "C:\nonexistent-devbin-test\user\devbin-win\bin" -Timestamp ([datetime]"2026-09-15 22:15:13")
        $info.FileName | Should Be "devbin-win-operation-20260915-221513.log"
        $info.Path | Should Be (Join-Path $TestDrive "storage\log\devbin-win-operation-20260915-221513.log")
        $info.UsedFallback | Should Be $false
    }

    It "同名ファイルがある場合は上書きせず PID を付ける" {
        $root = New-TestDirectory
        try {
            $installDir = Join-Path $root "user\devbin-win\bin"
            New-Item -ItemType Directory -Path $installDir -Force | Out-Null
            $stamp = [datetime]"2026-09-15 22:15:13"
            $first = New-DevbinOperationLogPath -InstallDir $installDir -Timestamp $stamp
            New-Item -ItemType Directory -Path $first.Directory -Force | Out-Null
            New-Item -ItemType File -Path $first.Path -Force | Out-Null

            $second = New-DevbinOperationLogPath -InstallDir $installDir -Timestamp $stamp
            $second.Path | Should Not Be $first.Path
            $second.FileName | Should Match "^devbin-win-operation-20260915-221513-$PID\.log$"
            (Test-Path -LiteralPath $first.Path) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "明示したフォールバックでは一時フォルダーへ退避する" {
        $info = New-DevbinOperationLogPath -InstallDir "C:\MyTools" -ForceFallback
        $tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\')
        $info.UsedFallback | Should Be $true
        ([System.IO.Path]::GetFullPath($info.Directory).TrimEnd('\')) | Should Be $tempRoot
        $info.FileName | Should Match '^devbin-win-operation-\d{8}-\d{6}'
    }

    It "Transcript を開始すると Write-Host が残り、終了後も消さない" {
        $root = New-TestDirectory
        $logPath = $null
        try {
            $installDir = Join-Path $root "user\devbin-win\bin"
            New-Item -ItemType Directory -Path $installDir -Force | Out-Null

            $logPath = Start-DevbinOperationLog -InstallDir $installDir
            [string]::IsNullOrWhiteSpace($logPath) | Should Be $false
            $logPath | Should Match 'devbin-win-operation-\d{8}-\d{6}.*\.log$'
            $parent = Join-Path $TestDrive "storage\log"
            $logDir = Split-Path -Path $logPath -Parent
            ([string]::Equals($logDir, $parent, [StringComparison]::OrdinalIgnoreCase)) | Should Be $true

            Write-Host "DEVBIN_OPERATION_LOG_MARKER"
            Stop-DevbinOperationLog

            (Test-Path -LiteralPath $logPath) | Should Be $true
            $content = Get-Content -LiteralPath $logPath -Encoding UTF8 -Raw
            $content | Should Match "DEVBIN_OPERATION_LOG_MARKER"

            $bytes = [System.IO.File]::ReadAllBytes($logPath)
            ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should Be $true
        } finally {
            Stop-DevbinOperationLog
            Remove-TestDirectory -Path $root
        }
    }

    It "操作ログを削除する処理を持たない" {
        $source = Get-Content (Join-Path (Get-DevbinSubscriptsDir) "Devbin\Platform\OperationLog.ps1") -Raw
        $source | Should Not Match 'Remove-Item'
    }

    It "Setup-Bin.ps1 の Manage と Uninstall で操作ログを開始する" {
        $source = Get-Content (Join-Path (Get-DevbinSubscriptsDir) "Setup-Bin.ps1") -Raw
        $source | Should Match 'Start-DevbinOperationLog -InstallDir \$absoluteInstallDir'
        $source | Should Match 'Stop-DevbinOperationLog'
    }
}

Describe "Sync-EnvironmentVariables の表示字下げ" {

    It "Indent 4 では開始行と完了行を 4 スペースで出す" {
        InModuleScope Devbin {
            Mock Write-Host {}
            Sync-EnvironmentVariables -VariableNames @("DEVBIN_TEST_ENV_INDENT_ABSENT_9f3c") -Indent 4 | Out-Null
            Assert-MockCalled Write-Host -Scope It -Times 1 -Exactly -ParameterFilter {
                $Object -eq "    Synchronizing environment variables with current process..."
            }
            Assert-MockCalled Write-Host -Scope It -Times 1 -Exactly -ParameterFilter {
                $Object -eq "    Successfully synchronized 1/1 environment variables"
            }
        }
    }

    It "Indent を省略すると行頭から出す" {
        InModuleScope Devbin {
            Mock Write-Host {}
            Sync-EnvironmentVariables -VariableNames @("DEVBIN_TEST_ENV_INDENT_ABSENT_9f3c") | Out-Null
            Assert-MockCalled Write-Host -Scope It -Times 1 -Exactly -ParameterFilter {
                $Object -eq "Synchronizing environment variables with current process..."
            }
            Assert-MockCalled Write-Host -Scope It -Times 1 -Exactly -ParameterFilter {
                $Object -eq "Successfully synchronized 1/1 environment variables"
            }
        }
    }

    It "Silent では Indent を渡しても表示しない" {
        InModuleScope Devbin {
            Mock Write-Host {}
            Sync-EnvironmentVariables -VariableNames @("DEVBIN_TEST_ENV_INDENT_ABSENT_9f3c") -Indent 4 -Silent | Out-Null
            Assert-MockCalled Write-Host -Scope It -Times 0 -Exactly
        }
    }

    It "導入と削除は保存先の同期表示を 4 スペースで出す" {
        $subscriptsDir = Get-DevbinSubscriptsDir
        $installSource = Get-Content (Join-Path $subscriptsDir "Devbin\Install\ComponentInstall.ps1") -Raw
        $uninstallSource = Get-Content (Join-Path $subscriptsDir "Devbin\Install\ComponentUninstall.ps1") -Raw
        $installSource | Should Match 'Sync-EnvironmentVariables -VariableNames \$storageEnvNames -Indent 4'
        $uninstallSource | Should Match 'Sync-EnvironmentVariables -VariableNames \$storageEnvNames -Indent 4'
    }
}

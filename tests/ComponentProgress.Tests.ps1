# ComponentProgress.Tests.ps1
# 導入、再インストール、アンインストールの途中で強制的に終了した場合の続きのテスト

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "途中で強制的に終了した場合の続き" {

    # 強制的に終了すると、その時点のファイル、記録、環境変数だけが残ります。
    # 処理の境目ごとに、これらを丸ごと写し、写しへ戻してから記録を読み直して続けることで、強制終了を再現します。
    $global:DevbinTestSave = {
        param([switch]$BeforeDirectoryRemoval)
        if (-not $global:DevbinTestRun.Recording) { return }
        Save-TestSnapshot
        if (-not $BeforeDirectoryRemoval) { return }

        # フォルダーごと削除する途中で終了した状態として、最初の 1 つだけを消した状態と、最後の 1 つだけが残る状態も写します。
        $installDir = Join-Path $global:DevbinTestRun.State "bin"
        $components = (Read-Manifest -InstallDir $installDir).components
        $directories = @($components.Keys | Where-Object { $components[$_].inProgress } | ForEach-Object { $components[$_].files } | Where-Object { Test-Path -LiteralPath (Join-Path $installDir $_) -PathType Container })
        $files = @($directories | ForEach-Object { Get-ChildItem -LiteralPath (Join-Path $installDir $_) -Recurse -File -Force } | ForEach-Object { $_.FullName })
        if ($files.Count -lt 2) { return }
        foreach ($removed in @(@($files[0]), @($files | Select-Object -Skip 1), @($files | Select-Object -First ($files.Count - 1)))) {
            Save-TestSnapshot -RemovedFiles $removed
        }
    }

    function Save-TestSnapshot {
        param([string[]]$RemovedFiles = @())
        $snapshot = Join-Path $global:DevbinTestRun.Root "snapshots\$($global:DevbinTestRun.Snapshots.Count)"
        $manifestPath = Get-ChildItem -LiteralPath (Join-Path $global:DevbinTestRun.State "bin") -File -Force | Where-Object { $_.Name -match "manifest\.json$" }
        $signature = "$(Get-TestStateText)`n$(Get-Content -LiteralPath $manifestPath.FullName -Raw)`n$RemovedFiles"
        # 前と同じ状態は、2 度調べません。
        if ($global:DevbinTestRun.Signature -eq $signature) { return }
        $global:DevbinTestRun.Signature = $signature
        Copy-Item -LiteralPath $global:DevbinTestRun.State -Destination $snapshot -Recurse -Force
        foreach ($file in $RemovedFiles) { Remove-Item -LiteralPath ($snapshot + $file.Substring($global:DevbinTestRun.State.Length)) -Force }
        $global:DevbinTestRun.Snapshots += $snapshot
    }

    # もう使わない写しは、-Move で複製の時間を省きます。
    function Restore-TestSnapshot {
        param([string]$Snapshot, [switch]$Move)
        Remove-TestDirectory -Path $global:DevbinTestRun.State
        if ($Move) {
            Move-Item -LiteralPath $Snapshot -Destination $global:DevbinTestRun.State
        } else {
            Copy-Item -LiteralPath $Snapshot -Destination $global:DevbinTestRun.State -Recurse -Force
        }
    }

    # 環境変数の代わりに使うファイルです。
    function Get-TestEnvironment {
        $values = @{}
        foreach ($line in @(Get-Content -LiteralPath (Join-Path $global:DevbinTestRun.State "environment.txt") -ErrorAction SilentlyContinue)) {
            $name, $value = $line -split "=", 2
            $values[$name] = $value
        }
        return $values
    }

    function Set-TestEnvironment {
        param([hashtable]$Values)
        $current = Get-TestEnvironment
        foreach ($name in $Values.Keys) {
            if ($Values[$name]) { $current[$name] = $Values[$name] } else { $current.Remove($name) }
        }
        Set-Content -LiteralPath (Join-Path $global:DevbinTestRun.State "environment.txt") -Value @($current.Keys | ForEach-Object { "$_=$($current[$_])" })
    }

    # 配布物を除くファイル、環境変数、導入の記録を、比べられる文字列にします。
    function Get-TestStateText {
        $state = $global:DevbinTestRun.State
        $files = Get-ChildItem -LiteralPath $state -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($state.Length + 1) -replace '/', '\' } |
            Where-Object { $_ -notmatch "^bin\\packages\\|^environment\.txt$|manifest\.json$" } | Join-SortedText
        # 公式の導入先 (home) のフォルダーは、ほかのツールと共有するため、空になっても残します。
        $emptyDirectories = Get-ChildItem -LiteralPath (Join-Path $state "bin") -Recurse -Directory -Force | Where-Object { @(Get-ChildItem -LiteralPath $_.FullName -Force).Count -eq 0 } |
            ForEach-Object { $_.FullName.Substring($state.Length + 1) -replace '/', '\' } | Where-Object { $_ -ne "bin\packages" } | Join-SortedText
        $environment = Get-TestEnvironment
        $components = (Read-Manifest -InstallDir (Join-Path $state "bin")).components
        $records = $components.Keys | ForEach-Object {
            $record = $components[$_]
            "$_ $($record.version) $($record.archiveFile) [$($record.files | Join-SortedText)] [$($record.emptyDirectories | Join-SortedText)] [$($record.envVars.Keys | Join-SortedText)] $($record.inProgress)"
        } | Join-SortedText
        return "files: $files`nempty directories: $emptyDirectories`nenvironment: $($environment.Keys | ForEach-Object { "$_=$($environment[$_])" } | Join-SortedText)`nrecords: $records"
    }

    function New-TestProgressState {
        param([hashtable]$Case)
        $installDir = Join-Path $global:DevbinTestRun.State "bin"
        $packages = @($Case.Packages)
        $manifest = (Initialize-ComponentManifest -InstallDir $installDir -Packages $packages).Manifest
        return (New-TestMenuState -Fixture @{ Packages = $packages; InstallDir = $installDir; Manifest = $manifest })
    }

    # 画面を開き、すべての部品を選択するか、すべての選択を外して適用し、適用の後の状態を返します。
    # Reinstall には、再インストールを選ぶ部品を指定します。指定しない部品は、画面を開いたときに選ばれている操作のままにします。
    # State には、すでに画面を開いている場合の状態を指定します。
    function Invoke-TestProgressApply {
        param([hashtable]$Case, [bool]$Checked, [string]$Reinstall = "", $State)
        $state = if ($State) { $State } else { New-TestProgressState -Case $Case }
        foreach ($name in $Case.Names) {
            $state.Checked[$name] = $Checked
            if (-not $Checked) { $state.Reinstall[$name] = $false }
        }
        if ($Reinstall) { $state.Reinstall[$Reinstall] = $true }
        if (-not (Invoke-TestMenuApply -State $state).Success) { throw "適用に失敗しました" }
        return (Get-TestStateText)
    }

    # 名前の順に 1 つずつファイルを置き、置くたびに、強制的に終了した場合の状態を写します。
    function New-TestPlacedFiles {
        param([string[]]$Paths)
        foreach ($path in $Paths) {
            New-Item -ItemType File -Path $path -Force | Out-Null
            & $global:DevbinTestSave
        }
    }

    # モジュールの中で動くモックから、このファイルの関数を呼び出します。
    $global:DevbinTestCall = { param([string]$Name, [hashtable]$Parameters) & $Name @Parameters }

    Mock Get-DevbinHomeDirectory -ModuleName Devbin { return (Join-Path $global:DevbinTestRun.State "home") }
    Mock Get-ChangePlanMissingSources -ModuleName Devbin { }
    Mock Resolve-ComponentSource -ModuleName Devbin { return [PSCustomObject]@{ Success = $true; ArchiveFile = (Join-Path $PackagesDir "$ShortName-1.0.0.zip") } }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { & $global:DevbinTestCall "Set-TestEnvironment" @{ Values = @{ DEMO_DATA = "data" } }; & $global:DevbinTestSave; return @("DEMO_DATA") }
    Mock Remove-DevbinComponentStorage -ModuleName Devbin { & $global:DevbinTestCall "Set-TestEnvironment" @{ Values = @{ DEMO_DATA = "" } }; & $global:DevbinTestSave; return @("DEMO_DATA") }
    Mock Sync-EnvironmentVariables -ModuleName Devbin { }
    Mock Resolve-ComponentEnvVars -ModuleName Devbin { return @{ DEMO_HOME = "home"; BROWSER_PATH = "edge" } }
    Mock Set-ComponentEnvVars -ModuleName Devbin {
        foreach ($name in @($Values.Keys)) { & $global:DevbinTestCall "Set-TestEnvironment" @{ Values = @{ $name = $Values[$name] } }; & $global:DevbinTestSave }
    }
    # 記録にない値は、利用者が設定したものとして残します。
    Mock Remove-ComponentEnvVars -ModuleName Devbin {
        foreach ($name in @($AppliedEnvVars.Keys)) { & $global:DevbinTestCall "Set-TestEnvironment" @{ Values = @{ $name = "" } }; & $global:DevbinTestSave }
    }
    Mock Sync-ComponentManagerPath -ModuleName Devbin {
        $names = @($Manifest.components.Keys | Where-Object { -not $Manifest.components[$_].inProgress })
        & $global:DevbinTestCall "Set-TestEnvironment" @{ Values = @{ PATH = (@($names | Sort-Object) -join ",") } }
        & $global:DevbinTestSave
    }
    Mock Invoke-PackageLifecycleScripts -ModuleName Devbin {
        & $global:DevbinTestCall "Set-TestEnvironment" @{ Values = @{ SHORTCUT = $(if ($Phase -eq "Install") { "1" } else { "" }) } }
        & $global:DevbinTestSave
    }
    Mock Invoke-PipInstallStrategy -ModuleName Devbin {
        & $global:DevbinTestCall "New-TestPlacedFiles" @{ Paths = @("Lib\demo\__init__.py", "Lib\demo\main.py", "Scripts\demo.exe" | ForEach-Object { Join-Path $BinDir "python3\$_" }) }
        return $true
    }
    Mock Invoke-VsBuildToolsScript -ModuleName Devbin {
        $files = @("vsbt\cl.exe", "vsbt\lib\a.lib", "vsbt\setup.bat", "Add-VSBT-Env-x64.cmd", "Add-VSBT-Env-x64.ps1")
        & $global:DevbinTestCall "New-TestPlacedFiles" @{ Paths = @($files | ForEach-Object { Join-Path (Split-Path $Parameters.OutputPath -Parent) $_ }) }
        return 0
    }
    Mock Invoke-NativeInstallerExtract -ModuleName Devbin { & $global:DevbinTestCall "New-TestPlacedFiles" @{ Paths = @(Join-Path $global:DevbinTestRun.State "home\.local\bin\demo.exe") } }
    Mock Invoke-NpmInstallStrategy -ModuleName Devbin {
        $package = Join-Path $BinDir "node_modules\demo\package.json"
        & $global:DevbinTestCall "New-TestPlacedFiles" @{ Paths = @($package, (Join-Path $BinDir "demo.cmd")) }
        Set-Content -LiteralPath $package -Value '{"name":"demo","version":"1.0.0"}'
        return $true
    }
    Mock Uninstall-NpmGlobalPackages -ModuleName Devbin {
        foreach ($path in @("demo.cmd", "node_modules\demo\package.json")) {
            Remove-Item -LiteralPath (Join-Path $BinDir $path) -ErrorAction SilentlyContinue
            & $global:DevbinTestSave
        }
        Remove-DirectoryTree -Path (Join-Path $BinDir "node_modules") | Out-Null
        return $true
    }

    $python = New-TestPackage -ShortName "python" -DetectFiles @("python3\python.exe") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "python3" }
    $pipPackage = New-TestPackage -ShortName "demo" -DependsOn @("python") -DetectFiles @("python3\Scripts\demo.exe") -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "demo" }
    $cases = @(
        @{ Title = "導入先の直下に置く部品"; Names = @("demo"); Archives = @{ demo = @("a\a1.dll", "a\a2.dll", "demo.exe", "readme.txt", "a\empty\", "plugins\exporter\") }
            Packages = @(New-TestPackage -ShortName "demo" -DetectFiles @("demo.exe") -Extra @{ EnvVars = @{ DEMO_HOME = "a" } }) },
        @{ Title = "専用のフォルダーに置く部品"; Names = @("demo"); Archives = @{ demo = @("demo.exe", "lib\a.txt", "lib\b.txt") }
            Packages = @(New-TestPackage -ShortName "demo" -DetectFiles @("tool\demo.exe") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool"; EnvVars = @{ DEMO_HOME = "tool" } }) },
        @{ Title = "利用者のファイルがあるフォルダーに置く部品"; Names = @("demo"); Archives = @{ demo = @("demo.exe", "lib\a.txt", "lib\b.txt", "lib\empty\", "plugins\exporter\") }; UserFiles = @("tool\user.txt", "tool\lib\user.txt")
            Packages = @(New-TestPackage -ShortName "demo" -DetectFiles @("tool\demo.exe") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool" }) },
        @{ Title = "pip で導入する部品"; Names = @("demo"); UserFiles = @("python3\python.exe", "python3\user.py"); Records = @{ python = @("python3") }
            Packages = @($python, $pipPackage) },
        @{ Title = "Python と、pip で導入する部品"; Names = @("python", "demo"); Archives = @{ python = @("python.exe", "python.dll") }
            Packages = @($python, $pipPackage) },
        @{ Title = "表示しない部品に依存する部品"; Names = @("demo"); Archives = @{ demo = @("demo.exe"); lib = @("lib.dll", "lib2.dll") }
            Packages = @((New-TestPackage -ShortName "demo" -DependsOn @("lib") -DetectFiles @("demo.exe")), (New-TestPackage -ShortName "lib" -DetectFiles @("lib.dll") -Extra @{ Hidden = $true })) },
        @{ Title = "npm で導入する部品"; Names = @("demo")
            Packages = @(New-TestPackage -ShortName "demo" -DetectFiles @("demo.cmd") -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "demo" }) },
        @{ Title = "Visual Studio Build Tools"; Names = @("demo"); UserFiles = @("subscripts\Setup-VSBT.ps1")
            Packages = @(New-TestPackage -ShortName "demo" -DetectFiles @("vsbt\cl.exe") -Extra @{ ExtractStrategy = "VSBuildTools"; ExtractedName = "vsbt"; VSBTConfig = @{ Target = "x64" }; EnvVars = @{ DEMO_HOME = "vsbt" } }) },
        @{ Title = "公式の導入先に置く部品"; Names = @("demo"); Archives = @{ demo = @("setup.exe") }
            Packages = @(New-TestPackage -ShortName "demo" -DetectFiles @(".local\bin\demo.exe") -Extra @{ ExtractStrategy = "NativeInstaller"; InstallRoot = "Home" }) }
    )

    foreach ($case in $cases) {
        It "どこで終了しても、再インストールで新規の導入と同じ状態になり、選択を外すと何も残らない ($($case.Title))" {
            $root = New-TestDirectory
            $stateDir = Join-Path $root "state"
            $installDir = Join-Path $stateDir "bin"
            $global:DevbinTestRun = @{ Root = $root; State = $stateDir; Recording = $false; Snapshots = @(); Signature = "" }
            $breakpoints = @()
            try {
                New-Item -ItemType Directory -Path (Join-Path $installDir "packages"), (Join-Path $root "snapshots") -Force | Out-Null
                foreach ($name in @($case.Archives.Keys | Where-Object { $_ })) { New-TestArchive -Path (Join-Path $installDir "packages\$name-1.0.0.zip") -Entries $case.Archives[$name] }
                foreach ($file in $case.UserFiles) { New-Item -ItemType File -Path (Join-Path $installDir $file) -Force | Out-Null }
                $manifest = New-TestManifest
                foreach ($name in @($case.Records.Keys | Where-Object { $_ })) { $manifest.components[$name] = New-TestManifestEntry -Files $case.Records[$name] }
                Write-Manifest -InstallDir $installDir -Manifest $manifest | Out-Null
                Set-TestEnvironment -Values @{ PATH = ($manifest.components.Keys | Join-SortedText) }

                $absent = Get-TestStateText
                $breakpoints = @(Set-PSBreakpoint -Command Write-Manifest, Remove-ComponentPath, Copy-ComponentFile -Action { & $global:DevbinTestSave })
                $breakpoints += Set-PSBreakpoint -Command Remove-DirectoryTree -Action { & $global:DevbinTestSave -BeforeDirectoryRemoval }

                $installed = ""
                foreach ($operation in @("Install", "Reinstall", "Uninstall")) {
                    $global:DevbinTestRun.Recording = $true
                    $global:DevbinTestRun.Snapshots = @()
                    $global:DevbinTestRun.Signature = ""
                    $before = Get-TestStateText
                    $after = Invoke-TestProgressApply -Case $case -Checked ($operation -ne "Uninstall") -Reinstall $(if ($operation -eq "Reinstall") { $case.Names[0] })
                    & $global:DevbinTestSave
                    $global:DevbinTestRun.Recording = $false
                    if ($operation -eq "Install") { $installed = $after }
                    $after | Should Be $(if ($operation -eq "Uninstall") { $absent } else { $installed })
                    Copy-Item -LiteralPath $stateDir -Destination (Join-Path $root $operation) -Recurse

                    $interrupted = 0
                    foreach ($snapshot in $global:DevbinTestRun.Snapshots) {
                        Restore-TestSnapshot -Snapshot $snapshot
                        $state = New-TestProgressState -Case $case
                        $marked = @($state.Manifest.components.Keys | Where-Object { $state.Manifest.components[$_].inProgress })
                        if ($marked.Count -gt 0) {
                            $interrupted++
                        } elseif ($case.Packages.Count -eq 1) {
                            # 印のない状態は、変更を始める前か、すべて終わった後だけです。
                            @($before, $after) -contains (Get-TestStateText) | Should Be $true
                        }
                        foreach ($name in @($marked | Where-Object { $case.Names -contains $_ })) {
                            "$($state.Statuses[$name]) $($state.Checked[$name]) $($state.Reinstall[$name])" | Should Be "Broken True True"
                        }
                        $resumed = Invoke-TestProgressApply -Case $case -Checked $true -State $state
                        $resumed | Should Be $installed

                        Restore-TestSnapshot -Snapshot $snapshot -Move
                        $removed = Invoke-TestProgressApply -Case $case -Checked $false
                        $removed | Should Be $absent
                    }
                    # npm の部品の再インストールは、既存のファイルを先に消さないため、途中の状態が少なくなります。
                    $interrupted -ge $(if ($case.Title -match "^npm" -and $operation -eq "Reinstall") { 1 } else { 3 }) | Should Be $true
                    Remove-TestDirectory -Path (Join-Path $root "snapshots")
                    New-Item -ItemType Directory -Path (Join-Path $root "snapshots") | Out-Null
                    Restore-TestSnapshot -Snapshot (Join-Path $root $operation) -Move
                }
            } finally {
                if ($breakpoints.Count -gt 0) { Remove-PSBreakpoint -Breakpoint $breakpoints }
                Remove-Variable -Name DevbinTestRun -Scope Global -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $root
            }
        }
    }

    Remove-Variable -Name DevbinTestState, DevbinTestFixture, DevbinTestSave, DevbinTestCall -Scope Global -ErrorAction SilentlyContinue
}

Describe "「作業中」の印の保存" {

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }

    function New-TestSaveFixture {
        $installDir = New-TestDirectory
        New-Item -ItemType Directory -Path (Join-Path $installDir "packages") | Out-Null
        New-TestArchive -Path (Join-Path $installDir "packages\demo-1.0.0.zip") -Entries @("demo.exe")
        Set-Content -LiteralPath (Join-Path $installDir "demo.exe") -Value "old"
        $manifest = New-TestManifest -Components @{ demo = (New-TestManifestEntry -Files @("demo.exe")); old = (New-TestManifestEntry -Files @("old.exe")) }
        New-Item -ItemType File -Path (Join-Path $installDir "old.exe") | Out-Null
        Write-Manifest -InstallDir $installDir -Manifest $manifest | Out-Null
        return @{ InstallDir = $installDir; Packages = @((New-TestPackage -ShortName "demo" -DetectFiles @("demo.exe")), (New-TestPackage -ShortName "old" -DetectFiles @("old.exe"))); Manifest = $manifest }
    }

    Context "記録を保存できない場合" {
        Mock Write-Manifest -ModuleName Devbin { return $false }
        Mock Remove-ComponentPath -ModuleName Devbin { throw "削除してはいけません" }

        It "再インストール、アンインストール、廃止した部品の削除は、ファイルを変えずに中止する" {
            foreach ($operation in @("Reinstall", "Uninstall", "Retire")) {
                $fixture = New-TestSaveFixture
                try {
                    if ($operation -eq "Retire") { $fixture.Packages = @($fixture.Packages[0]) }
                    $state = New-TestMenuState -Fixture $fixture
                    if ($operation -eq "Reinstall") { $state.Reinstall["demo"] = $true }
                    if ($operation -eq "Uninstall") { $state.Checked["demo"] = $false }
                    $outcome = Invoke-TestMenuApply -State $state
                    $outcome.Aborted | Should Be $true
                    (@($outcome.Results | ForEach-Object { "$($_.Status):$($_.Message)" }) -join ",") | Should Be "Aborted:マニフェストを保存できませんでした"
                    Get-Content -LiteralPath (Join-Path $fixture.InstallDir "demo.exe") | Should Be "old"
                    (Read-Manifest -InstallDir $fixture.InstallDir).components["demo"].inProgress | Should BeNullOrEmpty
                    # メモリーの上の記録も、呼び出す前の状態のままです。
                    ($state.Manifest.components.Keys | ForEach-Object { "$_=$($state.Manifest.components[$_].files):$($state.Manifest.components[$_].inProgress)" } | Join-SortedText) |
                        Should Be "demo=demo.exe:,old=old.exe:"
                } finally {
                    Remove-TestDirectory -Path $fixture.InstallDir
                }
            }
        }
    }

    Context "記録を保存できない場合の、記録がなかった部品" {
        Mock Write-Manifest -ModuleName Devbin { return $false }

        It "新規の導入と、記録がない部品のアンインストールでも、記録を加えない" {
            foreach ($checked in @($true, $false)) {
                $fixture = New-TestSaveFixture
                try {
                    $fixture.Manifest = New-TestManifest -Components @{ old = (New-TestManifestEntry -Files @("old.exe")) }
                    if ($checked) { Remove-Item -LiteralPath (Join-Path $fixture.InstallDir "demo.exe") }
                    $state = New-TestMenuState -Fixture $fixture
                    $state.Checked["demo"] = $checked
                    (Invoke-TestMenuApply -State $state).Aborted | Should Be $true
                    $state.Manifest.components.ContainsKey("demo") | Should Be $false
                    $state.Statuses["demo"] | Should Be $(if ($checked) { "NotInstalled" } else { "Legacy" })
                } finally {
                    Remove-TestDirectory -Path $fixture.InstallDir
                }
            }
        }
    }

    It "書き込みの途中で止まった一時ファイルがあっても、元の記録を読め、次の保存で置き換わる" {
        $fixture = New-TestSaveFixture
        try {
            $manifestPath = & (Get-Module Devbin) { param($InstallDir) Get-ManifestPath $InstallDir } $fixture.InstallDir
            Set-Content -LiteralPath "$manifestPath.tmp" -Value '{ "components": { "demo'
            (Read-Manifest -InstallDir $fixture.InstallDir).components.Count | Should Be 2
            Write-Manifest -InstallDir $fixture.InstallDir -Manifest (New-TestManifest) | Should Be $true
            (Read-Manifest -InstallDir $fixture.InstallDir).components.Count | Should Be 0
            Test-Path -LiteralPath "$manifestPath.tmp" | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }
}

Describe "途中のファイルの範囲の確定" {

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }
    # 利用者の環境変数と、VS Code などのデータには触れません。
    Mock Remove-ComponentEnvVars -ModuleName Devbin { }
    Mock Remove-DevbinComponentStorage -ModuleName Devbin { @() }
    Mock Remove-DevbinVSCodeData -ModuleName Devbin { return $false }
    Mock Set-DevbinUserEnvironmentValue -ModuleName Devbin { throw "利用者の環境変数を変えてはいけません" }
    Mock Resolve-ComponentSource -ModuleName Devbin { return [PSCustomObject]@{ Success = $true; ArchiveFile = $null } }
    Mock Get-ChangePlanMissingSources -ModuleName Devbin { }
    Mock Invoke-PipInstallStrategy -ModuleName Devbin {
        New-Item -ItemType File -Path (Join-Path $BinDir "python3\Scripts\demo.exe") -Force | Out-Null
        return $true
    }

    # pip の実行中に止まり、python3 に途中のファイル (partial.py) が残った状態です。
    function New-TestInterruptedPip {
        $installDir = New-TestDirectory
        foreach ($file in @("python3\python.exe", "python3\user.py", "python3\partial.py", "other.exe")) { New-Item -ItemType File -Path (Join-Path $installDir $file) -Force | Out-Null }
        $manifest = New-TestManifest -Components @{ python = (New-TestManifestEntry -Files @("python3")); demo = (New-TestManifestEntry); other = (New-TestManifestEntry -Files @("other.exe")) }
        $manifest.components["demo"].inProgress = $true
        $manifest.components["demo"].placementDirectory = "python3"
        $manifest.components["demo"].existingFiles = @("python3\python.exe", "python3\user.py")
        Write-Manifest -InstallDir $installDir -Manifest $manifest | Out-Null
        return @{
            InstallDir = $installDir
            Packages = @(
                (New-TestPackage -ShortName "python" -DetectFiles @("python3\python.exe") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "python3" }),
                (New-TestPackage -ShortName "demo" -DependsOn @("python") -DetectFiles @("python3\Scripts\demo.exe") -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "demo" }),
                (New-TestPackage -ShortName "other" -DetectFiles @("other.exe"))
            )
        }
    }

    function Get-TestPythonFiles {
        param([string]$InstallDir)
        return (Get-ChildItem -LiteralPath (Join-Path $InstallDir "python3") -Recurse -File | ForEach-Object { $_.Name } | Join-SortedText)
    }

    It "メニューを開いた時に 1 度だけ求めて保存し、その後に利用者が入れたファイルを消さない" {
        $fixture = New-TestInterruptedPip
        try {
            (Initialize-ComponentManifest -InstallDir $fixture.InstallDir -Packages $fixture.Packages).InterruptedResolved | Should Be $true
            $saved = (Read-Manifest -InstallDir $fixture.InstallDir).components["demo"]
            ($saved.files -replace '/', '\' | Join-SortedText) | Should Be "python3\partial.py"
            $saved.inProgress | Should Be $true
            $saved.ContainsKey("placementDirectory") | Should Be $false

            # 適用せずに閉じた後、利用者が別のパッケージを入れた場合です。
            New-Item -ItemType File -Path (Join-Path $fixture.InstallDir "python3\Lib\numpy.py") -Force | Out-Null
            $fixture.Manifest = (Initialize-ComponentManifest -InstallDir $fixture.InstallDir -Packages $fixture.Packages).Manifest
            $outcome = Invoke-TestMenuApply -State (New-TestMenuState -Fixture $fixture)
            $outcome.Success | Should Be $true
            Get-TestPythonFiles -InstallDir $fixture.InstallDir | Should Be "demo.exe,numpy.py,python.exe,user.py"
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    Context "範囲を確定できない場合" {
        Mock Get-DirectorySnapshot -ModuleName Devbin { if ($global:DevbinTestFailure -eq "列挙") { throw "拒否" }; return @{ "partial.py" = $true; "python.exe" = $true; "user.py" = $true } }
        Mock Write-Host -ModuleName Devbin { $global:DevbinTestLines += [string]$Object }

        It "理由を示し、記録もファイルも変えない。その部品を今のままにすれば、ほかの部品を変更できる (<Cause>)" -TestCases @(@{ Cause = "保存" }, @{ Cause = "列挙" }) {
            param($Cause)
            $global:DevbinTestFailure = ""
            $global:DevbinTestLines = @()
            $fixture = New-TestInterruptedPip
            try {
                $global:DevbinTestFailure = $Cause
                # 一時ファイルと同じ名前のフォルダーがあると、記録を保存できません。
                $manifestPath = & (Get-Module Devbin) { param($InstallDir) Get-ManifestPath $InstallDir } $fixture.InstallDir
                if ($Cause -eq "保存") { New-Item -ItemType Directory -Path "$manifestPath.tmp" | Out-Null }

                $initialized = Initialize-ComponentManifest -InstallDir $fixture.InstallDir -Packages $fixture.Packages
                $initialized.InterruptedResolved | Should Be $false
                ($global:DevbinTestLines -join "|") | Should Match "前に途中で止まった部品のファイルを確かめられませんでした"
                $initialized.Manifest.components["demo"].placementDirectory | Should Be "python3"
                (Read-Manifest -InstallDir $fixture.InstallDir).components["demo"].placementDirectory | Should Be "python3"

                # 原因がなくなっても、開き直すまでは、その部品のファイルを消しません。
                $global:DevbinTestFailure = ""
                if (Test-Path -LiteralPath "$manifestPath.tmp") { Remove-Item -LiteralPath "$manifestPath.tmp" }
                $fixture.Manifest = $initialized.Manifest
                $state = New-TestMenuState -Fixture $fixture
                $state.Checked["other"] = $false
                $outcome = Invoke-TestMenuApply -State $state
                $outcome.NotStarted | Should Be $true
                (@($outcome.FilesInUse | ForEach-Object { "$($_.ShortName):$($_.Item):$($_.Unchecked)" }) -join ",") | Should Be "demo:python3:True"
                Get-TestPythonFiles -InstallDir $fixture.InstallDir | Should Be "partial.py,python.exe,user.py"
                Test-Path -LiteralPath (Join-Path $fixture.InstallDir "other.exe") | Should Be $true

                $state.Reinstall["demo"] = $false
                (Invoke-TestMenuApply -State $state).Success | Should Be $true
                Test-Path -LiteralPath (Join-Path $fixture.InstallDir "other.exe") | Should Be $false
                Get-TestPythonFiles -InstallDir $fixture.InstallDir | Should Be "partial.py,python.exe,user.py"
            } finally {
                Remove-Variable -Name DevbinTestFailure, DevbinTestLines -Scope Global -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $fixture.InstallDir
            }
        }
    }

    It "範囲を確定できていない部品を今のままにしても、そのフォルダーを入れ直す部品があれば、変更を始めない" {
        foreach ($recorded in @($true, $false)) {
            $fixture = New-TestInterruptedPip
            try {
                # 開いたときに範囲を確定できず、記録に置く先のフォルダーが残っている状態です。
                $fixture.Manifest = Read-Manifest -InstallDir $fixture.InstallDir
                if (-not $recorded) {
                    # 利用者のファイルがあるフォルダーへ重ねて導入した Python は、フォルダーではなく、ファイルを記録しています。
                    $fixture.Manifest.components["python"].files = @("python3\python.exe")
                }
                $state = New-TestMenuState -Fixture $fixture
                $state.Reinstall["demo"] = $false
                $state.Reinstall["python"] = $true
                $outcome = Invoke-TestMenuApply -State $state
                $outcome.NotStarted | Should Be $true
                (@($outcome.FilesInUse | ForEach-Object { "$($_.ShortName):$($_.Item):$($_.Unchecked)" }) -join ",") | Should Be "demo:python3:True"
                Get-TestPythonFiles -InstallDir $fixture.InstallDir | Should Be "partial.py,python.exe,user.py"
            } finally {
                Remove-TestDirectory -Path $fixture.InstallDir
            }
        }
    }

    Context "対象の部品がない場合" {
        It "記録を保存しない" {
            $fixture = New-TestInterruptedPip
            try {
                Initialize-ComponentManifest -InstallDir $fixture.InstallDir -Packages $fixture.Packages | Out-Null
                $manifestPath = & (Get-Module Devbin) { param($InstallDir) Get-ManifestPath $InstallDir } $fixture.InstallDir
                $savedTime = [DateTime]::new(2026, 1, 1)
                [System.IO.File]::SetLastWriteTime($manifestPath, $savedTime)
                (Initialize-ComponentManifest -InstallDir $fixture.InstallDir -Packages $fixture.Packages).InterruptedResolved | Should Be $true
                [System.IO.File]::GetLastWriteTime($manifestPath) | Should Be $savedTime
            } finally {
                Remove-TestDirectory -Path $fixture.InstallDir
            }
        }
    }
}

Describe "導入の間に利用者が置いたファイル" {

    # 導入の処理の途中で、別のターミナルの操作などが、導入する部品と関係のない場所へファイルを置いた場合です。
    $global:DevbinTestUserFiles = @("usertool.exe", "node_modules\userpkg\index.js", "other\user.txt")
    $global:DevbinTestAddUserFiles = {
        foreach ($file in $global:DevbinTestUserFiles) { New-Item -ItemType File -Path (Join-Path $global:DevbinTestInstallDir $file) -Force | Out-Null }
    }
    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }
    # 利用者の環境変数と、VS Code などのデータには触れません。
    Mock Remove-ComponentEnvVars -ModuleName Devbin { }
    Mock Remove-DevbinComponentStorage -ModuleName Devbin { @() }
    Mock Remove-DevbinVSCodeData -ModuleName Devbin { return $false }
    Mock Set-DevbinUserEnvironmentValue -ModuleName Devbin { throw "利用者の環境変数を変えてはいけません" }
    Mock Set-ComponentEnvVars -ModuleName Devbin { }
    # 部品のファイルを置いた後の失敗は、環境変数を求める処理で起こします。
    Mock Resolve-ComponentEnvVars -ModuleName Devbin { if ($global:DevbinTestFails) { throw "失敗" }; return @{ DEMO = "1" } }
    Mock Resolve-ComponentSource -ModuleName Devbin { return [PSCustomObject]@{ Success = $true; ArchiveFile = (Join-Path $PackagesDir "demo-1.0.0.zip") } }
    Mock Expand-ArchiveToTemp -ModuleName Devbin {
        & $global:DevbinTestAddUserFiles
        foreach ($file in @("demo.exe", "lib\a.dll")) { New-Item -ItemType File -Path (Join-Path $TempDir "demo\$file") -Force | Out-Null }
    }
    Mock Invoke-PipInstallStrategy -ModuleName Devbin {
        & $global:DevbinTestAddUserFiles
        New-Item -ItemType File -Path (Join-Path $BinDir "python3\Scripts\demo.exe") -Force | Out-Null
        return $true
    }
    Mock Invoke-VsBuildToolsScript -ModuleName Devbin {
        & $global:DevbinTestAddUserFiles
        foreach ($file in @("vsbt\cl.exe", "Add-VSBT-Env-x64.cmd")) { New-Item -ItemType File -Path (Join-Path $global:DevbinTestInstallDir $file) -Force | Out-Null }
        return 0
    }

    $cases = @(
        @{ Title = "導入先の直下に置く部品"; Extra = @{} },
        @{ Title = "専用のフォルダーに置く部品"; Extra = @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool" } },
        @{ Title = "pip で導入する部品"; Extra = @{ ExtractStrategy = "PipInstall"; PipPackage = "demo" } },
        @{ Title = "Visual Studio Build Tools"; Extra = @{ ExtractStrategy = "VSBuildTools"; ExtractedName = "vsbt"; VSBTConfig = @{ Target = "x64" } } }
    )
    foreach ($case in $cases) {
        It "導入に失敗した場合も、成功した後に更新と削除をした場合も残る ($($case.Title))" {
            $root = New-TestDirectory
            $installDir = Join-Path $root "bin"
            $global:DevbinTestInstallDir = $installDir
            try {
                foreach ($file in @("bin\python3\python.exe", "bin\other\other.exe", "subscripts\Setup-VSBT.ps1")) { New-Item -ItemType File -Path (Join-Path $root $file) -Force | Out-Null }
                $python = New-TestPackage -ShortName "python" -DetectFiles @("python3\python.exe") -Extra @{ TargetDirectory = "python3" }
                $package = New-TestPackage -ShortName "demo" -DetectFiles @("demo.exe") -Extra (@{ EnvVars = @{ DEMO = "1" } } + $case.Extra)
                $manifest = New-TestManifest -Components @{ python = (New-TestManifestEntry -Files @("python3")); other = (New-TestManifestEntry -Files @("other")) }
                $parameters = @{ ShortName = "demo"; Packages = @($python, $package); InstallDir = $installDir; ScriptDir = (Join-Path $root "subscripts"); Manifest = $manifest }
                $listFiles = { Get-ChildItem -LiteralPath $installDir -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($installDir.Length + 1) -replace '/', '\' } | Where-Object { $_ -notmatch "manifest\.json$" } | Join-SortedText }
                $remaining = @($global:DevbinTestUserFiles) + @("python3\python.exe", "other\other.exe") | Join-SortedText

                $global:DevbinTestFails = $true
                Install-Component @parameters | Should Be $false
                & $listFiles | Should Be $remaining

                $global:DevbinTestFails = $false
                Install-Component @parameters | Should Be $true
                $installed = & $listFiles
                $installed | Should Not Be $remaining
                $manifest.components["demo"].inProgress | Should BeNullOrEmpty
                Update-Component @parameters | Should Be $true
                & $listFiles | Should Be $installed
                Uninstall-Component @parameters -Force | Should Be $true
                & $listFiles | Should Be $remaining
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }
    Remove-Variable -Name DevbinTestUserFiles, DevbinTestAddUserFiles, DevbinTestInstallDir, DevbinTestFails -Scope Global -ErrorAction SilentlyContinue
}

Describe "パッケージ定義のすべての部品の、置いたファイルの記録" {

    # 展開と外部のコマンドだけを代え、定義どおりの処理でファイルを置きます。記録にないファイルは、更新と削除で残り、失敗しても消えません。
    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }
    # 利用者の環境変数と、VS Code などのデータには触れません。
    Mock Remove-ComponentEnvVars -ModuleName Devbin { }
    Mock Remove-DevbinComponentStorage -ModuleName Devbin { @() }
    Mock Remove-DevbinVSCodeData -ModuleName Devbin { return $false }
    Mock Set-DevbinUserEnvironmentValue -ModuleName Devbin { throw "利用者の環境変数を変えてはいけません" }
    Mock Resolve-ComponentEnvVars -ModuleName Devbin { return @{} }
    Mock Set-ComponentEnvVars -ModuleName Devbin { }
    Mock Invoke-PackageLifecycleScripts -ModuleName Devbin { }
    Mock Unblock-ArchiveFile -ModuleName Devbin { }
    Mock Resolve-ComponentSource -ModuleName Devbin { return [PSCustomObject]@{ Success = $true; ArchiveFile = $global:DevbinTestArchive } }
    # 配布物は空のファイルで代えるため、定義の Sha256 とは一致しません。
    Mock Get-PackageArchiveMismatch -ModuleName Devbin { return $null }
    # アーカイブの中身: 検出用のファイル (改名の前の名前) と、サブフォルダーのファイル。FilePattern に合わないファイルも含めます。
    $global:DevbinTestNewImage = {
        param([string]$Directory)
        $package = $global:DevbinTestPackage
        $names = foreach ($file in $package.DetectFiles) {
            $name = Split-Path $file -Leaf
            if ($package.RenameFiles) { foreach ($original in $package.RenameFiles.Keys) { if ($package.RenameFiles[$original] -eq $name) { $name = $original } } }
            $name
        }
        $pattern = "UDEVGothicHSRFJPDOCEM-Bold.ttf", "ttf\UDEVGothicHSRFJPDOCEM-Italic.ttf"
        foreach ($name in @($names) + @("sub\deep\data.bin", "readme.txt", "extra.dll", "node_modules\npm\index.js") + $pattern) {
            New-Item -ItemType File -Path (Join-Path $Directory $name) -Force | Out-Null
        }
    }
    Mock Expand-ArchiveToTemp -ModuleName Devbin {
        $package = $global:DevbinTestPackage
        & $global:DevbinTestNewImage (Join-Path $TempDir $(if ($package.ExtractStrategy -eq "VersionNormalized") { "jdk-25.0.1" } else { Join-Path "root" "$($package.ExtractPath)" }))
    }
    Mock Invoke-BurnMsiExtractExtract -ModuleName Devbin {
        $imageDir = Join-Path $TempDir "image"
        & $global:DevbinTestNewImage (Join-Path $imageDir "$($Config.ExtractPath)")
        Copy-MsiImageFile -ImageDir $imageDir -BinDir $BinDir -Config $Config
    }
    Mock Start-Process -ModuleName Devbin {
        # innoextract は一時フォルダーへ、自己解凍の Git は導入先へ書き出します。
        if ($FilePath -match "innoextract") {
            & $global:DevbinTestNewImage (Join-Path ($ArgumentList[1].Trim('"')) $global:DevbinTestPackage.ExtractPath)
        } elseif ($global:DevbinTestPackage.TargetDirectory) {
            & $global:DevbinTestNewImage (Join-Path $global:DevbinTestInstallDir $global:DevbinTestPackage.TargetDirectory)
        }
        return [PSCustomObject]@{ ExitCode = 0 }
    }
    Mock Invoke-MsiInstallExtract -ModuleName Devbin { }
    Mock Get-DevbinHomeDirectory -ModuleName Devbin { return (Join-Path (Split-Path $global:DevbinTestInstallDir -Parent) "home") }
    Mock Invoke-ExternalCommand -ModuleName Devbin {
        # 導入後の設定のスクリプトが、導入先へファイルを加えます。
        $index = [Array]::IndexOf($ArgumentList, "-TargetPath")
        $target = if ($index -ge 0) { $ArgumentList[$index + 1] } else { Split-Path $FilePath -Parent }
        if ($target -ne $global:DevbinTestInstallDir) { New-Item -ItemType File -Path (Join-Path $target "Lib\created.txt") -Force | Out-Null }
        $package = $global:DevbinTestPackage
        if ($package.ExtractStrategy -eq "PipInstall") {
            foreach ($name in @($package.PipPackage -replace '\[.*$', '') + @($package.PipDependencies | Where-Object { $_ })) {
                New-Item -ItemType File -Path (Join-Path $target "Lib\site-packages\$($name -replace '-', '_')-1.0.0.dist-info\RECORD") -Force | Out-Null
            }
            foreach ($file in $package.DetectFiles) { New-Item -ItemType File -Path (Join-Path $global:DevbinTestInstallDir $file) -Force | Out-Null }
        }
        return 0
    }
    Mock Invoke-VsBuildToolsScript -ModuleName Devbin {
        foreach ($file in @("cl.exe", "VC\link.exe", "..\Add-VSBT-Env-x64.cmd", "..\Add-VSBT-Env-x64.ps1")) { New-Item -ItemType File -Path (Join-Path $Parameters.OutputPath $file) -Force | Out-Null }
        return 0
    }

    $packages = @((Import-DevbinDataFile -Path (Join-Path (Get-DevbinSubscriptsDir) "config\packages.psd1")).Packages)

    It "導入先に増えたファイルがすべて記録にあり、削除すると何も残らない。前からあるファイルは残る" {
        $checkedStrategies = @{}
        # pip は模擬の導入先でも必要な wheel を調べるため、検査だけを成功させます。
        Mock Test-PipWheelPackages -ModuleName Devbin { @() }
        foreach ($package in $packages) {
            # npm の部品のファイルは npm が、CopyToPackages のファイルは packages が管理します。
            if (@("NpmInstall", "CopyToPackages") -contains $package.ExtractStrategy) { continue }
            foreach ($withUserFile in @($false, $true)) {
                $root = New-TestDirectory
                $installDir = Join-Path $root "bin"
                try {
                    $global:DevbinTestPackage = $package
                    $global:DevbinTestInstallDir = $installDir
                    $global:DevbinTestArchive = Join-Path $root "archive.bin"
                    New-Item -ItemType File -Path $global:DevbinTestArchive | Out-Null
                    New-Item -ItemType Directory -Path $installDir | Out-Null
                    $existing = @("innoextract.exe", "python3\python.exe")
                    if ($package.ShortName -eq "python") { $existing = @("innoextract.exe") }
                    if ($package.ShortName -eq "innoextract") { $existing = @() }
                    if ($withUserFile -and $package.TargetDirectory) { $existing += "$($package.TargetDirectory -replace '\{0\}', '25')\user\user.txt" }
                    foreach ($file in $existing) { New-Item -ItemType File -Path (Join-Path $installDir $file) -Force | Out-Null }
                    $listFiles = { @(Get-ChildItem -LiteralPath $installDir -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($installDir.Length + 1) -replace '/', '\' } | Where-Object { $_ -notmatch "manifest\.json$" }) }
                    $before = & $listFiles | Join-SortedText
                    $listDirectories = { Get-ChildItem -LiteralPath $installDir -Recurse -Directory -Force | ForEach-Object { $_.FullName.Substring($installDir.Length + 1) -replace '/', '\' } | Join-SortedText }
                    $directoriesBefore = & $listDirectories

                    $manifest = New-TestManifest
                    $parameters = @{ ShortName = $package.ShortName; Packages = $packages; InstallDir = $installDir; ScriptDir = (Get-DevbinSubscriptsDir); Manifest = $manifest }
                    "$($package.ShortName) $(Install-Component @parameters -SkipDeps)" | Should Be "$($package.ShortName) True"
                    $recorded = @($manifest.components[$package.ShortName].files | ForEach-Object { $_ -replace '/', '\' })
                    $unrecorded = @(& $listFiles | Where-Object {
                        $file = $_
                        $existing -notcontains $file -and @($recorded | Where-Object { $file -eq $_ -or $file.StartsWith("$_\") }).Count -eq 0
                    })
                    "$($package.ShortName): $($unrecorded -join ',')" | Should Be "$($package.ShortName): "
                    if (-not $package.InstallRoot) { "$($package.ShortName) $($recorded.Count -gt 0)" | Should Be "$($package.ShortName) True" }

                    if (-not $package.InstallRoot) {
                        Uninstall-Component @parameters -Force | Should Be $true
                        "$($package.ShortName): $(& $listFiles | Join-SortedText)" | Should Be "$($package.ShortName): $before"
                        "$($package.ShortName): $(& $listDirectories)" | Should Be "$($package.ShortName): $directoriesBefore"
                    }
                    $checkedStrategies[$package.ExtractStrategy] = $true
                } finally {
                    Remove-TestDirectory -Path $root
                }
            }
        }
        $checkedStrategies.Count -ge 11 | Should Be $true
        Remove-Variable -Name DevbinTestPackage, DevbinTestInstallDir, DevbinTestArchive, DevbinTestNewImage -Scope Global -ErrorAction SilentlyContinue
    }
}

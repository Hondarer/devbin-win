# OfflineMode.Tests.ps1
# packages/OFFLINE による完全オフラインモードの回帰テスト
# 外部通信は行いません。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

function New-OfflinePackagesLayout {
    $root = New-TestDirectory
    $subscripts = Join-Path $root "subscripts"
    $packages = Join-Path $root "packages"
    $install = Join-Path $root "bin"
    New-Item -ItemType Directory -Path $subscripts -Force | Out-Null
    New-Item -ItemType Directory -Path $packages -Force | Out-Null
    New-Item -ItemType Directory -Path $install -Force | Out-Null
    return @{
        Root       = $root
        Subscripts = $subscripts
        Packages   = $packages
        Install    = $install
    }
}

Describe "Test-DevbinOfflineMode" {

    It "マーカーが無ければオフラインではない" {
        $layout = New-OfflinePackagesLayout
        try {
            Test-DevbinOfflineMode -PackagesDir $layout.Packages | Should Be $false
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }

    It "packages/OFFLINE があればオフラインである" {
        $layout = New-OfflinePackagesLayout
        try {
            Set-Content -LiteralPath (Join-Path $layout.Packages "OFFLINE") -Value "" -Encoding ASCII
            Test-DevbinOfflineMode -PackagesDir $layout.Packages | Should Be $true
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }

    It "同名のディレクトリではオフラインにしない" {
        $layout = New-OfflinePackagesLayout
        try {
            New-Item -ItemType Directory -Path (Join-Path $layout.Packages "OFFLINE") | Out-Null
            Test-DevbinOfflineMode -PackagesDir $layout.Packages | Should Be $false
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }
}

Describe "Test-ComponentSourceAvailable" {

    It "ArchivePattern に一致するファイルがあれば true" {
        $layout = New-OfflinePackagesLayout
        try {
            New-Item -ItemType File -Path (Join-Path $layout.Packages "tool-1.0.0.zip") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ArchivePattern = "^tool-.*\.zip$" }
            Test-ComponentSourceAvailable -PackageConfig $pkg -PackagesDir $layout.Packages | Should Be $true
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }

    It "アーカイブが無ければ false" {
        $layout = New-OfflinePackagesLayout
        try {
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ArchivePattern = "^tool-.*\.zip$" }
            Test-ComponentSourceAvailable -PackageConfig $pkg -PackagesDir $layout.Packages | Should Be $false
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }

    It "VSBuildTools は channel/manifest とペイロードがあれば true" {
        $layout = New-OfflinePackagesLayout
        try {
            $vsbt = Join-Path $layout.Packages "vsbt"
            $payload = Join-Path $vsbt "x64"
            New-Item -ItemType Directory -Path $payload -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $vsbt "channel_release.json") -Value "{}" -Encoding ASCII
            Set-Content -LiteralPath (Join-Path $vsbt "manifest_release.json") -Value "{}" -Encoding ASCII
            New-Item -ItemType File -Path (Join-Path $payload "payload.bin") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "vsbt" -Extra @{
                ExtractStrategy = "VSBuildTools"
                VSBTConfig = @{ Target = "x64" }
            }
            Test-ComponentSourceAvailable -PackageConfig $pkg -PackagesDir $layout.Packages | Should Be $true
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }

    It "PipInstall は必要 wheel が無ければ false" {
        $layout = New-OfflinePackagesLayout
        try {
            $pkg = New-TestPackage -ShortName "yamllint" -Version "1.38.0" -Extra @{
                ExtractStrategy = "PipInstall"
                PipPackage = "yamllint"
            }
            Test-ComponentSourceAvailable -PackageConfig $pkg -PackagesDir $layout.Packages | Should Be $false
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }
}

Describe "Test-ComponentTreeSourceAvailable" {

    It "Hidden 依存の資材が無いと親も false" {
        $layout = New-OfflinePackagesLayout
        try {
            New-Item -ItemType File -Path (Join-Path $layout.Packages "app-1.0.0.zip") -Force | Out-Null
            $hidden = New-TestPackage -ShortName "hidden-dep" -Extra @{
                ArchivePattern = "^hidden-dep-.*\.zip$"
                Hidden = $true
            }
            $app = New-TestPackage -ShortName "app" -DependsOn @("hidden-dep") -Extra @{
                ArchivePattern = "^app-.*\.zip$"
            }
            Test-ComponentTreeSourceAvailable -ShortName "app" -Packages @($hidden, $app) -PackagesDir $layout.Packages | Should Be $false
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }

    It "自分と依存の資材が揃えば true" {
        $layout = New-OfflinePackagesLayout
        try {
            New-Item -ItemType File -Path (Join-Path $layout.Packages "app-1.0.0.zip") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $layout.Packages "hidden-dep-1.0.0.zip") -Force | Out-Null
            $hidden = New-TestPackage -ShortName "hidden-dep" -Extra @{
                ArchivePattern = "^hidden-dep-.*\.zip$"
                Hidden = $true
            }
            $app = New-TestPackage -ShortName "app" -DependsOn @("hidden-dep") -Extra @{
                ArchivePattern = "^app-.*\.zip$"
            }
            Test-ComponentTreeSourceAvailable -ShortName "app" -Packages @($hidden, $app) -PackagesDir $layout.Packages | Should Be $true
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }
}

Describe "Invoke-PackageAcquisition のオフライン抑止" {

    It "OFFLINE があるときは取得せず失敗する" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $packagesDir = Join-Path $root "packages"
                New-Item -ItemType Directory -Path $packagesDir -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $packagesDir "OFFLINE") -Value "" -Encoding ASCII
                $pkg = New-TestPackage -ShortName "tool" -Extra @{ DownloadUrl = "https://example.invalid/tool.zip" }
                $context = [PSCustomObject]@{
                    PackagesDir    = $packagesDir
                    SubscriptsDir  = (Join-Path $root "subscripts")
                    PipPackagesDir = Join-Path $packagesDir "pip-packages"
                }
                Mock Invoke-ArchiveDownload { throw "network should not be used" }

                $result = Invoke-PackageAcquisition -Packages @($pkg) -Context $context
                $result.Success | Should Be $false
                ($result.Messages -join " ") | Should Match "OFFLINE"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "AllowOfflineAcquisition なら OFFLINE があっても取得処理に進む" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $packagesDir = Join-Path $root "packages"
                New-Item -ItemType Directory -Path $packagesDir -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $packagesDir "OFFLINE") -Value "" -Encoding ASCII
                $pkg = New-TestPackage -ShortName "tool" -Version "1.0.0" -Extra @{
                    DownloadUrl    = "https://example.invalid/tool.zip"
                    ArchivePattern = "^tool-.*\.zip$"
                }
                $context = [PSCustomObject]@{
                    PackagesDir    = $packagesDir
                    SubscriptsDir  = (Join-Path $root "subscripts")
                    PipPackagesDir = Join-Path $packagesDir "pip-packages"
                }
                Mock Invoke-ArchiveDownload {
                    [PSCustomObject]@{
                        Success          = $true
                        SuccessCount     = 1
                        TotalCount       = 1
                        FailedShortNames = @()
                    }
                }
                Mock Unblock-PackageFiles { }
                Mock Test-ShouldAcquirePipWheels { $false }

                $result = Invoke-PackageAcquisition -Packages @($pkg) -Context $context -AllowOfflineAcquisition
                $result.Success | Should Be $true
                ($result.Messages -join " ") | Should Not Match "取得はしません"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }
}

Describe "Resolve-ComponentSource のオフライン抑止" {

    It "OFFLINE があるときは不足アーカイブを取得しない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $packagesDir = Join-Path $root "packages"
                $installDir = Join-Path $root "bin"
                New-Item -ItemType Directory -Path $packagesDir -Force | Out-Null
                New-Item -ItemType Directory -Path $installDir -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $packagesDir "OFFLINE") -Value "" -Encoding ASCII
                $pkg = New-TestPackage -ShortName "tool" -Extra @{ ArchivePattern = "^tool-.*\.zip$" }
                Mock Invoke-PackageAcquisitionForShortNames { throw "should not acquire" }

                $source = Resolve-ComponentSource `
                    -ShortName "tool" `
                    -PackageConfig $pkg `
                    -Packages @($pkg) `
                    -InstallDir $installDir `
                    -ScriptDir (Join-Path $root "subscripts") `
                    -PackagesDir $packagesDir

                $source.Success | Should Be $false
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "OFFLINE が無くアーカイブがあるときは成功する" {
        $layout = New-OfflinePackagesLayout
        try {
            New-Item -ItemType File -Path (Join-Path $layout.Packages "tool-1.0.0.zip") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ArchivePattern = "^tool-.*\.zip$" }
            $source = Resolve-ComponentSource `
                -ShortName "tool" `
                -PackageConfig $pkg `
                -Packages @($pkg) `
                -InstallDir $layout.Install `
                -ScriptDir $layout.Subscripts `
                -PackagesDir $layout.Packages

            $source.Success | Should Be $true
            (Split-Path $source.ArchiveFile -Leaf) | Should Be "tool-1.0.0.zip"
        } finally {
            Remove-TestDirectory -Path $layout.Root
        }
    }
}

Describe "オフライン時のメニュー非活性" {

    It "資材が無い項目は Unavailable で選択しない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $subscripts = Join-Path $root "subscripts"
                $packages = Join-Path $root "packages"
                $install = Join-Path $root "bin"
                New-Item -ItemType Directory -Path $subscripts -Force | Out-Null
                New-Item -ItemType Directory -Path $packages -Force | Out-Null
                New-Item -ItemType Directory -Path $install -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $packages "OFFLINE") -Value "" -Encoding ASCII
                $pkg = New-TestPackage -ShortName "tool" -Extra @{
                    ArchivePattern = "^tool-.*\.zip$"
                    DefaultChecked = $true
                }
                $state = Initialize-MenuState `
                    -Packages @($pkg) `
                    -Manifest @{ version = 1; components = @{} } `
                    -InstallDir $install `
                    -ScriptDir $subscripts

                $state.OfflineMode | Should Be $true
                $state.Disabled["tool"] | Should Be $true
                $state.DisableReasons["tool"] | Should Be "Unavailable"
                $state.Checked["tool"] | Should Be $false
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "資材があればオフラインでも選択できる" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $subscripts = Join-Path $root "subscripts"
                $packages = Join-Path $root "packages"
                $install = Join-Path $root "bin"
                New-Item -ItemType Directory -Path $subscripts -Force | Out-Null
                New-Item -ItemType Directory -Path $packages -Force | Out-Null
                New-Item -ItemType Directory -Path $install -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $packages "OFFLINE") -Value "" -Encoding ASCII
                New-Item -ItemType File -Path (Join-Path $packages "tool-1.0.0.zip") -Force | Out-Null
                $pkg = New-TestPackage -ShortName "tool" -Extra @{
                    ArchivePattern = "^tool-.*\.zip$"
                    DefaultChecked = $true
                }
                $state = Initialize-MenuState `
                    -Packages @($pkg) `
                    -Manifest @{ version = 1; components = @{} } `
                    -InstallDir $install `
                    -ScriptDir $subscripts

                $state.OfflineMode | Should Be $true
                $state.Disabled["tool"] | Should Be $false
                $state.Checked["tool"] | Should Be $true
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "オフラインでは DefaultChecked = false でも資材があれば選択する" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $subscripts = Join-Path $root "subscripts"
                $packages = Join-Path $root "packages"
                $install = Join-Path $root "bin"
                New-Item -ItemType Directory -Path $subscripts -Force | Out-Null
                New-Item -ItemType Directory -Path $packages -Force | Out-Null
                New-Item -ItemType Directory -Path $install -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $packages "OFFLINE") -Value "" -Encoding ASCII
                New-Item -ItemType File -Path (Join-Path $packages "tool-1.0.0.zip") -Force | Out-Null
                $pkg = New-TestPackage -ShortName "tool" -Extra @{
                    ArchivePattern = "^tool-.*\.zip$"
                    DefaultChecked = $false
                }
                $state = Initialize-MenuState `
                    -Packages @($pkg) `
                    -Manifest @{ version = 1; components = @{} } `
                    -InstallDir $install `
                    -ScriptDir $subscripts

                $state.Disabled["tool"] | Should Be $false
                $state.Checked["tool"] | Should Be $true
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "オフラインでなければ DefaultChecked = false は選択しない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $subscripts = Join-Path $root "subscripts"
                $packages = Join-Path $root "packages"
                $install = Join-Path $root "bin"
                New-Item -ItemType Directory -Path $subscripts -Force | Out-Null
                New-Item -ItemType Directory -Path $packages -Force | Out-Null
                New-Item -ItemType Directory -Path $install -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packages "tool-1.0.0.zip") -Force | Out-Null
                $pkg = New-TestPackage -ShortName "tool" -Extra @{
                    ArchivePattern = "^tool-.*\.zip$"
                    DefaultChecked = $false
                }
                $state = Initialize-MenuState `
                    -Packages @($pkg) `
                    -Manifest @{ version = 1; components = @{} } `
                    -InstallDir $install `
                    -ScriptDir $subscripts

                $state.OfflineMode | Should Be $false
                $state.Checked["tool"] | Should Be $false
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }
}

Describe "オフラインで配布物がない導入済みの部品を今のまま残す操作" {

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }

    # 1.0.0 を導入済みで、cmake と tool だけに 2.0.0 の配布物があります。
    function New-TestKeepFixture {
        param([array]$ExtraPackages = @(), [hashtable]$ExtraComponents = @{})
        $installDir = New-TestDirectory
        New-Item -ItemType Directory -Path (Join-Path $installDir "packages") | Out-Null
        New-Item -ItemType File -Path (Join-Path $installDir "packages\OFFLINE") | Out-Null
        New-TestArchive -Path (Join-Path $installDir "packages\cmake-2.0.0.zip") -Entries @("cmake.exe")
        $packages = @(
            (New-TestPackage -ShortName "cmake" -Version "2.0.0" -DetectFiles @("cmake.exe")),
            (New-TestPackage -ShortName "go" -Version "2.0.0" -DetectFiles @("go.exe")),
            (New-TestPackage -ShortName "fresh" -Version "2.0.0" -DetectFiles @("fresh.exe"))
        ) + $ExtraPackages
        $components = @{ cmake = (New-TestManifestEntry -Files @("cmake.exe")); go = (New-TestManifestEntry -Files @("go.exe")) }
        foreach ($name in $ExtraComponents.Keys) { $components[$name] = $ExtraComponents[$name] }
        foreach ($name in $components.Keys) {
            foreach ($file in $components[$name].files) { Set-Content -LiteralPath (Join-Path $installDir $file) -Value "old" }
        }
        return @{ InstallDir = $installDir; Packages = $packages; Manifest = (New-TestManifest -Components $components) }
    }

    # 画面のチェック欄と同じ表記 ([X] / [ ] / [R]) で、項目の選択を返します。
    function Get-TestSelection {
        param([hashtable]$State, [string]$ShortName)
        if ($State.Reinstall[$ShortName]) { return "R" }
        return $(if ($State.Checked[$ShortName]) { "X" } else { " " })
    }

    function Invoke-TestToggle {
        param([hashtable]$State, [string]$ShortName)
        $global:DevbinTestToggle = @{ State = $State; ShortName = $ShortName }
        InModuleScope Devbin {
            $state = $global:DevbinTestToggle.State
            $rows = @(Get-MenuRowList -State $state)
            for ($index = 0; $index -lt $rows.Count; $index++) {
                if ($rows[$index] -and $rows[$index].ShortName -eq $global:DevbinTestToggle.ShortName) { Toggle-CheckedItem -State $state -Index $index }
            }
        }
    }

    AfterEach { Remove-Variable -Name DevbinTestToggle, DevbinTestState, DevbinTestFixture, DevbinTestLines -Scope Global -ErrorAction SilentlyContinue }

    foreach ($status in @("Updateable", "Broken")) {
        It "そのまま適用すると止まり、Space で今のままにすると、その部品を変えずにほかの部品を更新する ($status)" {
            $fixture = New-TestKeepFixture
            try {
                if ($status -eq "Broken") { Remove-Item -LiteralPath (Join-Path $fixture.InstallDir "go.exe") }
                $record = $fixture.Manifest.components["go"] | ConvertTo-Json
                $state = New-TestMenuState -Fixture $fixture
                $state.Statuses["go"] | Should Be $status
                $state.DisableReasons["go"] | Should Be "Unavailable"
                Get-TestSelection -State $state -ShortName "go" | Should Be "R"

                $outcome = Invoke-TestMenuApply -State $state
                $outcome.NotStarted | Should Be $true
                $outcome.Offline | Should Be $true
                (@($outcome.MissingSources | ForEach-Object { "$($_.ShortName):$(@($_.KeepNames).Count)" }) -join ",") | Should Be "go:0"
                Get-TestSelection -State $state -ShortName "go" | Should Be "R"

                # 「選択なし」にした後も、元へ戻せます。
                foreach ($expected in @("X", " ", "R", "X")) {
                    Invoke-TestToggle -State $state -ShortName "go"
                    Get-TestSelection -State $state -ShortName "go" | Should Be $expected
                }

                $outcome = Invoke-TestMenuApply -State $state
                $outcome.Success | Should Be $true
                (@($outcome.Results | ForEach-Object { "$($_.Status):$($_.ShortName)" }) -join ",") | Should Be "Reinstalled:cmake"
                $fixture.Manifest.components["cmake"].version | Should Be "2.0.0"
                $fixture.Manifest.components["go"] | ConvertTo-Json | Should Be $record
                Test-Path -LiteralPath (Join-Path $fixture.InstallDir "go.exe") | Should Be ($status -eq "Updateable")
                # 続けて適用しても更新しないよう、「今のまま」の選択を保ちます。
                Get-TestSelection -State $state -ShortName "go" | Should Be "X"
            } finally {
                Remove-TestDirectory -Path $fixture.InstallDir
            }
        }
    }

    It "未導入で配布物がない部品と、外部に導入済みの部品は、いままでどおり切り替えられない" {
        $fixture = New-TestKeepFixture
        try {
            $state = New-TestMenuState -Fixture $fixture
            Invoke-TestToggle -State $state -ShortName "fresh"
            Get-TestSelection -State $state -ShortName "fresh" | Should Be " "

            $state.DisableReasons["go"] = "External"
            Invoke-TestToggle -State $state -ShortName "go"
            Get-TestSelection -State $state -ShortName "go" | Should Be " "
            Invoke-TestToggle -State $state -ShortName "go"
            Get-TestSelection -State $state -ShortName "go" | Should Be " "
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    It "表示しない依存部品の配布物がなければ、それを使う部品をすべて示し、すべて今のままにするとほかの部品を更新する" {
        $packages = @(
            (New-TestPackage -ShortName "lib" -Version "2.0.0" -DetectFiles @("lib.dll") -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "app-a" -DependsOn @("lib") -DetectFiles @("a.exe")),
            (New-TestPackage -ShortName "app-b" -DependsOn @("lib") -DetectFiles @("b.exe"))
        )
        $fixture = New-TestKeepFixture -ExtraPackages $packages -ExtraComponents @{
            "lib" = (New-TestManifestEntry -Files @("lib.dll")); "app-a" = (New-TestManifestEntry -Files @("a.exe")); "app-b" = (New-TestManifestEntry -Files @("b.exe"))
        }
        try {
            foreach ($name in @("app-a", "app-b", "go")) { New-TestArchive -Path (Join-Path $fixture.InstallDir "packages\$name-2.0.0.zip") -Entries @("$name.exe") }
            $state = New-TestMenuState -Fixture $fixture
            # 部品自体が古くなくても、そのまま適用すると止まることが分かるよう、「更新」を選んだ状態にします。
            foreach ($name in @("app-a", "app-b")) {
                $state.Statuses[$name] | Should Be "Installed"
                Get-TestSelection -State $state -ShortName $name | Should Be "R"
            }

            foreach ($name in @("app-a", "app-b")) {
                $outcome = Invoke-TestMenuApply -State $state
                $outcome.NotStarted | Should Be $true
                (@($outcome.MissingSources | ForEach-Object { "$($_.ShortName):$($_.KeepNames -join '+')" }) -join ",") | Should Be "lib:app-a+app-b"
                Invoke-TestToggle -State $state -ShortName $name
            }
            $global:DevbinTestLines = @()
            $global:DevbinTestState = $outcome
            InModuleScope Devbin {
                Mock Write-Host { $global:DevbinTestLines += [string]$Object }
                Show-ChangeOutcome -Outcome $global:DevbinTestState
            }
            ($global:DevbinTestLines -contains "     この配布物を必要とする部品: app-a、app-b") | Should Be $true
            (($global:DevbinTestLines -join "`n") -match "Space キーで \[X\]") | Should Be $true

            $outcome = Invoke-TestMenuApply -State $state
            $outcome.Success | Should Be $true
            (@($outcome.Results | ForEach-Object { "$($_.Status):$($_.ShortName)" }) -join ",") | Should Be "Reinstalled:cmake,Reinstalled:go"
            Get-Content -LiteralPath (Join-Path $fixture.InstallDir "lib.dll") | Should Be "old"
            foreach ($name in @("app-a", "app-b")) { Get-TestSelection -State $state -ShortName $name | Should Be "X" }
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    It "表示しない依存部品のファイルが廃止した部品のものなら、今のままにしても、ファイルを失わないよう止まる" {
        $packages = @(
            (New-TestPackage -ShortName "lib" -Version "2.0.0" -DetectFiles @("lib.dll") -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "app" -DependsOn @("lib") -DetectFiles @("app.exe"))
        )
        $fixture = New-TestKeepFixture -ExtraPackages $packages -ExtraComponents @{
            "old-libs" = (New-TestManifestEntry -Files @("lib.dll")); "app" = (New-TestManifestEntry -Files @("app.exe"))
        }
        try {
            foreach ($name in @("app", "go")) { New-TestArchive -Path (Join-Path $fixture.InstallDir "packages\$name-2.0.0.zip") -Entries @("$name.exe") }
            $state = New-TestMenuState -Fixture $fixture
            Get-TestSelection -State $state -ShortName "app" | Should Be "X"
            $outcome = Invoke-TestMenuApply -State $state
            $outcome.NotStarted | Should Be $true
            (@($outcome.MissingSources | ForEach-Object { "$($_.ShortName):$($_.KeepNames.Count):$($_.ReplacesRetired)" }) -join ",") | Should Be "lib:0:True"
            Test-Path -LiteralPath (Join-Path $fixture.InstallDir "lib.dll") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }
}

Describe "Get-DisabledStatusDisplay" {

    It "Unavailable と External を分ける" {
        InModuleScope Devbin {
            (Get-DisabledStatusDisplay -Reason "Unavailable").Label | Should Be "Unavailable"
            (Get-DisabledStatusDisplay -Reason "External").Label | Should Be "External"
            (Get-DisabledStatusDisplay -Reason "").Label | Should Be "External"
        }
    }
}

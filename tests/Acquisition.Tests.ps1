# Acquisition.Tests.ps1
# パッケージ取得処理 (対象選択、取得、検証、旧ファイル整理) のテスト
# 外部通信は行わず、Save-DownloadedFile をモックして検証します。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Select-TargetPackages" {

    $packages = @(
        (New-TestPackage -ShortName "a"),
        (New-TestPackage -ShortName "b")
    )

    It "指定が無ければ全件を返す" {
        (@(Select-TargetPackages -Packages $packages) | ForEach-Object { $_.ShortName }) -join "," | Should Be "a,b"
    }

    It "指定した ShortName だけを返す" {
        (@(Select-TargetPackages -Packages $packages -ShortNames @("b")) | ForEach-Object { $_.ShortName }) -join "," | Should Be "b"
    }

    It "cmd から渡されるカンマ区切りも複数の名前として選択する" {
        (@(Select-TargetPackages -Packages $packages -ShortNames @("a, b")) | ForEach-Object { $_.ShortName }) -join "," | Should Be "a,b"
    }

    It "重複した指定はひとつにまとめる" {
        @(Select-TargetPackages -Packages $packages -ShortNames @("a", "a")).Count | Should Be 1
    }

    It "未定義の ShortName は例外にする" {
        { Select-TargetPackages -Packages $packages -ShortNames @("missing") } | Should Throw
    }
}

Describe "Get-ArchiveDownloadTargets" {

    It "DownloadUrl のあるパッケージだけを対象にする" {
        $packages = @(
            (New-TestPackage -ShortName "a" -Version "1.0.0" -Extra @{ DownloadUrl = "https://example.com/a.zip" }),
            (New-TestPackage -ShortName "b")
        )
        $targets = @(Get-ArchiveDownloadTargets -Packages $packages)

        $targets.Count | Should Be 1
        $targets[0].FileName | Should Be "a-1.0.0.zip"
    }

    It "DownloadHeaders を引き継ぐ" {
        $packages = @(
            (New-TestPackage -ShortName "a" -Extra @{
                DownloadUrl = "https://example.com/a.zip"
                DownloadHeaders = @{ "User-Agent" = "devbin" }
            })
        )
        $targets = @(Get-ArchiveDownloadTargets -Packages $packages)

        $targets[0].Headers["User-Agent"] | Should Be "devbin"
    }
}

Describe "Remove-OldPackageFiles" {

    It "現行以外の一致ファイルと元ファイル名を消す" {
        $dir = New-TestDirectory
        try {
            $package = New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                ArchivePattern = "^tool-.*\.zip$"
                DownloadUrl = "https://example.com/tool.zip"
            }
            New-Item -ItemType File -Path (Join-Path $dir "tool-2.0.0.zip") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $dir "tool-1.0.0.zip") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $dir "tool.zip") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $dir "other-1.0.0.zip") -Force | Out-Null

            Remove-OldPackageFiles -Package $package -CurrentFileName "tool-2.0.0.zip" -PackagesDir $dir

            (Test-Path (Join-Path $dir "tool-2.0.0.zip")) | Should Be $true
            (Test-Path (Join-Path $dir "tool-1.0.0.zip")) | Should Be $false
            (Test-Path (Join-Path $dir "tool.zip")) | Should Be $false
            (Test-Path (Join-Path $dir "other-1.0.0.zip")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }
}

Describe "Invoke-ArchiveDownload" {

    It "取得に失敗したら旧ファイルを消さない" {
        $dir = New-TestDirectory
        try {
            $package = New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                ArchivePattern = "^tool-.*\.zip$"
                DownloadUrl = "https://example.com/tool.zip"
            }
            New-Item -ItemType File -Path (Join-Path $dir "tool-1.0.0.zip") -Force | Out-Null

            InModuleScope Devbin {
                Mock Save-DownloadedFile { return $false }
            }

            $targets = @(Get-ArchiveDownloadTargets -Packages @($package))
            $result = Invoke-ArchiveDownload -Targets $targets -PackagesDir $dir

            $result.Success | Should Be $false
            ($result.FailedShortNames -join ",") | Should Be "tool"
            (Test-Path (Join-Path $dir "tool-1.0.0.zip")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "取得に成功したら旧ファイルを整理する" {
        $dir = New-TestDirectory
        try {
            $package = New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                ArchivePattern = "^tool-.*\.zip$"
                DownloadUrl = "https://example.com/tool.zip"
            }
            New-Item -ItemType File -Path (Join-Path $dir "tool-1.0.0.zip") -Force | Out-Null

            $global:DevbinTestPackagesDir = $dir
            InModuleScope Devbin {
                Mock Save-DownloadedFile {
                    New-Item -ItemType File -Path (Join-Path $global:DevbinTestPackagesDir "tool-2.0.0.zip") -Force | Out-Null
                    return $true
                }
            }

            $targets = @(Get-ArchiveDownloadTargets -Packages @($package))
            $result = Invoke-ArchiveDownload -Targets $targets -PackagesDir $dir

            $result.Success | Should Be $true
            (Test-Path (Join-Path $dir "tool-2.0.0.zip")) | Should Be $true
            (Test-Path (Join-Path $dir "tool-1.0.0.zip")) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }
}

Describe "Get-ManagedPackageKeepRelativePaths / Remove-UnreferencedPackageFiles" {

    It "現行アーカイブと OFFLINE と管理ツリーを残す" {
        $dir = New-TestDirectory
        try {
            $packagesDir = Join-Path $dir "packages"
            New-Item -ItemType Directory -Path (Join-Path $packagesDir "npm-packages\pnpm\cache\_cacache\index-v5") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $packagesDir "pip-packages") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $packagesDir "vsbt") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "OFFLINE") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "tool-2.0.0.zip") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "npm-packages\pnpm\cache\_cacache\index-v5\entry") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "pip-packages\pip-26.2.1-py3-none-any.whl") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "vsbt\channel_release.json") -Force | Out-Null

            $packages = @(
                (New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{ DownloadUrl = "https://example.com/tool.zip" }),
                (New-TestPackage -ShortName "pnpm" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "pnpm" }),
                (New-TestPackage -ShortName "python" -Extra @{ ExtractStrategy = "TargetDirectory" }),
                (New-TestPackage -ShortName "vsbt" -Extra @{ ExtractStrategy = "VSBuildTools" })
            )

            $keep = @(Get-ManagedPackageKeepRelativePaths -Packages $packages -PackagesDir $packagesDir)
            ($keep -contains "OFFLINE") | Should Be $true
            ($keep -contains "tool-2.0.0.zip") | Should Be $true
            ($keep -contains "npm-packages\pnpm\cache\_cacache\index-v5\entry") | Should Be $true
            ($keep -contains "pip-packages\pip-26.2.1-py3-none-any.whl") | Should Be $true
            ($keep -contains "vsbt\channel_release.json") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "許可リストに無いファイルと空ディレクトリを削除する" {
        $dir = New-TestDirectory
        try {
            $packagesDir = Join-Path $dir "packages"
            New-Item -ItemType Directory -Path (Join-Path $packagesDir "junk") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "OFFLINE") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "tool-2.0.0.zip") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "tool-1.0.0.zip") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $packagesDir "junk\extra.txt") -Force | Out-Null

            $result = Remove-UnreferencedPackageFiles -PackagesDir $packagesDir -KeepRelativePaths @("OFFLINE", "tool-2.0.0.zip")

            $result.RemovedCount | Should Be 2
            (Test-Path (Join-Path $packagesDir "OFFLINE")) | Should Be $true
            (Test-Path (Join-Path $packagesDir "tool-2.0.0.zip")) | Should Be $true
            (Test-Path (Join-Path $packagesDir "tool-1.0.0.zip")) | Should Be $false
            (Test-Path (Join-Path $packagesDir "junk")) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }
}

Describe "Invoke-PackageAcquisition の未使用資材整理" {

    It "全件成功時はカタログ外のファイルを削除する" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $packagesDir = Join-Path $root "packages"
                New-Item -ItemType Directory -Path (Join-Path $packagesDir "npm-packages\oldpkg\archives") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packagesDir "OFFLINE") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packagesDir "tool-2.0.0.zip") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packagesDir "leftover.zip") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packagesDir "npm-packages\oldpkg\archives\old.tgz") -Force | Out-Null

                $pkg = New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                    DownloadUrl = "https://example.invalid/tool.zip"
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
                (Test-Path (Join-Path $packagesDir "OFFLINE")) | Should Be $true
                (Test-Path (Join-Path $packagesDir "tool-2.0.0.zip")) | Should Be $true
                (Test-Path (Join-Path $packagesDir "leftover.zip")) | Should Be $false
                (Test-Path (Join-Path $packagesDir "npm-packages\oldpkg")) | Should Be $false
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "部分取得では指定外のファイルを残す" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $packagesDir = Join-Path $root "packages"
                New-Item -ItemType Directory -Path $packagesDir -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packagesDir "tool-2.0.0.zip") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packagesDir "other-1.0.0.zip") -Force | Out-Null

                $packages = @(
                    (New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                        DownloadUrl = "https://example.invalid/tool.zip"
                        ArchivePattern = "^tool-.*\.zip$"
                    }),
                    (New-TestPackage -ShortName "other" -Version "1.0.0" -Extra @{
                        DownloadUrl = "https://example.invalid/other.zip"
                        ArchivePattern = "^other-.*\.zip$"
                    })
                )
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

                $result = Invoke-PackageAcquisition -Packages $packages -Context $context -ShortNames @("tool")
                $result.Success | Should Be $true
                (Test-Path (Join-Path $packagesDir "other-1.0.0.zip")) | Should Be $true
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "取得失敗時は全域掃除をしない" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $root = New-TestDirectory
            try {
                $packagesDir = Join-Path $root "packages"
                New-Item -ItemType Directory -Path $packagesDir -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $packagesDir "leftover.zip") -Force | Out-Null

                $pkg = New-TestPackage -ShortName "tool" -Version "2.0.0" -Extra @{
                    DownloadUrl = "https://example.invalid/tool.zip"
                    ArchivePattern = "^tool-.*\.zip$"
                }
                $context = [PSCustomObject]@{
                    PackagesDir    = $packagesDir
                    SubscriptsDir  = (Join-Path $root "subscripts")
                    PipPackagesDir = Join-Path $packagesDir "pip-packages"
                }
                Mock Invoke-ArchiveDownload {
                    [PSCustomObject]@{
                        Success          = $false
                        SuccessCount     = 0
                        TotalCount       = 1
                        FailedShortNames = @("tool")
                    }
                }
                Mock Test-ShouldAcquirePipWheels { $false }

                $result = Invoke-PackageAcquisition -Packages @($pkg) -Context $context
                $result.Success | Should Be $false
                (Test-Path (Join-Path $packagesDir "leftover.zip")) | Should Be $true
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }
}

Describe "Save-DownloadedFile" {

    It "既存ファイルがあり -Force が無ければ取得しない" {
        $dir = New-TestDirectory
        try {
            $outputPath = Join-Path $dir "tool.zip"
            Set-Content -Path $outputPath -Value "original" -Encoding Ascii

            InModuleScope Devbin {
                Mock Invoke-WebRequest { throw "should not be called" }
            }

            (Save-DownloadedFile -Url "https://example.com/tool.zip" -OutputPath $outputPath) | Should Be $true
            (Get-Content $outputPath -Raw).Trim() | Should Be "original"
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "配置に失敗した場合も取得失敗を返す" {
        $dir = New-TestDirectory
        $lockedFile = $null
        try {
            $outputPath = Join-Path $dir "tool.zip"
            [IO.File]::WriteAllText($outputPath, "original")
            $lockedFile = [IO.File]::Open($outputPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            InModuleScope Devbin {
                Mock Invoke-WebRequest { [IO.File]::WriteAllText($OutFile, "downloaded") }
            }
            (Save-DownloadedFile -Url "https://example.invalid/tool.zip" -OutputPath $outputPath -Force) | Should Be $false
            [IO.File]::ReadAllText($outputPath) | Should Be "original"
            (Test-Path "$outputPath.download") | Should Be $false
        } finally {
            if ($lockedFile) { $lockedFile.Dispose() }
            Remove-TestDirectory -Path $dir
        }
    }

    It "取得に失敗しても既存ファイルを壊さない" {
        $dir = New-TestDirectory
        try {
            $outputPath = Join-Path $dir "tool.zip"
            Set-Content -Path $outputPath -Value "original" -Encoding Ascii

            InModuleScope Devbin {
                Mock Invoke-WebRequest {
                    [IO.File]::WriteAllText($OutFile, "partial")
                    throw "network error"
                }
                Mock Start-Sleep { }
            }

            (Save-DownloadedFile -Url "https://example.com/tool.zip" -OutputPath $outputPath -Force) | Should Be $false
            (Get-Content $outputPath -Raw).Trim() | Should Be "original"
            (Test-Path "$outputPath.download") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    foreach ($failures in 0..3) {
        It "取得が $failures 回失敗した場合に、3 回まで 5 秒おきに試す" {
            $dir = New-TestDirectory
            try {
                $outputPath = Join-Path $dir "tool.zip"
                # モックはモジュールの中で動くため、回数はグローバル変数で受け渡す
                $global:DevbinTestDownload = @{ Remaining = $failures; Requests = 0; Waits = @() }
                InModuleScope Devbin {
                    Mock Invoke-WebRequest {
                        $global:DevbinTestDownload.Requests++
                        if ($global:DevbinTestDownload.Remaining -gt 0) {
                            $global:DevbinTestDownload.Remaining--
                            [IO.File]::WriteAllText($OutFile, "partial")
                            throw "(403) Forbidden"
                        }
                        [IO.File]::WriteAllText($OutFile, "downloaded")
                    }
                    Mock Start-Sleep { $global:DevbinTestDownload.Waits += $Seconds }
                }
                $result = Save-DownloadedFile -Url "https://example.com/tool.zip" -OutputPath $outputPath
                $counts = $global:DevbinTestDownload

                $result | Should Be ($failures -lt 3)
                $counts.Requests | Should Be ([math]::Min($failures + 1, 3))
                ($counts.Waits -join ",") | Should Be ((@(5, 5) | Select-Object -First $failures) -join ",")
                (Test-Path $outputPath) | Should Be ($failures -lt 3)
                if ($failures -lt 3) {
                    [IO.File]::ReadAllText($outputPath) | Should Be "downloaded"
                }
                (Test-Path "$outputPath.download") | Should Be $false
            } finally {
                Remove-Variable -Name DevbinTestDownload -Scope Global -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $dir
            }
        }
    }

    It "保存先へ配置できない場合は、取得し直さない" {
        $dir = New-TestDirectory
        try {
            $outputPath = Join-Path $dir "tool.zip"
            InModuleScope Devbin {
                Mock Invoke-WebRequest { [IO.File]::WriteAllText($OutFile, "downloaded") }
                Mock Move-Item { throw "access denied" }
                Mock Start-Sleep { throw "should not wait" }
            }

            (Save-DownloadedFile -Url "https://example.com/tool.zip" -OutputPath $outputPath) | Should Be $false
            Assert-MockCalled Invoke-WebRequest -ModuleName Devbin -Times 1 -Exactly -Scope It
            (Test-Path "$outputPath.download") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }
}

Describe "Save-DownloadedFile の SHA-256 の照合" {

    # 取得のたびに、Bodies の内容を順に保存します。最後の内容は、繰り返し使います。
    Mock Invoke-WebRequest -ModuleName Devbin {
        $state = $global:DevbinTestDownload
        [IO.File]::WriteAllText($OutFile, $state.Bodies[[math]::Min($state.Requests, $state.Bodies.Count - 1)])
        $state.Requests++
    }
    Mock Start-Sleep -ModuleName Devbin { $global:DevbinTestDownload.Waits += $Seconds }
    # SHA-256("good")
    $goodSha256 = "770e607624d689265ca6c44884d0807d9b054d23c473c106c72be9de08b7376c"

    # 戻り値: Result / Requests / Waits / Content (保存先の内容。なければ空) / Failure / Text (画面の表示)
    function Invoke-TestDownload {
        param([string]$Existing, [string[]]$Bodies = @("good"), [string]$Sha256 = $goodSha256)

        $dir = New-TestDirectory
        try {
            $outputPath = Join-Path $dir "tool.zip"
            if ($Existing) { [IO.File]::WriteAllText($outputPath, $Existing) }
            $global:DevbinTestDownload = @{ Requests = 0; Waits = @(); Bodies = $Bodies }
            $outcome = @{}
            $output = @(Save-DownloadedFile -Url "https://example.com/tool.zip" -OutputPath $outputPath -Sha256 $Sha256 -Outcome $outcome 6>&1)
            return @{
                Result   = $output[-1]
                Text     = ($output | ForEach-Object { "$_" }) -join "`n"
                Requests = $global:DevbinTestDownload.Requests
                Waits    = $global:DevbinTestDownload.Waits -join ","
                Content  = $(if (Test-Path $outputPath) { [IO.File]::ReadAllText($outputPath) } else { "" })
                Rest     = @(Get-ChildItem $dir | Where-Object { $_.Name -ne "tool.zip" }).Count
                Failure  = $outcome.Failure
            }
        } finally {
            Remove-Variable -Name DevbinTestDownload -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $dir
        }
    }

    It "一致したファイルを保存する。定義の大文字と小文字は区別しない" {
        foreach ($sha256 in @($goodSha256, $goodSha256.ToUpperInvariant())) {
            $run = Invoke-TestDownload -Sha256 $sha256
            $run.Result | Should Be $true
            $run.Requests | Should Be 1
            $run.Content | Should Be "good"
        }
    }

    It "一致しなければ取得の失敗として数え、一致するまで 3 回試す" {
        $run = Invoke-TestDownload -Bodies @("bad", "bad", "good")
        $run.Result | Should Be $true
        $run.Requests | Should Be 3
        $run.Waits | Should Be "5,5"
        $run.Content | Should Be "good"
    }

    It "3 回とも一致しなければ保存せず、定義の値と実際の値を示す" {
        $run = Invoke-TestDownload -Bodies @("bad")
        $run.Result | Should Be $false
        $run.Requests | Should Be 3
        $run.Content | Should Be ""
        $run.Rest | Should Be 0
        $run.Failure.ExpectedSha256 | Should Be $goodSha256
        $run.Failure.ActualSha256 | Should Match '^[0-9a-f]{64}$'
        $run.Text.Contains($goodSha256) | Should Be $true
        $run.Text.Contains($run.Failure.ActualSha256) | Should Be $true
    }

    It "手元のファイルが一致すれば取得せず、一致しなければ取得し直す" {
        $run = Invoke-TestDownload -Existing "good"
        $run.Result | Should Be $true
        $run.Requests | Should Be 0

        $run = Invoke-TestDownload -Existing "bad"
        $run.Result | Should Be $true
        $run.Requests | Should Be 1
        $run.Content | Should Be "good"
        $run.Text.Contains("SHA-256 が一致しないため、取得し直します") | Should Be $true
    }

    It "取得し直せなくても、手元のファイルを消さない" {
        $run = Invoke-TestDownload -Existing "old" -Bodies @("bad")
        $run.Result | Should Be $false
        $run.Content | Should Be "old"
        $run.Rest | Should Be 0
    }
}

Describe "Save-DownloadedFile の GitHub の API への切り替え" {

    $releaseUrl = "https://github.com/owner/tool/releases/download/v1%2B2/tool-1.0.zip"
    Mock Invoke-WebRequest -ModuleName Devbin { $global:DevbinTestGitHub.Direct++; throw "(504) Gateway Timeout" }
    Mock Start-Sleep -ModuleName Devbin { }
    # GitHub の API と、配布物を置くサーバーの応答をまねます。
    Mock Send-GitHubRequest -ModuleName Devbin {
        $state = $global:DevbinTestGitHub
        $state.Requests += "$($Uri.AbsoluteUri)|$($Headers['Accept'])|$($Headers['Authorization'])"
        if ($state.Fails) { throw "(403) rate limit exceeded" }
        if ($Uri.AbsolutePath -like "*/releases/tags/*") {
            $json = '{ "assets": [ { "name": "other.zip", "url": "https://api.github.com/repos/owner/tool/releases/assets/1", "digest": null },' +
                ' { "name": "tool-1.0.zip", "url": "https://api.github.com/repos/owner/tool/releases/assets/2", "digest": "sha256:' + ("AB" * 32) + '" } ] }'
            return [PSCustomObject]@{ RedirectUri = $null; Content = $json }
        }
        if ($Uri.Host -eq "api.github.com") {
            return [PSCustomObject]@{ RedirectUri = [Uri]"https://objects.example.invalid/tool?signature=1"; Content = "" }
        }
        [IO.File]::WriteAllText($OutputPath, "good")
        return [PSCustomObject]@{ RedirectUri = $null; Content = "" }
    }

    # 戻り値: Result / Direct (直接の取得の回数) / Requests (API の経路の要求) / Content / Failure
    function Invoke-TestGitHubDownload {
        param([string]$Url, [string]$Token = "", [switch]$Fails, [string]$Sha256 = "")

        $dir = New-TestDirectory
        $savedToken = $env:DEVBIN_GITHUB_TOKEN
        try {
            $env:DEVBIN_GITHUB_TOKEN = $Token
            $global:DevbinTestGitHub = @{ Direct = 0; Requests = @(); Fails = [bool]$Fails }
            $outputPath = Join-Path $dir "tool-1.0.zip"
            $outcome = @{}
            $result = Save-DownloadedFile -Url $Url -OutputPath $outputPath -Sha256 $Sha256 -Outcome $outcome
            return @{
                Result = $result; Direct = $global:DevbinTestGitHub.Direct; Requests = @($global:DevbinTestGitHub.Requests); Failure = $outcome.Failure
                Content = $(if (Test-Path $outputPath) { [IO.File]::ReadAllText($outputPath) } else { "" })
            }
        } finally {
            $env:DEVBIN_GITHUB_TOKEN = $savedToken
            Remove-Variable -Name DevbinTestGitHub -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $dir
        }
    }

    It "3 回とも失敗したら API から取得し、トークンは api.github.com だけに送る" {
        $run = Invoke-TestGitHubDownload -Url $releaseUrl -Token "secret"
        $run.Result | Should Be $true
        $run.Direct | Should Be 3
        $run.Content | Should Be "good"
        ($run.Requests -join "`n") | Should Be (@(
            "https://api.github.com/repos/owner/tool/releases/tags/v1%2B2|application/vnd.github+json|Bearer secret"
            "https://api.github.com/repos/owner/tool/releases/assets/2|application/octet-stream|Bearer secret"
            "https://objects.example.invalid/tool?signature=1||"
        ) -join "`n")
    }

    It "トークンがなければ、トークンなしで要求する" {
        $run = Invoke-TestGitHubDownload -Url $releaseUrl
        $run.Result | Should Be $true
        @($run.Requests | Where-Object { $_ -match "Bearer" }).Count | Should Be 0
    }

    It "API から取得したファイルも照合する" {
        $run = Invoke-TestGitHubDownload -Url $releaseUrl -Sha256 ("0" * 64)
        $run.Result | Should Be $false
        $run.Content | Should Be ""
        $run.Failure.ExpectedSha256 | Should Be ("0" * 64)
    }

    It "API からも取得できなければ、最後のエラーを返す" {
        $run = Invoke-TestGitHubDownload -Url $releaseUrl -Fails
        $run.Result | Should Be $false
        $run.Direct | Should Be 3
        $run.Requests.Count | Should Be 1
        $run.Failure.Message | Should Be "(403) rate limit exceeded"
    }

    It "GitHub のリリース以外の URL では API を使わない" {
        foreach ($url in @(
            "https://example.com/owner/tool/releases/download/v1/tool-1.0.zip",
            "https://gitlab.com/owner/tool/releases/download/v1/tool-1.0.zip",
            "https://github.com/owner/tool/archive/refs/tags/v1.zip",
            "https://github.com.example.com/owner/tool/releases/download/v1/tool-1.0.zip"
        )) {
            $run = Invoke-TestGitHubDownload -Url $url -Token "secret"
            $run.Result | Should Be $false
            $run.Direct | Should Be 3
            $run.Requests.Count | Should Be 0
        }
    }

    It "リリースの情報から、配布元の SHA-256 を読み取る" {
        $global:DevbinTestGitHub = @{ Direct = 0; Requests = @(); Fails = $false }
        try {
            InModuleScope Devbin {
                (Get-GitHubReleaseAsset -Url "https://github.com/owner/tool/releases/download/v1/tool-1.0.zip").Sha256 | Should Be ("ab" * 32)
                (Get-GitHubReleaseAsset -Url "https://github.com/owner/tool/releases/download/v1/other.zip").Sha256 | Should Be ""
                { Get-GitHubReleaseAsset -Url "https://github.com/owner/tool/releases/download/v1/missing.zip" } | Should Throw "missing.zip"
            }
        } finally {
            Remove-Variable -Name DevbinTestGitHub -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe "変更を始める前の SHA-256 の照合" {

    Mock Start-Sleep -ModuleName Devbin { }
    Mock Invoke-WebRequest -ModuleName Devbin {
        $global:DevbinTestRequests++
        if ($global:DevbinTestBody -eq "") { throw "network error" }
        [IO.File]::WriteAllText($OutFile, $global:DevbinTestBody)
    }

    # 手元の tool-1.0.0.zip の内容が "bad" の状態で、配布物を準備します。get-pip と同じく展開しない部品 (CopyToPackages) も同じ結果になります。
    function Get-TestMissingSourceText {
        param([string]$Body, [string]$Strategy, [switch]$Offline)

        $root = New-TestDirectory
        try {
            $global:DevbinTestRequests = 0
            $global:DevbinTestBody = $Body
            $packagesDir = Join-Path $root "packages"
            New-Item -ItemType Directory -Path $packagesDir, (Join-Path $root "subscripts") -Force | Out-Null
            $archivePath = Join-Path $packagesDir "tool-1.0.0.zip"
            [IO.File]::WriteAllText($archivePath, "bad")
            if ($Offline) { New-Item -ItemType File -Path (Join-Path $packagesDir "OFFLINE") -Force | Out-Null }
            $global:DevbinTestArguments = @{
                ShortNames = @("tool"); InstallDir = (Join-Path $root "bin"); ScriptDir = (Join-Path $root "subscripts")
                Packages   = @(New-TestPackage -ShortName "tool" -Extra @{
                    DownloadUrl = "https://example.invalid/tool-1.0.0.zip"; ExtractStrategy = $Strategy
                    Sha256 = "770e607624d689265ca6c44884d0807d9b054d23c473c106c72be9de08b7376c"
                })
            }
            $missing = @(InModuleScope Devbin {
                $arguments = $global:DevbinTestArguments
                Get-ChangePlanMissingSources @arguments
            }) | Where-Object { $_.Item -notmatch "wheel" }
            $kind = @($missing | ForEach-Object { if ($_.Failure.ExpectedSha256) { "mismatch" } else { "error" } }) -join ","
            return "missing=$kind,requests=$($global:DevbinTestRequests),content=$([IO.File]::ReadAllText($archivePath))"
        } finally {
            Remove-Variable -Name DevbinTestRequests, DevbinTestBody, DevbinTestArguments -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $root
        }
    }

    foreach ($strategy in @("Standard", "CopyToPackages")) {
        It "$strategy の部品は、手元のファイルが一致しなければ取得し直し、できなければ準備の失敗にする" {
            Mock Invoke-PipWheelDownload -ModuleName Devbin { [PSCustomObject]@{ Success = $true; Skipped = $true; Missing = @(); Message = "" } }
            Get-TestMissingSourceText -Strategy $strategy -Body "good" | Should Be "missing=,requests=1,content=good"
            Get-TestMissingSourceText -Strategy $strategy -Body "other" | Should Be "missing=mismatch,requests=3,content=bad"
            Get-TestMissingSourceText -Strategy $strategy -Body "" | Should Be "missing=error,requests=3,content=bad"
        }

        It "$strategy の部品は、packages\OFFLINE があれば取得せずに準備の失敗にする" {
            Get-TestMissingSourceText -Strategy $strategy -Body "good" -Offline | Should Be "missing=mismatch,requests=0,content=bad"
        }
    }
}

Describe "Test-ShouldAcquirePipWheels" {

    It "対象を絞り込んでいなければ取得する" {
        InModuleScope Devbin {
            Test-ShouldAcquirePipWheels -TargetPackages @() -RequestedShortNames @() | Should Be $true
        }
    }

    It "python が対象に含まれていれば取得する" {
        $global:DevbinTestTargets = @((New-TestPackage -ShortName "python"))
        InModuleScope Devbin {
            Test-ShouldAcquirePipWheels -TargetPackages $global:DevbinTestTargets -RequestedShortNames @("python") | Should Be $true
        }
    }

    It "PipInstall 戦略が対象に含まれていれば取得する" {
        $global:DevbinTestTargets = @((New-TestPackage -ShortName "yamllint" -Extra @{ ExtractStrategy = "PipInstall" }))
        InModuleScope Devbin {
            Test-ShouldAcquirePipWheels -TargetPackages $global:DevbinTestTargets -RequestedShortNames @("yamllint") | Should Be $true
        }
    }

    It "無関係なパッケージだけなら取得しない" {
        $global:DevbinTestTargets = @((New-TestPackage -ShortName "nodejs"))
        InModuleScope Devbin {
            Test-ShouldAcquirePipWheels -TargetPackages $global:DevbinTestTargets -RequestedShortNames @("nodejs") | Should Be $false
        }
    }
}

Describe "Invoke-NpmCacheDownload" {

    It "対象が無ければ何もしない" {
        $result = Invoke-NpmCacheDownload -NpmInstallPackages @() -PackagesDir "C:\nonexistent-devbin-test"
        $result.Success | Should Be $true
        $result.Skipped | Should Be $true
    }
}

Describe "Get-VsBuildToolsParameters" {

    It "VSBTConfig から引数を組み立てる" {
        InModuleScope Devbin {
            $package = @{
                ShortName = "vsbt"
                VSBTConfig = @{
                    MSVCVersion = "14.44"
                    SDKVersion  = "10.0.26100.0"
                    Target      = "x64"
                    HostArch    = "x64"
                }
            }
            $parameters = Get-VsBuildToolsParameters -PackageConfig $package
            $parameters.MSVCVersion | Should Be "14.44"
            $parameters.Target | Should Be "x64"
        }
    }

    It "VSBTConfig が無ければ例外にする" {
        InModuleScope Devbin {
            { Get-VsBuildToolsParameters -PackageConfig @{ ShortName = "vsbt" } } | Should Throw
        }
    }
}

Describe "Setup-VSBT.ps1 のモジュール再読み込み防止" {

    It "取得側は内部呼び出し用スイッチを渡す" {
        $dir = New-TestDirectory
        try {
            $fakeScript = @'
param(
    [string]$MSVCVersion,
    [string]$SDKVersion,
    [string]$Target,
    [string]$HostArch,
    [string]$DownloadsPath,
    [switch]$DownloadOnly,
    [switch]$AcceptLicense,
    [switch]$SkipDevbinModuleImport
)
$global:DevbinTestVsbtDownloadSkippedImport = [bool]$SkipDevbinModuleImport
$global:DevbinTestVsbtDownloadPath = [string]$DownloadsPath
'@
            Set-Content -LiteralPath (Join-Path $dir "Setup-VSBT.ps1") -Value $fakeScript -Encoding UTF8
            $global:DevbinTestVsbtDownloadSkippedImport = $false
            $package = @{
                ShortName = "vsbt"
                VSBTConfig = @{
                    MSVCVersion = "14.44"
                    SDKVersion = "26100"
                    Target = "x64"
                    HostArch = "x64"
                }
            }

            $result = Invoke-VsBuildToolsDownload -PackageConfig $package -SubscriptsDir $dir

            $result.Success | Should Be $true
            $global:DevbinTestVsbtDownloadSkippedImport | Should Be $true
            # 実行したフォルダーによらず、導入の処理と同じ場所です。
            $global:DevbinTestVsbtDownloadPath | Should Be (Join-Path (Split-Path -Parent $dir) "packages\vsbt")
        } finally {
            Remove-Variable -Name DevbinTestVsbtDownloadSkippedImport -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable -Name DevbinTestVsbtDownloadPath -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $dir
        }
    }

    It "導入側も内部呼び出し用スイッチを渡す" {
        $dir = New-TestDirectory
        try {
            $fakeScript = @'
param(
    [string]$MSVCVersion,
    [string]$SDKVersion,
    [string]$Target,
    [string]$HostArch,
    [string]$OutputPath,
    [string]$DownloadsPath,
    [switch]$AcceptLicense,
    [switch]$OfflineMode,
    [switch]$SkipDevbinModuleImport
)
$global:DevbinTestVsbtExtractSkippedImport = [bool]$SkipDevbinModuleImport
$global:DevbinTestVsbtExtractOfflineMode = [bool]$OfflineMode
$global:DevbinTestVsbtExtractDownloadsPath = [string]$DownloadsPath
'@
            Set-Content -LiteralPath (Join-Path $dir "Setup-VSBT.ps1") -Value $fakeScript -Encoding UTF8
            $global:DevbinTestVsbtExtractSkippedImport = $false
            $global:DevbinTestVsbtExtractDir = $dir
            $global:DevbinTestVsbtExtractConfig = @{
                DisplayName = "Visual Studio Build Tools"
                ExtractedName = "vsbt"
                VSBTConfig = @{
                    MSVCVersion = "14.44"
                    SDKVersion = "26100"
                    Target = "x64"
                    HostArch = "x64"
                }
            }

            InModuleScope Devbin {
                $global:LASTEXITCODE = 0
                $result = Invoke-VSBuildToolsExtract `
                    -BinDir $global:DevbinTestVsbtExtractDir `
                    -ScriptDir $global:DevbinTestVsbtExtractDir `
                    -Config $global:DevbinTestVsbtExtractConfig
                $result | Should Be $true
            }

            $global:DevbinTestVsbtExtractSkippedImport | Should Be $true
            $global:DevbinTestVsbtExtractOfflineMode | Should Be $false
            $expectedDownloads = Join-Path (Split-Path -Parent $dir) "packages\vsbt"
            $global:DevbinTestVsbtExtractDownloadsPath | Should Be $expectedDownloads
        } finally {
            Remove-Variable -Name DevbinTestVsbtExtractSkippedImport -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable -Name DevbinTestVsbtExtractOfflineMode -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable -Name DevbinTestVsbtExtractDownloadsPath -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable -Name DevbinTestVsbtExtractDir -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable -Name DevbinTestVsbtExtractConfig -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $dir
        }
    }

    It "取得と導入の成否を、スクリプトが返した終了コードだけで判定し、出力を戻り値に混ぜない" {
        $dir = New-TestDirectory
        try {
            $package = @{ ShortName = "vsbt"; DisplayName = "vsbt"; ExtractedName = "vsbt"; ExtractStrategy = "VSBuildTools"; VSBTConfig = @{ MSVCVersion = "1"; SDKVersion = "1"; Target = "x64"; HostArch = "x64" } }
            foreach ($case in @(@{ Last = "exit 1"; Expected = $false }, @{ Last = "throw 'x'"; Expected = $false }, @{ Last = ""; Expected = $true })) {
                Set-Content -LiteralPath (Join-Path $dir "Setup-VSBT.ps1") -Encoding ASCII -Value "Write-Output 'line'`n$($case.Last)"
                # 以前のコマンドの終了コードが残っている状態です。
                $global:LASTEXITCODE = if ($case.Expected) { 5 } else { 0 }
                $result = @(Invoke-ExtractStrategy -PackageConfig $package -BinDir $dir -ScriptDir $dir)
                ($result -join ",") | Should Be ([string]$case.Expected)

                if ($case.Last -match "throw") { continue }
                $global:LASTEXITCODE = if ($case.Expected) { 5 } else { 0 }
                $result = @(Invoke-VsBuildToolsDownload -PackageConfig $package -SubscriptsDir $dir)
                (@($result | ForEach-Object { $_.Success }) -join ",") | Should Be ([string]$case.Expected)
                $result.Count | Should Be 1
            }
        } finally {
            $global:LASTEXITCODE = 0
            Remove-TestDirectory -Path $dir
        }
    }

    It "マニフェスト取得は終了エラーにしない" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $source = Get-Content -LiteralPath $vsbtPath -Raw
        $extractPath = Join-Path (Get-DevbinSubscriptsDir) "Devbin\Extract\InstallerStrategy.ps1"
        $extractSource = Get-Content -LiteralPath $extractPath -Raw

        ($source -match 'function Get-VsbtRemoteJson') | Should Be $true
        ($source -match 'Invoke-RestMethod -Uri \$Uri -UseBasicParsing -ErrorAction SilentlyContinue') | Should Be $true
        ($source -match 'Invoke-RestMethod -Uri \$MANIFEST_URL -UseBasicParsing -ErrorAction Stop') | Should Be $false
        ($source -match '\$preferCache = \$OfflineMode -or \(\$cacheReady -and -not \$DownloadOnly\)') | Should Be $true
        ($source -match 'Failed to download VSBT manifest from \$MANIFEST_URL and no cached manifest was found') | Should Be $true
        ($extractSource -match 'if \(Test-DevbinOfflineMode -PackagesDir \$packagesDir\)') | Should Be $true
        ($extractSource -match '\$params\["OfflineMode"\]\s*=\s*\$true') | Should Be $true
    }

    It "SDK の payload は区切り文字が \ でも / でも見つかる" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($vsbtPath, [ref]$null, [ref]$null)
        $functionAst = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Find-VsbtSdkPayload'
        }, $true)) | Select-Object -First 1
        . ([scriptblock]::Create($functionAst.Extent.Text))

        # 22621 は "Installers\"、26100 は "Installers/" 形式で配布されている
        $payloads = @(
            [PSCustomObject]@{ fileName = "Installers\Windows SDK Desktop Libs x64-x86_en-us.msi"; url = "backslash" },
            [PSCustomObject]@{ fileName = "Installers/0123456789abcdef0123456789abcdef.cab"; url = "slash" }
        )

        (Find-VsbtSdkPayload -Payloads $payloads -FileName "Windows SDK Desktop Libs x64-x86_en-us.msi").url | Should Be "backslash"
        (Find-VsbtSdkPayload -Payloads $payloads -FileName "0123456789abcdef0123456789abcdef.cab").url | Should Be "slash"
        (Find-VsbtSdkPayload -Payloads $payloads -FileName "missing.msi") | Should BeNullOrEmpty
    }

    It "SDK の MSI を 1 つも取得できないときは処理を中断する" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $source = Get-Content -LiteralPath $vsbtPath -Raw

        ($source -match 'if \(\$foundMsiCount -eq 0\)\s*\{\s*throw') | Should Be $true
        ($source -match '\$_\.fileName -eq "Installers\\') | Should Be $false
    }

    It "単独実行では従来どおり Devbin を Force インポートする" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $source = Get-Content -LiteralPath $vsbtPath -Raw

        ($source -match '\[Parameter\(DontShow\s*=\s*\$true\)\]\s*\[switch\]\$SkipDevbinModuleImport') | Should Be $true
        ($source -match 'if\s*\(\$SkipDevbinModuleImport\)') | Should Be $true
        ($source -match 'Import-Module\s+\(Join-Path\s+\$ScriptDir\s+"Devbin"\)\s+-Force') | Should Be $true
        ($source -match 'StringComparison\]::OrdinalIgnoreCase') | Should Be $true
    }
}

Describe "取得処理の一本化" {

    $subscriptsDir = Get-DevbinSubscriptsDir

    It "Get-Packages.ps1 は取得処理を自前で持たない" {
        $filePath = Join-Path $subscriptsDir "Get-Packages.ps1"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($filePath, [ref]$null, [ref]$null)
        $functions = @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))

        $functions.Count | Should Be 0
    }

    It "Get-Packages.ps1 は OFFLINE があっても明示取得する" {
        $source = Get-Content (Join-Path $subscriptsDir "Get-Packages.ps1") -Raw
        $source | Should Match 'AllowOfflineAcquisition'
        $source | Should Not Match 'packages\\OFFLINE があるため、パッケージの取得はしません'
    }

    It "導入中の自動取得も Invoke-PackageAcquisition を通る" {
        $installDir = Join-Path $subscriptsDir "Devbin\Install"
        $source = ((Get-ChildItem $installDir -Filter "*.ps1" | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n")

        ($source -match "Invoke-PackageAcquisition") | Should Be $true
        # 案内メッセージ出力以外のパッケージ取得処理が自動実行されていないことを確認します。
        ($source -match 'getPackagesScript') | Should Be $false
    }

    It "npm の実装は子モジュールに分かれている" {
        $npmDir = Join-Path $subscriptsDir "Devbin\Packages\Npm"
        $files = Get-ChildItem $npmDir -Filter "*.ps1" | ForEach-Object { $_.Name } | Join-SortedText

        $files | Should Be "NpmCacheBuild.ps1,NpmCacheLayout.ps1,NpmCacheVerify.ps1,NpmGlobalPackages.ps1"
        (Test-Path (Join-Path $subscriptsDir "Setup-NpmCache.psm1")) | Should Be $false
    }
}

Describe "VSBT 環境スクリプトのテンプレート" {

    $templateDir = Join-Path (Get-DevbinSubscriptsDir) "config\templates"

    foreach ($templateName in @("vsbt-env.cmd.template", "vsbt-env.ps1.template")) {
        $templatePath = Join-Path $templateDir $templateName

        It "$templateName が存在する" {
            (Test-Path $templatePath -PathType Leaf) | Should Be $true
        }
    }

    It "Setup-VSBT.ps1 に長いヒアドキュメントが残っていない" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $source = Get-Content $vsbtPath -Raw

        ($source -match '\$cmdContent = @"') | Should Be $false
        ($source -match '\$ps1Content = @"') | Should Be $false
        ($source -match 'Expand-VsbtTemplate') | Should Be $true
    }

    It "テンプレートを展開すると値が差し込まれ、プレースホルダーが残らない" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($vsbtPath, [ref]$null, [ref]$null)
        $functionAst = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Expand-VsbtTemplate'
        }, $true)) | Select-Object -First 1

        $definition = $functionAst.Extent.Text.Replace('$PSScriptRoot', "'" + (Get-DevbinSubscriptsDir) + "'")
        . ([scriptblock]::Create($definition))

        $HostArch = "x64"
        $content = Expand-VsbtTemplate `
            -TemplateName "vsbt-env.cmd.template" `
            -TargetArch "arm64" `
            -MsvcVersion "14.44.35207" `
            -MsvcMajorMinor "14.44" `
            -SdkVersion "10.0.26100.0"

        ($content -match '\{\{') | Should Be $false
        ($content -match 'set "TARGET_ARCH=arm64"') | Should Be $true
        ($content -match 'set "TARGET_SDK_VERSION=10\.0\.26100\.0"') | Should Be $true
    }

    It "取得したファイルの内容を、1 バイトずつではなく配列のまま返す" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($vsbtPath, [ref]$null, [ref]$null)
        foreach ($name in @("Get-FileHash256", "Invoke-Download")) {
            $functionAst = @($ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
            }, $true)) | Select-Object -First 1
            . ([scriptblock]::Create($functionAst.Extent.Text))
        }

        $dir = New-TestDirectory
        try {
            $DownloadsPath = Join-Path $dir "cache"
            $TempExtractPath = Join-Path $dir "temp"
            New-Item -ItemType Directory -Path $DownloadsPath, $TempExtractPath -Force | Out-Null
            $source = Join-Path $dir "source.bin"
            $bytes = [byte[]](1..100)
            [System.IO.File]::WriteAllBytes($source, $bytes)
            $arguments = @{ Url = "file:///" + $source.Replace('\', '/').TrimStart('/'); Sha256 = (Get-FileHash256 -Data $bytes); FileName = "a.bin" }

            $cachePath = Join-Path $DownloadsPath "a.bin"

            foreach ($cached in @($false, $true)) {
                if (-not $cached) { Remove-Item -LiteralPath $cachePath -ErrorAction SilentlyContinue }
                @(Invoke-Download @arguments | ForEach-Object { 1 }).Count | Should Be 1

                if (-not $cached) { Remove-Item -LiteralPath $cachePath }
                $data = Invoke-Download @arguments
                ($data -is [byte[]]) | Should Be $true
                [Convert]::ToBase64String($data) | Should Be ([Convert]::ToBase64String($bytes))
            }
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "vsbt-env.cmd.template に、英数字と記号以外の文字がない" {
        # コマンド プロンプトは .cmd を現在のコード ページで読みます。UTF-8 の日本語があると、コメントの一部がコマンドとして実行されます。
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path $templateDir "vsbt-env.cmd.template"))
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should Be 0
    }

    It "生成する .cmd の改行を CRLF にそろえ、末尾を改行で終える" {
        $vsbtPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($vsbtPath, [ref]$null, [ref]$null)
        $functionAst = @($ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'ConvertTo-CrLfText'
        }, $true)) | Select-Object -First 1
        . ([scriptblock]::Create($functionAst.Extent.Text))

        $result = ConvertTo-CrLfText -Text ("a`nb`r`nc")
        $result | Should Be ("a`r`nb`r`nc`r`n")
        ($result -match '(?<!\r)\n') | Should Be $false

        # 書き出し処理が変換関数を通していること
        $source = Get-Content $vsbtPath -Raw
        ($source -match '(?s)\$cmdContent = ConvertTo-CrLfText.*?WriteAllText\(\$cmdPath') | Should Be $true
    }
}

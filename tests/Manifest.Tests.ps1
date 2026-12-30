# Manifest.Tests.ps1
# マニフェストの入出力およびコンポーネント状態判定の回帰テスト

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Write-Manifest" {

    It "保存に成功すると true を返し、読み戻せる" {
        $installDir = New-TestDirectory
        try {
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "2.0.0") }
            (Write-Manifest -InstallDir $installDir -Manifest $manifest) | Should Be $true

            $reloaded = Read-Manifest -InstallDir $installDir
            $reloaded.components.app.version | Should Be "2.0.0"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "既存ファイルを置換できない場合は false を返して旧内容を保持する" {
        $root = New-TestDirectory
        $lockedFile = $null
        try {
            $old = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "1.0.0") }
            (Write-Manifest -InstallDir $root -Manifest $old) | Should Be $true
            $path = Get-ManifestPath -InstallDir $root
            $lockedFile = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            $new = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "2.0.0") }
            (Write-Manifest -InstallDir $root -Manifest $new) | Should Be $false
            (Read-Manifest -InstallDir $root).components.app.version | Should Be "1.0.0"
            (Test-Path "$path.tmp") | Should Be $false
            $lockedFile.Dispose()
            $lockedFile = $null
            (Write-Manifest -InstallDir $root -Manifest $new) | Should Be $true
            (Read-Manifest -InstallDir $root).components.app.version | Should Be "2.0.0"
        } finally {
            if ($lockedFile) { $lockedFile.Dispose() }
            Remove-TestDirectory -Path $root
        }
    }

    It "保存に失敗すると false を返す" {
        $root = New-TestDirectory
        try {
            $installDir = Join-Path $root "no\such\place"
            (Write-Manifest -InstallDir $installDir -Manifest (New-TestManifest)) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "一時ファイルを残さない" {
        $installDir = New-TestDirectory
        try {
            Write-Manifest -InstallDir $installDir -Manifest (New-TestManifest) | Out-Null
            $manifestPath = Get-ManifestPath -InstallDir $installDir
            (Test-Path "$manifestPath.tmp") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "Get-ComponentStatus" {

    It "マニフェストにあり、検出ファイルも揃っていれば Installed" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe") -Force | Out-Null
            $package = New-TestPackage -ShortName "app" -Version "1.0.0" -DetectFiles @("app.exe")
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "1.0.0") }

            Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir |
                Should Be "Installed"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "定義の版が新しければ Updateable" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe") -Force | Out-Null
            $package = New-TestPackage -ShortName "app" -Version "2.0.0" -DetectFiles @("app.exe")
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "1.0.0") }

            Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir |
                Should Be "Updateable"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "SelfUpdating のパッケージは定義の版が新しくても Installed" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe") -Force | Out-Null
            $package = New-TestPackage -ShortName "app" -Version "2.0.0" -DetectFiles @("app.exe") -Extra @{ SelfUpdating = $true }
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "1.0.0") }

            Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir |
                Should Be "Installed"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "マニフェストにあるのに検出ファイルが無ければ Broken" {
        $installDir = New-TestDirectory
        try {
            $package = New-TestPackage -ShortName "app" -Version "1.0.0" -DetectFiles @("app.exe")
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "1.0.0") }

            Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir |
                Should Be "Broken"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "マニフェストに無いのに検出ファイルがあれば Legacy" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe") -Force | Out-Null
            $package = New-TestPackage -ShortName "app" -Version "1.0.0" -DetectFiles @("app.exe")

            Get-ComponentStatus -Manifest (New-TestManifest) -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir |
                Should Be "Legacy"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "どちらも無ければ NotInstalled" {
        $installDir = New-TestDirectory
        try {
            $package = New-TestPackage -ShortName "app" -Version "1.0.0" -DetectFiles @("app.exe")

            Get-ComponentStatus -Manifest (New-TestManifest) -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir |
                Should Be "NotInstalled"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "Compare-PackageVersion" {

    It "左が新しければ 1 を返す" {
        Compare-PackageVersion -LeftVersion "2.0.0" -RightVersion "1.9.9" | Should Be 1
    }

    It "同じなら 0 を返す" {
        Compare-PackageVersion -LeftVersion "1.0.0" -RightVersion "1.0.0" | Should Be 0
    }

    It "左が古ければ -1 を返す" {
        Compare-PackageVersion -LeftVersion "1.0.0" -RightVersion "1.0.1" | Should Be -1
    }

    It "英字の後に数字が続く区切りは、英字が同じなら数字の大小で比べる" {
        Compare-PackageVersion -LeftVersion "14.0.0.r1000.g38da246f8-1" -RightVersion "14.0.0.r777.g38da246f8-2" | Should Be 1
        Compare-PackageVersion -LeftVersion "14.0.0.r777.g38da246f8-2" -RightVersion "14.0.0.r1000.g38da246f8-1" | Should Be -1
        Compare-PackageVersion -LeftVersion "14.0.0.r777.g38da246f8-2" -RightVersion "14.0.0.r777.g38da246f8-2" | Should Be 0
    }

    It "英字が異なる区切りは、文字列として比べる" {
        Compare-PackageVersion -LeftVersion "1.0.rc1" -RightVersion "1.0.beta10" | Should Be 1
    }

    It "数字の桁数が多い区切りでもエラーにしない" {
        Compare-PackageVersion -LeftVersion "1.g99999999999999999999999" -RightVersion "1.g99999999999999999999999" | Should Be 0
    }
}

Describe "パッケージ定義の版の形" {

    # 定義で使ったことのある版の形と、その形の版の、実際の更新の前と後です。
    $updates = [ordered]@{
        "N.N"                 = @("3.9", "3.11")
        "N.N.N"               = @("0.1.8", "0.1.10")
        "N.N.N.N"             = @("2.56.0.4", "2.56.1.2")
        "N.N-N"               = @("1.19-1", "1.19.1-1")
        "N.N.N-N"             = @("15.2.0-14", "16.1.0-2")
        "N.N.NA"              = @("0.3.23a", "0.3.24a")
        "N.N.N.AN.ANANAN-N"   = @("14.0.0.r777.g38da246f8-2", "14.0.0.r1000.g38da246f8-1")
    }

    It "使ったことのある形はすべて、新しい版への更新と判定し、同じ版は更新としない" {
        foreach ($shape in $updates.Keys) {
            $old, $new = $updates[$shape]
            "$shape $(Compare-PackageVersion -LeftVersion $new -RightVersion $old)" | Should Be "$shape 1"
            "$shape $(Compare-PackageVersion -LeftVersion $old -RightVersion $new)" | Should Be "$shape -1"
            "$shape $(Compare-PackageVersion -LeftVersion $new -RightVersion $new)" | Should Be "$shape 0"
        }
    }

    It "いまの定義に、確かめていない形の版がない" {
        $definitions = (Import-PowerShellDataFile (Join-Path (Get-DevbinSubscriptsDir) "config\packages.psd1")).Packages
        $unknown = @(foreach ($package in $definitions) {
            $version = if ($package.Version) { $package.Version } else { $package.DownloadVersion }
            $shape = ($version -replace '[A-Za-z]+', 'A') -replace '\d+', 'N'
            if ($updates.Keys -notcontains $shape) { "$($package.ShortName) $version" }
        })
        ($unknown -join ",") | Should Be ""
    }

    It "数字の後に英字が続く区切りは、数字で比べ、数字が同じなら英字のある版を新しいとする" {
        Compare-PackageVersion -LeftVersion "0.3.27" -RightVersion "0.3.25a" | Should Be 1
        Compare-PackageVersion -LeftVersion "0.3.25a" -RightVersion "0.3.27" | Should Be -1
        Compare-PackageVersion -LeftVersion "0.3.27a" -RightVersion "0.3.27" | Should Be 1
        Compare-PackageVersion -LeftVersion "0.3.27" -RightVersion "0.3.27a" | Should Be -1
        Compare-PackageVersion -LeftVersion "0.3.27b" -RightVersion "0.3.27a" | Should Be 1
        Compare-PackageVersion -LeftVersion "0.3.100a" -RightVersion "0.3.27b" | Should Be 1
        Compare-PackageVersion -LeftVersion "0.3.27a" -RightVersion "0.3.27a" | Should Be 0
    }
}

Describe "版と改訂番号による更新の判定" {

    # 表示する部品と、メニューに表示しない依存部品の両方の判定を返します。
    # Revision と InstalledRevision に $null を指定すると、定義または導入の記録に番号がない状態にします。
    function Get-TestRevisionStatus {
        param($Version, $Revision, $InstalledVersion, $InstalledRevision, [hashtable]$Extra = @{})

        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "app.exe") | Out-Null
            $entry = New-TestManifestEntry -Version $InstalledVersion
            if ($null -ne $InstalledRevision) { $entry.revision = $InstalledRevision }
            $manifest = New-TestManifest -Components @{ app = $entry }
            $statuses = foreach ($hidden in @($false, $true)) {
                $package = New-TestPackage -ShortName "app" -Version $Version -DetectFiles @("app.exe") -Extra (@{ Hidden = $hidden } + $Extra)
                if ($null -ne $Revision) { $package.Revision = $Revision }
                Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir
            }
            return ($statuses -join ",")
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "定義の版が新しければ、改訂番号を比べずに更新あり" {
        Get-TestRevisionStatus -Version "2.0.0" -Revision $null -InstalledVersion "1.0.0" -InstalledRevision 3 | Should Be "Updateable,Updateable"
        Get-TestRevisionStatus -Version "2.0.0" -Revision 1 -InstalledVersion "1.0.0" -InstalledRevision 1 | Should Be "Updateable,Updateable"
    }

    It "版が同じで、定義の改訂番号が大きければ更新あり" {
        Get-TestRevisionStatus -Version "1.0.0" -Revision 2 -InstalledVersion "1.0.0" -InstalledRevision 1 | Should Be "Updateable,Updateable"
        # 文字列として比べると、10 は 9 より小さくなります。
        Get-TestRevisionStatus -Version "1.0.0" -Revision 10 -InstalledVersion "1.0.0" -InstalledRevision 9 | Should Be "Updateable,Updateable"
    }

    It "版が同じで、定義の改訂番号が同じか小さければ更新なし" {
        Get-TestRevisionStatus -Version "1.0.0" -Revision 2 -InstalledVersion "1.0.0" -InstalledRevision 2 | Should Be "Installed,Installed"
        Get-TestRevisionStatus -Version "1.0.0" -Revision 1 -InstalledVersion "1.0.0" -InstalledRevision 2 | Should Be "Installed,Installed"
        Get-TestRevisionStatus -Version "1.0.0" -Revision $null -InstalledVersion "1.0.0" -InstalledRevision 1 | Should Be "Installed,Installed"
    }

    It "定義の版が古いか、版を比べられなければ、改訂番号が大きくても更新なし" {
        Get-TestRevisionStatus -Version "1.0.0" -Revision 5 -InstalledVersion "2.0.0" -InstalledRevision 1 | Should Be "Installed,Installed"
        Get-TestRevisionStatus -Version "1.0.0" -Revision 5 -InstalledVersion "nightly" -InstalledRevision 1 | Should Be "Installed,Installed"
        Get-TestRevisionStatus -Version "1.0.0" -Revision 5 -InstalledVersion "" -InstalledRevision 1 | Should Be "Installed,Installed"
        Get-TestRevisionStatus -Version "" -Revision 5 -InstalledVersion "" -InstalledRevision 1 | Should Be "Installed,Installed"
    }

    It "導入の記録か定義に改訂番号がなければ 0 とみなす" {
        Get-TestRevisionStatus -Version "1.0.0" -Revision 1 -InstalledVersion "1.0.0" -InstalledRevision $null | Should Be "Updateable,Updateable"
        Get-TestRevisionStatus -Version "1.0.0" -Revision 0 -InstalledVersion "1.0.0" -InstalledRevision $null | Should Be "Installed,Installed"
        Get-TestRevisionStatus -Version "1.0.0" -Revision $null -InstalledVersion "1.0.0" -InstalledRevision $null | Should Be "Installed,Installed"
    }

    It "SelfUpdating の部品は、改訂番号が大きくても更新なし" {
        Get-TestRevisionStatus -Version "1.0.0" -Revision 2 -InstalledVersion "1.0.0" -InstalledRevision 1 -Extra @{ SelfUpdating = $true } | Should Be "Installed,Installed"
    }

    It "npm の部品は、版を実物と、改訂番号を導入の記録と比べる" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $installDir "node_modules\demo") -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $installDir "node_modules\demo\package.json") -Value '{"name":"demo","version":"1.0.0"}'
            $getStatus = {
                param($Version, $Revision, $InstalledRevision)
                $package = New-TestPackage -ShortName "demo" -Version $Version -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "demo"; Revision = $Revision }
                # 記録の版は実物と違う値にし、比較に使わないことを確かめます。
                $entry = New-TestManifestEntry -Version "9.9.9"
                $entry.revision = $InstalledRevision
                Get-ComponentStatus -Manifest (New-TestManifest -Components @{ demo = $entry }) -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir
            }
            & $getStatus "1.0.0" 2 1 | Should Be "Updateable"
            & $getStatus "1.0.0" 2 2 | Should Be "Installed"
            & $getStatus "0.9.0" 2 1 | Should Be "Installed"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "改訂番号を保存して読み戻し、番号のない以前の記録と、読めない値は 0 として読む" {
        $installDir = New-TestDirectory
        try {
            $manifest = New-TestManifest
            Add-ComponentToManifest -Manifest $manifest -ShortName "app" -Version "1.0.0" -Revision 3 -ArchiveFile "(test)" -Files @("app.exe") -PathDirs @()
            Write-Manifest -InstallDir $installDir -Manifest $manifest | Should Be $true
            (Read-Manifest -InstallDir $installDir).components.app.revision | Should Be 3

            $json = '{"version":1,"components":{"old":{"installedAt":"2026-12-27T00:00:00Z","version":"1.0.0","archiveFile":"old.zip","files":["old.exe"],"pathDirs":[],"envVars":{}},"bad":{"version":"1.0.0","revision":"x","archiveFile":"bad.zip","files":["bad.exe"],"pathDirs":[],"envVars":{}}}}'
            [System.IO.File]::WriteAllText((Get-ManifestPath -InstallDir $installDir), $json)
            $components = (Read-Manifest -InstallDir $installDir).components
            $components.old.revision | Should Be 0
            ($components.old.files -join ",") | Should Be "old.exe"
            $components.bad.revision | Should Be 0
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "配布物の中から版を読み取る部品の更新の判定" {

    It "定義の版の配布物が packages になければ DownloadVersion を使い、古い版の配布物を使わない" {
        $root = New-TestDirectory
        try {
            $pkg = New-TestPackage -ShortName "pstools" -Version "" -DetectFiles @("pstools\PsExec.exe") -Extra @{
                DownloadVersion = "2.56"; ArchivePattern = "^PSTools-.*\.zip$"
                DownloadUrl = "https://example.invalid/PSTools.zip"; DownloadFileName = "PSTools-2.56.zip"
                VersionSource = @{ Type = "ZipEntry"; Path = "psversion.txt"; Pattern = "\d+(?:\.\d+)+" }
            }
            $newArchive = {
                param($FileName, $Version)
                Set-Content -LiteralPath (Join-Path $root "psversion.txt") -Value "PsTools v$Version"
                Compress-Archive -Path (Join-Path $root "psversion.txt") -DestinationPath (Join-Path $root $FileName)
            }
            $isUpdateable = {
                param($InstalledVersion)
                $manifest = New-TestManifest -Components @{ pstools = (New-TestManifestEntry -Version $InstalledVersion) }
                & (Get-Module Devbin) { param($m, $p, $d) Test-ComponentUpdateable -Manifest $m -PackageConfig $p -PackagesDir $d } $manifest $pkg $root
            }

            & $isUpdateable "2.52" | Should Be $true
            & $isUpdateable "2.56" | Should Be $false
            & $newArchive "PSTools-2.52.zip" "2.52"
            & $isUpdateable "2.52" | Should Be $true

            # 定義の版の配布物があれば、中の版を使います。
            & $newArchive "PSTools-2.56.zip" "2.55"
            & $isUpdateable "2.55" | Should Be $false
        } finally {
            Remove-TestDirectory -Path $root
        }
    }
}

Describe "Get-DirectorySnapshot" {

    It "相対パスの集合を返し、マニフェストと、リンクの先のファイルは含めない" {
        $root = New-TestDirectory
        try {
            $installDir = Join-Path $root "bin"
            foreach ($name in @("bin\a.exe", "bin\sub\b.dll", "bin\.devbin-manifest.json", "project\user.js")) {
                New-Item -ItemType File -Path (Join-Path $root $name) -Force | Out-Null
            }
            New-TestDirectoryLink -Path (Join-Path $installDir "node_modules\project") -Target (Join-Path $root "project")

            $snapshot = Get-DirectorySnapshot -InstallDir $installDir
            ($snapshot.Keys | ForEach-Object { $_ -replace '/', '\' } | Join-SortedText) | Should Be "a.exe,sub\b.dll"

            # 導入先の書き方が違っても、同じ相対パスになります。
            foreach ($path in @("$installDir\", "$installDir/", (Join-Path $root "bin\sub\..\..\bin"))) {
                $other = Get-DirectorySnapshot -InstallDir $path
                ($other.Keys | Join-SortedText) | Should Be ($snapshot.Keys | Join-SortedText)
            }
        } finally {
            Remove-TestDirectory -Path $root
        }
    }
}

Describe "廃止した部品の名前とパス" {

    $packages = @((New-TestPackage -ShortName "keep"))
    $manifest = New-TestManifest -Components @{
        "keep"  = (New-TestManifestEntry -Files @("keep.exe"))
        "old-b" = (New-TestManifestEntry -Files @("tools", "sub/b.dll", ""))
        "old-a" = (New-TestManifestEntry -Files @("A.dll"))
    }

    It "導入の記録にあり、定義にない部品の名前だけを返す" {
        (@(Get-RetiredComponentNames -Manifest $manifest -Packages $packages) -join ",") | Should Be "old-a,old-b"
        @(Get-RetiredComponentNames -Manifest (New-TestManifest) -Packages $packages).Count | Should Be 0
    }

    It "廃止した部品が記録したパスだけを返す" {
        $paths = Get-RetiredComponentPaths -Manifest $manifest -Packages $packages
        ($paths.Keys | Join-SortedText) | Should Be "a.dll,sub\b.dll,tools"
    }

    It "パスの一致と、記録したディレクトリの配下を判定する" {
        $paths = Get-RetiredComponentPaths -Manifest $manifest -Packages $packages
        Test-ComponentPathCovered -Path "a.DLL" -PathSet $paths | Should Be $true
        Test-ComponentPathCovered -Path "sub\b.dll" -PathSet $paths | Should Be $true
        Test-ComponentPathCovered -Path "tools\bin\x.exe" -PathSet $paths | Should Be $true
        Test-ComponentPathCovered -Path "tools2\x.exe" -PathSet $paths | Should Be $false
        Test-ComponentPathCovered -Path "keep.exe" -PathSet $paths | Should Be $false
        Test-ComponentPathCovered -Path "tools" -PathSet $paths -InsideOnly | Should Be $false
        Test-ComponentPathCovered -Path "tools\x.exe" -PathSet $paths -InsideOnly | Should Be $true
    }
}

Describe "Get-ComponentStatus の廃止した部品の扱い" {

    function Get-TestStatus {
        param([hashtable]$Components, [string]$DetectFile, [string]$ExistingFile)

        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir $ExistingFile) -Force | Out-Null
            $package = New-TestPackage -ShortName "app" -DetectFiles @($DetectFile)
            $manifest = New-TestManifest -Components $Components
            $retiredPaths = Get-RetiredComponentPaths -Manifest $manifest -Packages @($package)
            return Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir -RetiredPaths $retiredPaths
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "廃止した部品だけが持つファイルは、ないものとして判定する" {
        Get-TestStatus -DetectFile "app.dll" -ExistingFile "app.dll" -Components @{
            old = (New-TestManifestEntry -Files @("app.dll"))
        } | Should Be "NotInstalled"
    }

    It "自身も記録しているファイルは、廃止した部品の記録にもあっても残るものとして判定する" {
        Get-TestStatus -DetectFile "app.dll" -ExistingFile "app.dll" -Components @{
            old = (New-TestManifestEntry -Files @("app.dll"))
            app = (New-TestManifestEntry -Files @("app.dll"))
        } | Should Be "Installed"
    }

    It "導入済みでも、自身の記録にないファイルは廃止した部品とともになくなるものとして判定する" {
        Get-TestStatus -DetectFile "app.dll" -ExistingFile "app.dll" -Components @{
            old = (New-TestManifestEntry -Files @("app.dll"))
            app = (New-TestManifestEntry -Files @())
        } | Should Be "Broken"
    }

    It "廃止した部品のディレクトリの配下にあるファイルは、ないものとして判定する" {
        Get-TestStatus -DetectFile "runtime\Scripts\app.exe" -ExistingFile "runtime\Scripts\app.exe" -Components @{
            old = (New-TestManifestEntry -Files @("runtime"))
            app = (New-TestManifestEntry -Files @("runtime\Scripts\app.exe"))
        } | Should Be "Broken"
    }

    It "npm の部品も、廃止した部品だけが記録しているパッケージは、ないものとして判定する" {
        $global:DevbinTestInstallDir = New-TestDirectory
        try {
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                Mock Get-NpmGlobalPackageVersion { return "1.0.0" }
                $package = New-TestPackage -ShortName "app" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "@scope/app" }
                $manifest = New-TestManifest -Components @{ old = (New-TestManifestEntry -Files @("node_modules\@scope\app")) }
                $arguments = @{ Manifest = $manifest; InstallDir = $global:DevbinTestInstallDir; PackageConfig = $package }

                Get-ComponentStatus @arguments -RetiredPaths (Get-RetiredComponentPaths -Manifest $manifest -Packages @($package)) | Should Be "NotInstalled"
                Get-ComponentStatus @arguments | Should Be "Installed"
            }
        } finally {
            Remove-TestDirectory -Path $global:DevbinTestInstallDir
            Remove-Variable -Name DevbinTestInstallDir -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe "配置が変わった部品" {

    function Get-TestLayoutStatus {
        param([string[]]$RecordedFiles, [string[]]$ExistingFiles)

        $installDir = New-TestDirectory
        try {
            foreach ($file in $ExistingFiles) {
                New-Item -ItemType File -Path (Join-Path $installDir $file) -Force | Out-Null
            }
            $package = New-TestPackage -ShortName "app" -DetectFiles @("app\bin\app.exe") -Extra @{ TargetDirectory = "app" }
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Files $RecordedFiles) }
            return Get-ComponentStatus -Manifest $manifest -InstallDir $installDir -PackageConfig $package -PackagesDir $installDir
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "記録したファイルが残り、検出用のファイルが記録に含まれなければ、版が同じでも Updateable" {
        Get-TestLayoutStatus -RecordedFiles @("app.exe", "other.exe") -ExistingFiles @("other.exe") | Should Be "Updateable"
    }

    It "検出用のファイルが記録に含まれる場合は、利用者が消したものとして Broken" {
        Get-TestLayoutStatus -RecordedFiles @("app\bin\app.exe", "app\readme.txt") -ExistingFiles @("app\readme.txt") | Should Be "Broken"
        Get-TestLayoutStatus -RecordedFiles @("app") -ExistingFiles @("app\readme.txt") | Should Be "Broken"
    }

    It "記録したファイルが 1 つも残っていなければ Broken" {
        Get-TestLayoutStatus -RecordedFiles @("app.exe") -ExistingFiles @("unrelated.txt") | Should Be "Broken"
    }
}

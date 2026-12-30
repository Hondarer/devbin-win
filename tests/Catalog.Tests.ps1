# Catalog.Tests.ps1
# packages.psd1 の読み込みおよび整合性検証の回帰テスト

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "packages.psd1" {

    $configPath = Join-Path (Get-DevbinSubscriptsDir) "config\packages.psd1"
    $catalog = Import-PackageCatalog -Path $configPath
    $packages = @($catalog.Packages)
    $shortNames = @($packages | ForEach-Object { $_.ShortName })

    It "整合性検査を通って読み込める" {
        $catalog.Success | Should Be $true
        ($catalog.Errors -join ", ") | Should Be ""
        $packages.Count | Should BeGreaterThan 0
    }

    It "DownloadUrl を持つ道具のうち、Sha256 がないのは PsTools だけである" {
        $withoutSha256 = @($packages | Where-Object { $_.DownloadUrl -and -not $_.ContainsKey("Sha256") } | ForEach-Object { $_.ShortName })
        ($withoutSha256 -join ", ") | Should Be "pstools"
        $exempt = @($packages | Where-Object { $_.ContainsKey("Sha256Exempt") } | ForEach-Object { $_.ShortName })
        ($exempt -join ", ") | Should Be "pstools"
    }

    It "必須プロパティがすべてのパッケージに揃っている" {
        $required = @("Name", "ShortName", "Version", "ArchivePattern", "ExtractStrategy", "DependsOn", "PathDirs", "EnvVars", "DetectFiles")
        $missing = @()
        foreach ($package in $packages) {
            foreach ($key in $required) {
                if (-not $package.ContainsKey($key)) {
                    $missing += "$($package.ShortName): $key"
                }
            }
        }
        ($missing -join ", ") | Should Be ""
    }

    It "ShortName が重複しない" {
        $duplicates = @($shortNames | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
        ($duplicates -join ", ") | Should Be ""
    }

    It "DependsOn が未定義のパッケージを指さない" {
        $unknown = @()
        foreach ($package in $packages) {
            foreach ($dependency in @($package.DependsOn)) {
                if ($shortNames -notcontains $dependency) {
                    $unknown += "$($package.ShortName) -> $dependency"
                }
            }
        }
        ($unknown -join ", ") | Should Be ""
    }

    It "循環依存がない" {
        $result = Resolve-DependencyOrder -ShortNames $shortNames -Packages $packages
        ($result.Errors -join ", ") | Should Be ""
        $result.Success | Should Be $true
    }

    It "宣言順のすべてのパッケージが導入順に現れる" {
        $result = Resolve-DependencyOrder -ShortNames $shortNames -Packages $packages
        @($result.Order).Count | Should Be $packages.Count
    }

    It "テレメトリの無効化値をリテラル環境変数として設定する" {
        foreach ($entry in @(
            @{ ShortName = "pwsh"; Key = "POWERSHELL_TELEMETRY_OPTOUT"; Value = "1" },
            @{ ShortName = "dotnet10sdk"; Key = "DOTNET_CLI_TELEMETRY_OPTOUT"; Value = "1" },
            @{ ShortName = "gh"; Key = "GH_TELEMETRY"; Value = "false" },
            @{ ShortName = "glab"; Key = "GLAB_SEND_TELEMETRY"; Value = "false" }
        )) {
            $package = $packages | Where-Object { $_.ShortName -eq $entry.ShortName }
            $values = Get-ComponentEnvVarValues -InstallDir $TestDrive -PackageConfig $package
            $values[$entry.Key] | Should Be $entry.Value
        }
    }

    It "git は初回導入で既定選択する" {
        $git = $packages | Where-Object { $_.ShortName -eq "git" }
        $git.DefaultChecked | Should Be $true
        $git.DisableIfCommand | Should Be "git"
    }

    It "git と vscode は Git のグローバル設定スクリプトを後処理に持つ" {
        $scriptPath = Join-Path (Get-DevbinSubscriptsDir) "Update-Git-Config.ps1"
        Test-Path $scriptPath -PathType Leaf | Should Be $true

        foreach ($shortName in @("git", "vscode")) {
            $package = $packages | Where-Object { $_.ShortName -eq $shortName }
            $paths = @($package.PostInstallScripts | ForEach-Object { $_.Path })
            ($paths -contains "Update-Git-Config.ps1") | Should Be $true
        }
    }

    It "copilot と agy は DisableIfCommand で外部検出する" {
        $copilot = $packages | Where-Object { $_.ShortName -eq "copilot" }
        $agy = $packages | Where-Object { $_.ShortName -eq "agy" }

        $copilot.DisableIfCommand | Should Be "copilot"
        $agy.DisableIfCommand | Should Be "agy"
    }

    It "claude は公式の claude install で HOME 配下へ導入し、自己更新に任せる" {
        $claude = $packages | Where-Object { $_.ShortName -eq "claude" }
        $claude.Name | Should Be "Claude Code CLI"
        $claude.ExtractStrategy | Should Be "NativeInstaller"
        $claude.InstallRoot | Should Be "Home"
        ($claude.InstallArguments -join ",") | Should Be "install,<Version>"
        $claude.MenuGroup | Should Be "Git ホスティング・AI"
        ($claude.PathDirs -join ",") | Should Be ".local\bin"
        ($claude.DetectFiles -join ",") | Should Be ".local\bin\claude.exe"
        ($claude.CleanupPatterns -join ",") | Should Be ".local\share\claude\versions\*"
        $claude.DisableIfCommand | Should Be "claude"
        $claude.SelfUpdating | Should Be $true
        $claude.DefaultChecked | Should Be $false
        $claude.EnvVars.Count | Should Be 0
        ($claude.DownloadFileName -match $claude.ArchivePattern) | Should Be $true
        ("claude-2.1.353-win32-arm64.exe" -match $claude.ArchivePattern) | Should Be $false
    }

    It "kiro-cli は公式と同じく MSI で %LOCALAPPDATA%\Kiro-Cli へインストールし、自己更新に任せる" {
        $kiro = $packages | Where-Object { $_.ShortName -eq "kiro-cli" }
        $kiro.Name | Should Be "Kiro CLI"
        $kiro.ExtractStrategy | Should Be "MsiInstall"
        $kiro.InstallRoot | Should Be "LocalAppData"
        $kiro.MsiUpgradeCode | Should Be "{A1B2C3D4-E5F6-7890-ABCD-EF1234567890}"
        $kiro.MsiProductName | Should Be "Kiro CLI"
        $kiro.MenuGroup | Should Be "Git ホスティング・AI"
        ($kiro.PathDirs -join ",") | Should Be "Kiro-Cli"
        ($kiro.DetectFiles -join ",") | Should Be "Kiro-Cli\kiro-cli.exe"
        $kiro.DisableIfCommand | Should Be "kiro-cli"
        $kiro.SelfUpdating | Should Be $true
        $kiro.DefaultChecked | Should Be $false
        ($kiro.DependsOn -join ",") | Should Be "vc-runtime"
        $kiro.EnvVars.Count | Should Be 0
        ($kiro.DownloadFileName -match $kiro.ArchivePattern) | Should Be $true
        (Get-PackageDownloadFileName -Package $kiro) | Should Be $kiro.DownloadFileName
        ("kiro-cli-3.13.0-x86_64-pc-windows-msvc-system.msi" -match $kiro.ArchivePattern) | Should Be $false
        $kiro.DownloadUrl | Should Be "https://prod.download.cli.kiro.dev/stable/3.13.0/kiro-cli-x86_64-pc-windows-msvc.msi"
        $kiro.DownloadUrl.Contains("/$($kiro.Version)/") | Should Be $true
    }

    It "vc-runtime は VC_redist から取り出した DLL を bin へ置き、System32 に DLL があれば External とする" {
        $vc = $packages | Where-Object { $_.ShortName -eq "vc-runtime" }
        $vc.Name | Should Be "Visual C++ Runtime"
        $vc.ExtractStrategy | Should Be "BurnMsiExtract"
        ($vc.BurnPackages -join ",") | Should Be "vcRuntimeMinimum_x64"
        $vc.ExtractPath | Should Be "System64"
        ("vcruntime140.dll" -match $vc.FilePattern) | Should Be $true
        ("vc_runtimeMinimum_x64.msi" -match $vc.FilePattern) | Should Be $false
        $vc.MenuGroup | Should Be "基盤・ランタイム"
        $vc.DefaultChecked | Should Be $false
        @($vc.DependsOn).Count | Should Be 0
        @($vc.PathDirs).Count | Should Be 0
        $vc.EnvVars.Count | Should Be 0
        $required = @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")
        ($vc.DetectFiles -join ",") | Should Be ($required -join ",")
        ($vc.DisableIfSystemFiles -join ",") | Should Be ($required -join ",")
        ($vc.DownloadFileName -match $vc.ArchivePattern) | Should Be $true
        (Get-PackageDownloadFileName -Package $vc) | Should Be $vc.DownloadFileName
        $vc.DownloadFileName.Contains($vc.Version) | Should Be $true
        $vc.DownloadUrl | Should Match '^https://download\.visualstudio\.microsoft\.com/.+/VC_redist\.x64\.exe$'
    }

    It "libclang は共有 Python へ 18.1.1 を導入する" {
        $libclang = $packages | Where-Object { $_.ShortName -eq "libclang" }
        $libclang.ExtractStrategy | Should Be "PipInstall"
        $libclang.PipPackage | Should Be "libclang"
        $libclang.Version | Should Be "18.1.1"
        $libclang.MenuGroup | Should Be "C/C++・ビルド"
        ($libclang.DependsOn -join ",") | Should Be "python"
        ($libclang.DetectFiles -join ",") | Should Be "python3\Lib\site-packages\clang\native\libclang.dll"
        $libclang.DefaultChecked | Should Be $true
    }

    It "go は bin\go へ 1.27.5 を配置し、ツールチェーンの自動取得を止める" {
        $go = $packages | Where-Object { $_.ShortName -eq "go" }
        $go.Name | Should Be "Go"
        $go.ExtractStrategy | Should Be "SubdirectoryToTarget"
        $go.ExtractPath | Should Be ""
        $go.TargetDirectory | Should Be "go"
        $go.Version | Should Be "1.27.5"
        $go.MenuGroup | Should Be "基盤・ランタイム"
        ($go.PathDirs -join ",") | Should Be "go\bin"
        ($go.DetectFiles -join ",") | Should Be "go\bin\go.exe"
        $go.SkipIfCommand | Should Be "go"
        $go.DisableIfCommand | Should Be "go"
        ($go.VersionArgs -join ",") | Should Be "version"
        $go.DefaultChecked | Should Be $true
        @($go.DependsOn).Count | Should Be 0
        ("go1.27.5.windows-amd64.zip" -match $go.ArchivePattern) | Should Be $true
        ("go1.26.windows-amd64.zip" -match $go.ArchivePattern) | Should Be $true
        ("go1.27.5.windows-amd64.msi" -match $go.ArchivePattern) | Should Be $false
        ("go1.27.5.windows-arm64.zip" -match $go.ArchivePattern) | Should Be $false
        ("go1.27.5.windows-386.zip" -match $go.ArchivePattern) | Should Be $false
        ("go1.27.5.linux-amd64.tar.gz" -match $go.ArchivePattern) | Should Be $false
        $go.DownloadUrl | Should Be "https://go.dev/dl/go1.27.5.windows-amd64.zip"

        # GOTOOLCHAIN はパスへ展開せず、値のまま設定します。
        $values = Get-ComponentEnvVarValues -InstallDir $TestDrive -PackageConfig $go
        $values["GOTOOLCHAIN"] | Should Be "local"
        @($values.Keys).Count | Should Be 1
    }

    It "cmake は配布物の全体を bin\cmake へ配置し、cmake\bin を PATH に加える" {
        $cmake = $packages | Where-Object { $_.ShortName -eq "cmake" }
        $cmake.ExtractStrategy | Should Be "SubdirectoryToTarget"
        $cmake.ExtractPath | Should Be ""
        $cmake.TargetDirectory | Should Be "cmake"
        ($cmake.PathDirs -join ",") | Should Be "cmake\bin"
        ($cmake.DetectFiles -join ",") | Should Be "cmake\bin\cmake.exe"
        $cmake.DefaultChecked | Should Be $true
    }

    It "rg は bin 直下へ 16.0.0 の実行ファイルを置く" {
        $rg = $packages | Where-Object { $_.ShortName -eq "rg" }
        $rg.Name | Should Be "ripgrep"
        $rg.ExtractStrategy | Should Be "Subdirectory"
        $rg.ExtractPath | Should Be ""
        $rg.Version | Should Be "16.0.0"
        $rg.MenuGroup | Should Be "品質・計測"
        ("rg.exe" -match $rg.FilePattern) | Should Be $true
        ("_rg.ps1" -match $rg.FilePattern) | Should Be $false
        ("COPYING" -match $rg.FilePattern) | Should Be $false
        ($rg.DetectFiles -join ",") | Should Be "rg.exe"
        $rg.DefaultChecked | Should Be $true
        @($rg.PathDirs).Count | Should Be 0
        @($rg.DependsOn).Count | Should Be 0
        @($rg.EnvVars.Keys).Count | Should Be 0
        ("ripgrep-16.0.0-x86_64-pc-windows-msvc.zip" -match $rg.ArchivePattern) | Should Be $true
        ("ripgrep-16.0.0-x86_64-pc-windows-msvc.zip.sha256" -match $rg.ArchivePattern) | Should Be $false
        ("ripgrep-16.0.0-aarch64-pc-windows-msvc.zip" -match $rg.ArchivePattern) | Should Be $false
        ("ripgrep-16.0.0-i686-pc-windows-msvc.zip" -match $rg.ArchivePattern) | Should Be $false
        ("ripgrep-16.0.0-x86_64-pc-windows-gnu.zip" -match $rg.ArchivePattern) | Should Be $false
        $rg.DownloadUrl | Should Be "https://github.com/BurntSushi/ripgrep/releases/download/16.0.0/ripgrep-16.0.0-x86_64-pc-windows-msvc.zip"
    }

    It "editorconfig-checker は 4 系の配布名から、改名せずに bin 直下へ置く" {
        $ec = $packages | Where-Object { $_.ShortName -eq "editorconfig-checker" }
        $ec.ExtractStrategy | Should Be "Subdirectory"
        $ec.Version | Should Be "4.1.0"
        $ec.ContainsKey("RenameFiles") | Should Be $false
        ("editorconfig-checker.exe" -match $ec.FilePattern) | Should Be $true
        ("LICENSE" -match $ec.FilePattern) | Should Be $false
        ($ec.DetectFiles -join ",") | Should Be "editorconfig-checker.exe"
        (Get-PackageDownloadFileName -Package $ec) | Should Be "editorconfig-checker-windows-amd64-4.1.0.zip"
        ((Get-PackageDownloadFileName -Package $ec) -match $ec.ArchivePattern) | Should Be $true
    }

    It "GCC ランタイム DLL は分割後のパッケージから取得し、make の導入で依存先がすべて揃う" {
        ($shortNames -contains "mingw64-gcc-libs") | Should Be $false
        $expected = [ordered]@{
            "mingw64-libwinpthread" = "libwinpthread-1.dll"
            "mingw64-libgcc"        = "libgcc_s_seh-1.dll"
            "mingw64-libstdcxx"     = "libstdc++-6.dll"
            "mingw64-libgomp"       = "libgomp-1.dll"
            "mingw64-libatomic"     = "libatomic-1.dll"
            "mingw64-libquadmath"   = "libquadmath-0.dll"
        }
        $order = @((Resolve-DependencyOrder -ShortNames @("make") -Packages $packages).Order)
        foreach ($shortName in $expected.Keys) {
            $package = $packages | Where-Object { $_.ShortName -eq $shortName }
            $package.Hidden | Should Be $true
            ($package.DetectFiles -join ",") | Should Be $expected[$shortName]
            $fileName = Get-PackageDownloadFileName -Package $package
            $matched = @($packages | Where-Object { $fileName -match $_.ArchivePattern } | ForEach-Object { $_.ShortName })
            ($matched -join ",") | Should Be $shortName
            ($order -contains $shortName) | Should Be $true
        }
        $versions = @($packages | Where-Object { @("mingw64-libgcc", "mingw64-libstdcxx", "mingw64-libgomp", "mingw64-libatomic", "mingw64-libquadmath") -contains $_.ShortName } | ForEach-Object { $_.Version } | Select-Object -Unique)
        $versions.Count | Should Be 1
    }

    It "iconv は、使う DLL を持つ libiconv と gettext-runtime に依存し、足りない場合は iconv を入れ直さずに導入する" {
        $iconv = $packages | Where-Object { $_.ShortName -eq "iconv" }
        ($iconv.DependsOn -join ",") | Should Be "mingw64-libiconv,mingw64-gettext-runtime"
        $iconv.ContainsKey("Revision") | Should Be $false
        $order = @((Resolve-DependencyOrder -ShortNames @("iconv") -Packages $packages).Order)
        ($order | Join-SortedText) | Should Be "iconv,mingw64-gettext-runtime,mingw64-libiconv"
        $files = @($packages | Where-Object { $iconv.DependsOn -contains $_.ShortName } | ForEach-Object { $_.DetectFiles })
        ($files | Join-SortedText) | Should Be "libiconv-2.dll,libintl-8.dll"

        $installDir = New-TestDirectory
        try {
            $manifest = New-TestManifest
            foreach ($package in @($packages | Where-Object { @("iconv", "mingw64-libiconv") -contains $_.ShortName })) {
                New-Item -ItemType File -Path (Join-Path $installDir $package.DetectFiles[0]) | Out-Null
                $manifest.components[$package.ShortName] = New-TestManifestEntry -Version $package.Version -Files $package.DetectFiles
            }
            $state = New-TestMenuState -Fixture @{ Packages = @($packages | Where-Object { $order -contains $_.ShortName }); InstallDir = $installDir; Manifest = $manifest }
            $global:DevbinTestState = $state
            $plan = InModuleScope Devbin {
                $state = $global:DevbinTestState
                New-ComponentChangePlan -Packages $state.Packages -Items $state.Items -Checked $state.Checked -Reinstall $state.Reinstall `
                    -Statuses $state.Statuses -Manifest $state.Manifest -InstallDir $state.InstallDir -PackagesDir $state.PackagesDir -DisableReasons $state.DisableReasons
            }
            (@($plan.Install | ForEach-Object { $_.ShortName }) -join ",") | Should Be "mingw64-gettext-runtime"
            @($plan.Reinstall).Count | Should Be 0
        } finally {
            Remove-Variable -Name DevbinTestState, DevbinTestFixture -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $installDir
        }
    }

    It "opencppcoverage は、空のフォルダーを導入済みの環境にも作るよう、改訂番号を持つ" {
        $coverage = $packages | Where-Object { $_.ShortName -eq "opencppcoverage" }
        $coverage.Version | Should Be "0.9.9.0"
        $coverage.Revision | Should Be 1
        # 空のフォルダーは、配布物の構成をそのまま写す場合だけ作ります。
        $coverage.ContainsKey("FilePattern") | Should Be $false
    }

    It "nasm は bin 直下へ 3.02 の実行ファイルを置く" {
        $nasm = $packages | Where-Object { $_.ShortName -eq "nasm" }
        $nasm.ExtractStrategy | Should Be "Subdirectory"
        $nasm.Version | Should Be "3.02"
        $nasm.MenuGroup | Should Be "C/C++・ビルド"
        ("nasm.exe" -match $nasm.FilePattern) | Should Be $true
        ("ndisasm.exe" -match $nasm.FilePattern) | Should Be $true
        ("LICENSE" -match $nasm.FilePattern) | Should Be $false
        ($nasm.DetectFiles -join ",") | Should Be "nasm.exe,ndisasm.exe"
        $nasm.DefaultChecked | Should Be $true
        @($nasm.PathDirs).Count | Should Be 0
        ("nasm-3.02-win64.zip" -match $nasm.ArchivePattern) | Should Be $true
        ("nasm-3.02-win32.zip" -match $nasm.ArchivePattern) | Should Be $false
    }

    It "git は usr\bin を PATH に追加せず、既存の PATH から取り除く" {
        $git = $packages | Where-Object { $_.ShortName -eq "git" }
        ($git.PathDirs -join ",") | Should Be "git,git\bin,git\cmd"
        ($git.RemovePathDirs -join ",") | Should Be "git\usr\bin"
        @($git.PathDirs | Where-Object { $git.RemovePathDirs -contains $_ }).Count | Should Be 0
    }

    It "strawberry-perl は perl を改名し、perl\bin だけを PATH の後段へ置く" {
        $perl = $packages | Where-Object { $_.ShortName -eq "strawberry-perl" }
        $perl.ExtractStrategy | Should Be "TargetDirectory"
        $perl.TargetDirectory | Should Be "strawberry-perl"
        $perl.PostSetupScript | Should Be "strawberry-perl-setup.ps1"
        $perl.Version | Should Be "5.42.3.2"
        $perl.MenuGroup | Should Be "C/C++・ビルド"
        ($perl.PathDirs -join ",") | Should Be "strawberry-perl\perl\bin"
        $perl.PathPosition | Should Be "Append"
        @($perl.EnvVars.Keys).Count | Should Be 0
        ($perl.DetectFiles -join ",") | Should Be "strawberry-perl\perl\bin\strawberry-perl.exe"
        ($perl.ArchiveIncludePaths -join ",") | Should Be "perl/bin,perl/lib,licenses,win32,README.txt,DISTRIBUTIONS.txt"
        ("strawberry-perl-5.42.3.2-64bit-portable.zip" -match $perl.ArchivePattern) | Should Be $true
        ("strawberry-perl-5.42.3.2-64bit.msi" -match $perl.ArchivePattern) | Should Be $false
        ("strawberry-perl-5.42.3.2-64bit-PDL.zip" -match $perl.ArchivePattern) | Should Be $false
    }

    It "strawberry-perl の後処理は perl.exe を改名し、ビルドに不要なものを削除する" {
        $target = Join-Path ([System.IO.Path]::GetTempPath()) ("devbin-perl-" + [guid]::NewGuid().ToString("N"))
        try {
            $bin = Join-Path $target "perl\bin"
            New-Item -ItemType Directory -Path $bin -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $bin "perl.exe") -Value "stub"
            Set-Content -LiteralPath (Join-Path $bin "perl542.dll") -Value "stub"
            $helperScripts = @("cpanm.bat", "mojo.bat", "pkg-config.bat", "perldoc.bat", "helper.cmd", "exetype.pl", "cpanm", "pkg-config")
            foreach ($name in $helperScripts) {
                Set-Content -LiteralPath (Join-Path $bin $name) -Value "stub"
            }
            Set-Content -LiteralPath (Join-Path $bin "libgcc_s_seh-1.dll") -Value "stub"
            Set-Content -LiteralPath (Join-Path $bin "perlglob.exe") -Value "stub"
            foreach ($dir in @("c\bin", "perl\vendor\lib", "perl\lib", "licenses")) {
                New-Item -ItemType Directory -Path (Join-Path $target $dir) -Force | Out-Null
            }
            Set-Content -LiteralPath (Join-Path $target "c\bin\gcc.exe") -Value "stub"
            Set-Content -LiteralPath (Join-Path $target "perl\vendor\lib\Portable.pm") -Value "stub"
            Set-Content -LiteralPath (Join-Path $target "perl\lib\Config.pm") -Value "stub"
            Set-Content -LiteralPath (Join-Path $target "licenses\perl.txt") -Value "stub"
            Set-Content -LiteralPath (Join-Path $target "portable.perl") -Value "stub"
            Set-Content -LiteralPath (Join-Path $target "portableshell.bat") -Value "stub"
            $script = Join-Path (Get-DevbinSubscriptsDir) "config\templates\strawberry-perl-setup.ps1"
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -TargetPath $target | Out-Null
            $LASTEXITCODE | Should Be 0
            (Test-Path -LiteralPath (Join-Path $bin "perl.exe")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $bin "strawberry-perl.exe")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $bin "perl542.dll")) | Should Be $true
            foreach ($name in $helperScripts) {
                (Test-Path -LiteralPath (Join-Path $bin $name)) | Should Be $false
            }
            (Test-Path -LiteralPath (Join-Path $bin "libgcc_s_seh-1.dll")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $bin "perlglob.exe")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $target "perl\lib\Config.pm")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $target "licenses\perl.txt")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $target "c")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $target "perl\vendor")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $target "portable.perl")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $target "portableshell.bat")) | Should Be $false
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -TargetPath $target | Out-Null
            $LASTEXITCODE | Should Be 0
        } finally {
            Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It "get-pip の ArchivePattern は旧 tarball も対象にする" {
        $getPip = $packages | Where-Object { $_.ShortName -eq "get-pip" }
        ("pip-26.2.1.tar.gz" -match $getPip.ArchivePattern) | Should Be $true
        ("pip-26.1.1.tar.gz" -match $getPip.ArchivePattern) | Should Be $true
        ("python-3.14.7-embed-amd64.zip" -match $getPip.ArchivePattern) | Should Be $false
    }
}

Describe "Sha256 と Sha256Exempt の検査" {

    $sha256 = "0123456789abcdef" * 4
    $url = "https://example.invalid/tool.zip"

    foreach ($case in @(
        @{ Name = "Sha256 がある"; Extra = @{ DownloadUrl = $url; Sha256 = $sha256 }; Error = "" },
        @{ Name = "Sha256 が大文字である"; Extra = @{ DownloadUrl = $url; Sha256 = $sha256.ToUpperInvariant() }; Error = "" },
        @{ Name = "Sha256Exempt に理由がある"; Extra = @{ DownloadUrl = $url; Sha256Exempt = "理由" }; Error = "" },
        @{ Name = "DownloadUrl がない"; Extra = @{}; Error = "" },
        @{ Name = "DownloadUrl だけがある"; Extra = @{ DownloadUrl = $url }; Error = "Sha256 がありません: tool" },
        @{ Name = "両方がある"; Extra = @{ DownloadUrl = $url; Sha256 = $sha256; Sha256Exempt = "理由" }; Error = "両方が指定されています: tool" },
        @{ Name = "63 桁である"; Extra = @{ DownloadUrl = $url; Sha256 = $sha256.Substring(1) }; Error = "16 進数ではありません: tool" },
        @{ Name = "65 桁である"; Extra = @{ DownloadUrl = $url; Sha256 = "${sha256}0" }; Error = "16 進数ではありません: tool" },
        @{ Name = "16 進数でない文字がある"; Extra = @{ DownloadUrl = $url; Sha256 = "g" + $sha256.Substring(1) }; Error = "16 進数ではありません: tool" },
        @{ Name = "末尾に改行がある"; Extra = @{ DownloadUrl = $url; Sha256 = "$sha256`n" }; Error = "16 進数ではありません: tool" },
        @{ Name = "Sha256 が空である"; Extra = @{ DownloadUrl = $url; Sha256 = "" }; Error = "16 進数ではありません: tool" },
        @{ Name = "Sha256Exempt の理由が空である"; Extra = @{ DownloadUrl = $url; Sha256Exempt = " " }; Error = "理由が空です: tool" }
    )) {
        It "$($case.Name)場合は、$(if ($case.Error) { "エラーにする" } else { "受け付ける" })" {
            $errors = @(Test-PackageCatalog -Packages @(New-TestPackage -ShortName "tool" -Extra $case.Extra))
            if ($case.Error) {
                $errors.Count | Should Be 1
                $errors[0].Contains($case.Error) | Should Be $true
            } else {
                $errors.Count | Should Be 0
            }
        }
    }
}

Describe "改訂番号 (Revision) の増やし忘れ" {

    $subscriptsDir = Get-DevbinSubscriptsDir
    $packages = @((Import-PackageCatalog -Path (Join-Path $subscriptsDir "config\packages.psd1")).Packages)
    $expected = Import-DevbinDataFile -Path (Join-Path $PSScriptRoot "ComponentRevisions.psd1")

    # ファイルの内容のハッシュ値を返します。改行の違いは無視します。
    function Get-TestContentHash {
        param([string]$Path)

        # 1 バイトを 1 文字とする文字コードで読み、改行だけをそろえます。
        $encoding = [System.Text.Encoding]::GetEncoding(28591)
        $text = $encoding.GetString([System.IO.File]::ReadAllBytes((Get-Item -LiteralPath $Path -ErrorAction Stop).FullName)).Replace("`r`n", "`n")
        $algorithm = [System.Security.Cryptography.SHA256]::Create()
        try {
            return [System.BitConverter]::ToString($algorithm.ComputeHash($encoding.GetBytes($text))).Replace("-", "").ToLowerInvariant()
        } finally {
            $algorithm.Dispose()
        }
    }

    # リポジトリのファイルを使って bin にファイルを置く部品について、版、改訂番号、ファイルごとの「場所: ハッシュ値」を返します。
    # 対象は、PostExtract.CopyFiles を持つ部品と、ひな形から環境設定スクリプトを作る Visual Studio Build Tools です。
    function Get-TestBundledComponents {
        param([array]$Packages, [string]$SubscriptsDir)

        $components = @{}
        foreach ($package in $Packages) {
            $files = @()
            if ($package.PostExtract -and $package.PostExtract.CopyFiles) {
                $files += @($package.PostExtract.CopyFiles | ForEach-Object {
                    "$($_.Source) -> $($_.Destination): $(Get-TestContentHash -Path (Join-Path (Split-Path -Parent $SubscriptsDir) $_.Source))"
                })
            }
            if ($package.ExtractStrategy -eq "VSBuildTools") {
                $templates = @(Get-ChildItem -Path (Join-Path $SubscriptsDir "config\templates") -Filter "vsbt-env.*.template" -File | Sort-Object Name)
                if ($templates.Count -eq 0) { throw "vsbt-env.*.template がありません" }
                $files += @($templates | ForEach-Object { "subscripts\config\templates\$($_.Name): $(Get-TestContentHash -Path $_.FullName)" })
            }
            if ($files.Count -eq 0) { continue }
            $components[$package.ShortName] = @{
                Version  = [string]$package.Version
                Revision = $(if ($package.ContainsKey("Revision")) { $package.Revision } else { 0 })
                Files    = $files
            }
        }
        return $components
    }

    # ComponentRevisions.psd1 に書く形式の文字列にします。
    function Get-TestRevisionText {
        param([string]$ShortName, [hashtable]$Component)

        $lines = @("    `"$ShortName`" = @{", "        Version = `"$($Component.Version)`"", "        Revision = $($Component.Revision)", "        Files = @(")
        $lines += (@($Component.Files | ForEach-Object { "            `"$_`"" }) -join ",`n")
        return (($lines + @("        )", "    }")) -join "`n")
    }

    # 一覧といまの内容を比べ、直し方を示す文の配列を返します。
    function Get-TestRevisionProblems {
        param([hashtable]$Expected, [hashtable]$Actual)

        foreach ($shortName in @($Actual.Keys | Sort-Object)) {
            $new = $Actual[$shortName]
            $newText = Get-TestRevisionText -ShortName $shortName -Component $new
            if (-not $Expected.ContainsKey($shortName)) {
                "${shortName}: tests\ComponentRevisions.psd1 の一覧にありません。次の内容を加えてください。`n$newText"
                continue
            }
            $old = $Expected[$shortName]
            $changedFiles = @($new.Files | Where-Object { $old.Files -cnotcontains $_ }) + @($old.Files | Where-Object { $new.Files -cnotcontains $_ })
            if ($new.Version -eq $old.Version -and ($new.Revision -lt $old.Revision -or ($new.Revision -eq $old.Revision -and $changedFiles.Count -gt 0))) {
                "${shortName}: 一緒に置くファイルを変えたのに、版 ($($new.Version)) が同じで、改訂番号 ($($new.Revision)) が増えていません。導入済みの PC に届くよう、packages.psd1 の Revision を増やしてください。`n$($changedFiles -join "`n")"
            } elseif ($new.Version -ne $old.Version -or $new.Revision -ne $old.Revision -or $changedFiles.Count -gt 0) {
                "${shortName}: 版か改訂番号が変わりました。tests\ComponentRevisions.psd1 の内容を、次の内容に置き換えてください。`n$newText"
            }
        }
        foreach ($shortName in @($Expected.Keys | Where-Object { -not $Actual.ContainsKey($_) } | Sort-Object)) {
            "${shortName}: 一緒に置くファイルがありません。tests\ComponentRevisions.psd1 の一覧から除いてください。"
        }
    }

    It "一緒に置くファイルを変えた部品は、版か改訂番号も変えている" {
        $actual = Get-TestBundledComponents -Packages $packages -SubscriptsDir $subscriptsDir
        ($actual.Keys | Join-SortedText) | Should Be "git,vsbt"
        $problems = @(Get-TestRevisionProblems -Expected $expected -Actual $actual)
        if ($problems.Count -gt 0) { throw ($problems -join "`n") }
    }

    It "どのファイルも、1 文字変えるだけで Revision を増やすよう示し、改行の違いだけなら示さない" {
        $root = New-TestDirectory
        try {
            $copyDir = Join-Path $root "subscripts"
            Copy-Item -LiteralPath $subscriptsDir -Destination $copyDir -Recurse
            $paths = @($expected.Values | ForEach-Object { $_.Files } | ForEach-Object { ($_ -replace '( -> .*)?: [0-9a-f]+$', '') })
            $paths.Count | Should Be 6
            $getProblems = { @(Get-TestRevisionProblems -Expected $expected -Actual (Get-TestBundledComponents -Packages $packages -SubscriptsDir $copyDir)) }
            (& $getProblems).Count | Should Be 0

            $encoding = [System.Text.Encoding]::GetEncoding(28591)
            foreach ($path in $paths) {
                $fullPath = (Get-Item -LiteralPath (Join-Path $root $path)).FullName
                $original = [System.IO.File]::ReadAllBytes($fullPath)
                $text = $encoding.GetString($original)

                $position = $text.IndexOf([char]'e')
                [System.IO.File]::WriteAllBytes($fullPath, $encoding.GetBytes($text.Remove($position, 1).Insert($position, "x")))
                $problems = @(& $getProblems)
                $problems.Count | Should Be 1
                $problems[0] | Should Match "Revision を増やしてください"
                $problems[0].Contains($path) | Should Be $true

                # 改行を、元と違うほうへそろえます。
                $lfText = $text.Replace("`r`n", "`n")
                $otherText = if ($text -ceq $lfText) { $lfText.Replace("`n", "`r`n") } else { $lfText }
                ($otherText -ceq $text) | Should Be $false
                [System.IO.File]::WriteAllBytes($fullPath, $encoding.GetBytes($otherText))
                (& $getProblems).Count | Should Be 0

                [System.IO.File]::WriteAllBytes($fullPath, $original)
            }
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "版か改訂番号を変えた場合は一覧の置き換えを、一覧にない部品が増えた場合は追加を示す" {
        # 指定した部品の定義の一部を変えた場合の結果を返します。
        $getProblems = {
            param($ShortName, $Changes)
            $changed = @($packages | ForEach-Object {
                if ($_.ShortName -ne $ShortName) { return $_ }
                $package = $_.Clone()
                foreach ($key in $Changes.Keys) { $package[$key] = $Changes[$key] }
                $package
            })
            @(Get-TestRevisionProblems -Expected $expected -Actual (Get-TestBundledComponents -Packages $changed -SubscriptsDir $subscriptsDir))
        }
        $copyFiles = @(($packages | Where-Object { $_.ShortName -eq "git" }).PostExtract.CopyFiles)

        foreach ($changes in @(@{ Revision = 99 }, @{ Version = "99.0" }, @{ Version = "99.0"; Revision = 0 })) {
            $problems = @(& $getProblems "git" $changes)
            $problems.Count | Should Be 1
            $problems[0] | Should Match "^git: .*次の内容に置き換えてください"
        }

        # 改訂番号を減らした場合と、置くファイルの一覧を変えた場合も、増やすよう示します。
        foreach ($changes in @(@{ Revision = 0 }, @{ PostExtract = @{ CopyFiles = @($copyFiles | Select-Object -Skip 1) } })) {
            $problems = @(& $getProblems "git" $changes)
            $problems.Count | Should Be 1
            $problems[0] | Should Match "^git: .*Revision を増やしてください"
        }

        $problems = @(& $getProblems "nkf" @{ PostExtract = @{ CopyFiles = @($copyFiles[0]) } })
        $problems.Count | Should Be 1
        $problems[0] | Should Match "^nkf: .*次の内容を加えてください"

        $problems = @(& $getProblems "git" @{ PostExtract = @{} })
        $problems.Count | Should Be 1
        $problems[0] | Should Match "^git: .*一覧から除いてください"
    }
}

# PipWheel.Tests.ps1
# pip パッケージ名の正規化および wheel ファイル検証の回帰テスト

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Get-NormalizedPipPackageName" {

    It "大文字と区切り文字を吸収する (PEP 503)" {
        Get-NormalizedPipPackageName -Name "Ruamel.YAML" | Should Be "ruamel-yaml"
        Get-NormalizedPipPackageName -Name "ruamel_yaml" | Should Be "ruamel-yaml"
        Get-NormalizedPipPackageName -Name "  ruamel-yaml  " | Should Be "ruamel-yaml"
    }
}

Describe "Get-PipWheelPackageNames" {

    It "IncludeCorePackages で Python 初期設定用のコアパッケージを返す" {
        $names = @(Get-PipWheelPackageNames -IncludeCorePackages)
        ($names -join ",") | Should Be "pip==26.3.1,certifi==2026.10.23,setuptools,wheel,packaging,pytest"
    }

    It "Python 初期設定スクリプトがコアパッケージ一覧をインストールに使う" {
        $setupScriptPath = Join-Path (Get-DevbinSubscriptsDir) "config\templates\python-setup.ps1"
        $content = Get-Content -Path $setupScriptPath -Raw

        $content | Should Match '\$corePackages\s*=\s*@\(Get-PipWheelPackageNames -IncludeCorePackages\)'
        $content | Should Match '\$pipInstallArgs\s*\+=\s*\$corePackages'
        $content | Should Match '\$pipDownloadArgs\s*\+=\s*\$corePackages'
        $content | Should Match '\$completeOffline = Test-DevbinOfflineMode'
        $content | Should Match 'elseif \(\$completeOffline\)'
    }

    It "既に読み込み済みの Devbin を Force で置き換えない" {
        $setupScriptPath = Join-Path (Get-DevbinSubscriptsDir) "config\templates\python-setup.ps1"
        $content = Get-Content -Path $setupScriptPath -Raw

        $content | Should Match 'Get-Module -Name Devbin'
        $content | Should Match 'if \(-not \$loadedDevbinModule\)'
        $content | Should Match 'Import-Module \$devbinModulePath -Force'
    }

    It "指定がなければ空を返す" {
        $names = @(Get-PipWheelPackageNames)
        $names.Count | Should Be 0
    }

    It "PipPackage と Version から版指定付きの名前を作る" {
        $package = New-TestPackage -ShortName "yamllint" -Version "1.35.1" -Extra @{ PipPackage = "yamllint" }
        $names = @(Get-PipWheelPackageNames -PackageConfigs @($package))
        ($names -join ",") | Should Be "yamllint==1.35.1"
    }

    It "PipDependencies も対象に含める" {
        $package = New-TestPackage -ShortName "yamllint" -Version "1.35.1" -Extra @{
            PipPackage = "yamllint"
            PipDependencies = @("pathspec", "pyyaml")
        }
        $names = @(Get-PipWheelPackageNames -PackageConfigs @($package))
        ($names -join ",") | Should Be "yamllint==1.35.1,pathspec,pyyaml"
    }

    It "正規化後の名前が同じものは重複させない" {
        $package = New-TestPackage -ShortName "demo" -Extra @{
            PipDependencies = @("ruamel.yaml", "ruamel-yaml", "ruamel_yaml")
        }
        $names = @(Get-PipWheelPackageNames -PackageConfigs @($package))
        ($names -join ",") | Should Be "ruamel.yaml"
    }
}

Describe "python-setup.ps1 の終了コード" {

    # 配布物の置き場所はスクリプトの位置から決まるため、subscripts を一時ディレクトリへ複製して実行します。
    function Invoke-TestPythonSetup {
        param([string]$Root)
        $scriptPath = Join-Path $Root "subscripts\config\templates\python-setup.ps1"
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $scriptPath -TargetPath (Join-Path $Root "python3") | Out-Null
        return $LASTEXITCODE
    }

    It "pip を導入できた場合だけ 0 を返す" {
        $root = New-TestDirectory
        $savedExitCode = $env:DEVBIN_TEST_EXIT_CODE
        try {
            Copy-Item -Path (Get-DevbinSubscriptsDir) -Destination (Join-Path $root "subscripts") -Recurse
            New-Item -ItemType Directory -Path (Join-Path $root "packages"), (Join-Path $root "python3") -Force | Out-Null
            $pythonPath = Join-Path $root "python3\python.exe"
            New-TestConsoleCommand -Path $pythonPath
            $env:DEVBIN_TEST_EXIT_CODE = "0"

            # pip のソースがない場合
            Invoke-TestPythonSetup -Root $root | Should Be 1

            New-Item -ItemType File -Path (Join-Path $root "packages\pip-1.tar.gz") -Force | Out-Null
            Invoke-TestPythonSetup -Root $root | Should Be 0

            # pip install が失敗した場合 (PyPI から取得できない場合など)
            $env:DEVBIN_TEST_EXIT_CODE = "2"
            Invoke-TestPythonSetup -Root $root | Should Be 1

            # python.exe を実行できない場合と、ない場合
            $env:DEVBIN_TEST_EXIT_CODE = "0"
            Remove-Item -LiteralPath $pythonPath -Force
            Set-Content -Path $pythonPath -Value "broken" -Encoding ASCII
            Invoke-TestPythonSetup -Root $root | Should Be 1
            Remove-Item -LiteralPath $pythonPath -Force
            Invoke-TestPythonSetup -Root $root | Should Be 1
        } finally {
            $env:DEVBIN_TEST_EXIT_CODE = $savedExitCode
            Remove-TestDirectory -Path $root
        }
    }
}

Describe "Get-PipWheelDownloadSpecs" {

    It "検証側と同じ結果を返す (表記ゆれを別物として扱わない)" {
        $package = New-TestPackage -ShortName "demo" -Extra @{
            PipDependencies = @("ruamel.yaml", "ruamel-yaml")
        }
        $specs = @(Get-PipWheelDownloadSpecs -PackageConfigs @($package) -IncludeCorePackages)
        $names = @(Get-PipWheelPackageNames -PackageConfigs @($package) -IncludeCorePackages)
        ($specs -join ",") | Should Be ($names -join ",")
    }
}

Describe "Test-PipWheelPackages" {

    It "必要な wheel が揃っていれば空を返す" {
        $dir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $dir "pip-25.0-py3-none-any.whl") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $dir "setuptools-80.0-py3-none-any.whl") -Force | Out-Null

            $missing = @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames @("pip", "setuptools"))
            $missing.Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "旧 pip と certifi のキャッシュを対策済みとして受け入れない" {
        $dir = New-TestDirectory
        try {
            foreach ($name in @("pip-26.2.1-py3-none-any.whl", "certifi-2026.9.25-py3-none-any.whl", "setuptools-84.0.0-py3-none-any.whl", "wheel-0.48.0-py3-none-any.whl", "packaging-26.3-py3-none-any.whl", "pytest-9.1.1-py3-none-any.whl")) {
                New-Item -ItemType File -Path (Join-Path $dir $name) -Force | Out-Null
            }
            $required = @(Get-PipWheelPackageNames -IncludeCorePackages)
            $missing = @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames $required)
            ($missing -join ",") | Should Be "pip==26.3.1,certifi==2026.10.23"
            foreach ($name in @("pip-26.3.1-py3-none-any.whl", "certifi-2026.10.23-py3-none-any.whl")) {
                New-Item -ItemType File -Path (Join-Path $dir $name) -Force | Out-Null
            }
            @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames $required).Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }
    It "extras を含む仕様は取得引数に保持し、wheel は本体名と版で照合する" {
        $package = New-TestPackage -ShortName "markitdown" -Version "0.1.10" -Extra @{ PipPackage = "markitdown[all]" }
        $specs = @(Get-PipWheelDownloadSpecs -PackageConfigs @($package))
        ($specs -join ",") | Should Be "markitdown[all]==0.1.10"
        $dir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $dir "markitdown-0.1.10-py3-none-any.whl") -Force | Out-Null
            @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames $specs).Count | Should Be 0
            @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames @("markitdown[all]")).Count | Should Be 0
            $missing = @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames @("markitdown[all]==0.1.7"))
            $missing.Count | Should Be 1
            $missing[0] | Should Be "markitdown==0.1.7"
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "不足している wheel を返す" {
        $dir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $dir "pip-25.0-py3-none-any.whl") -Force | Out-Null

            $missing = @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames @("pip", "wheel"))
            ($missing -join ",") | Should Be "wheel-*.whl"
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "wheel 名の表記ゆれを正規化して照合する" {
        $dir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $dir "ruamel.yaml-0.18.6-py3-none-any.whl") -Force | Out-Null

            $missing = @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames @("ruamel-yaml"))
            $missing.Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "版指定が一致しなければ不足として返す" {
        $dir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $dir "pip-25.0-py3-none-any.whl") -Force | Out-Null

            $missing = @(Test-PipWheelPackages -DirectoryPath $dir -PackageNames @("pip==26.1"))
            ($missing -join ",") | Should Be "pip==26.1"
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "ディレクトリが存在しなくても例外にしない" {
        $missing = @(Test-PipWheelPackages -DirectoryPath "C:\nonexistent-devbin-test" -PackageNames @("pip"))
        $missing.Count | Should Be 1
    }
}

Describe "Invoke-PipWheelDownload" {

    It "取得成功後は pip-packages を今回の wheel だけにする" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $dir = New-TestDirectory
            try {
                $dest = Join-Path $dir "pip-packages"
                New-Item -ItemType Directory -Path $dest -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $dest "pyyaml-6.0.3-cp313-cp313-win_amd64.whl") -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $dest "pip-26.1.1-py3-none-any.whl") -Force | Out-Null

                Mock Get-Command {
                    [PSCustomObject]@{ Source = "C:\Python\python.exe" }
                } -ParameterFilter { $Name -eq "python.exe" }
                Mock Save-PipWheelPackages {
                    New-Item -ItemType Directory -Path $DestinationDir -Force | Out-Null
                    foreach ($name in @("pip-26.3.1-py3-none-any.whl", "certifi-2026.10.23-py3-none-any.whl", "setuptools-84.0.0-py3-none-any.whl", "wheel-0.48.0-py3-none-any.whl", "packaging-26.3-py3-none-any.whl", "pytest-9.1.1-py3-none-any.whl")) {
                        New-Item -ItemType File -Path (Join-Path $DestinationDir $name) -Force | Out-Null
                    }
                    return 0
                }

                $result = Invoke-PipWheelDownload -Packages @() -PipInstallPackages @() -DestinationDir $dest -IncludeCorePackages
                $result.Success | Should Be $true
                $result.Skipped | Should Be $false
                (Test-Path (Join-Path $dest "pip-26.3.1-py3-none-any.whl")) | Should Be $true
                (Test-Path (Join-Path $dest "pyyaml-6.0.3-cp313-cp313-win_amd64.whl")) | Should Be $false
                (Test-Path (Join-Path $dest "pip-26.1.1-py3-none-any.whl")) | Should Be $false
            } finally {
                Remove-TestDirectory -Path $dir
            }
        }
    }

    It "取得失敗時は既存の pip-packages を残す" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $dir = New-TestDirectory
            try {
                $dest = Join-Path $dir "pip-packages"
                New-Item -ItemType Directory -Path $dest -Force | Out-Null
                New-Item -ItemType File -Path (Join-Path $dest "pip-26.1.1-py3-none-any.whl") -Force | Out-Null

                Mock Get-Command {
                    [PSCustomObject]@{ Source = "C:\Python\python.exe" }
                } -ParameterFilter { $Name -eq "python.exe" }
                Mock Save-PipWheelPackages { return 1 }

                $result = Invoke-PipWheelDownload -Packages @() -PipInstallPackages @() -DestinationDir $dest -IncludeCorePackages
                $result.Success | Should Be $false
                (Test-Path (Join-Path $dest "pip-26.1.1-py3-none-any.whl")) | Should Be $true
            } finally {
                Remove-TestDirectory -Path $dir
            }
        }
    }
}

Describe "Select-PackagesForPipAcquisition" {

    # ShortNames の部品を取得したときに、pip download へ渡す名前を求めます。Python と pip は起動しません。
    function Get-TestPipDownloadSpecs {
        param([array]$Packages, [string[]]$ShortNames, [switch]$IncludeCorePackages)

        $root = New-TestDirectory
        try {
            $global:DevbinTestPipSpecs = @()
            $context = [PSCustomObject]@{
                PackagesDir = (Join-Path $root "packages"); SubscriptsDir = (Join-Path $root "subscripts"); PipPackagesDir = (Join-Path $root "packages\pip-packages")
            }
            Invoke-PackageAcquisition -Packages $Packages -Context $context -ShortNames $ShortNames | Out-Null
            $corePattern = '^(pip|certifi|setuptools|wheel|packaging|pytest)(==|$)'
            $specs = @($global:DevbinTestPipSpecs | Where-Object { $_ -notmatch $corePattern }) -join ","
            if ($IncludeCorePackages) { return "$(@($global:DevbinTestPipSpecs | Where-Object { $_ -match $corePattern }).Count -gt 0):$specs" }
            return $specs
        } finally {
            Remove-Variable -Name DevbinTestPipSpecs -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $root
        }
    }

    Mock Get-Command -ModuleName Devbin { [PSCustomObject]@{ Source = "python.exe" } } -ParameterFilter { $Name -eq "python.exe" }
    Mock Save-PipWheelPackages -ModuleName Devbin { $global:DevbinTestPipSpecs = $DownloadSpecs; return 1 }
    Mock Invoke-ArchiveDownload -ModuleName Devbin { [PSCustomObject]@{ Success = $true; SuccessCount = 1; TotalCount = 1; FailedShortNames = @(); Failures = @() } }
    $packages = @(
        (New-TestPackage -ShortName "python" -Extra @{ DownloadUrl = "https://example.invalid/python-1.0.0.zip" }),
        (New-TestPackage -ShortName "yamllint" -Version "1.0" -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "yamllint"; PipDependencies = @("pathspec") }),
        (New-TestPackage -ShortName "mkdocs" -Version "2.0" -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "mkdocs" }),
        (New-TestPackage -ShortName "theme" -Version "3.0" -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "theme" })
    )

    It "指定した pip の部品と、それが必要とするものだけを取得する" {
        $selected = @(Select-PackagesForPipAcquisition -Packages $packages -ShortNames @("python", "yamllint", "theme"))
        (@($selected | ForEach-Object { $_.ShortName }) -join ",") | Should Be "python,yamllint,theme"
        # 1 つずつ取得しても、指定したものはすべてそろいます。
        Get-TestPipDownloadSpecs -Packages $selected -ShortNames @("yamllint") | Should Be "yamllint==1.0,pathspec,theme==3.0"
    }

    It "pip の部品を指定しなければ、Python の初期設定に使うものだけを取得する" {
        $selected = @(Select-PackagesForPipAcquisition -Packages $packages -ShortNames @("python"))
        (@($selected | ForEach-Object { $_.ShortName }) -join ",") | Should Be "python"
        # $true は、Python の初期設定に使うもの (pip など) を取得したことを示します。
        Get-TestPipDownloadSpecs -Packages $selected -ShortNames @("python") -IncludeCorePackages | Should Be "True:"
    }

    It "絞らない場合は、これまでと同じく、一覧の pip の部品をすべて取得する" {
        Get-TestPipDownloadSpecs -Packages $packages -ShortNames @("mkdocs") | Should Be "yamllint==1.0,pathspec,mkdocs==2.0,theme==3.0"
    }
}

Describe "pip 関連実装の一本化" {

    # 各スクリプトに旧実装の重複定義が残存していないことを確認します (Devbin モジュールへ集約済み)。
    $subscriptsDir = Get-DevbinSubscriptsDir
    $targets = @("Setup-Bin.ps1", "Get-Packages.ps1", "Devbin\Install\ComponentInstall.ps1", "Devbin\Install\ComponentSource.ps1", "Devbin\Extract\PackageManagerStrategy.ps1")
    $pipFunctions = @("Get-NormalizedPipPackageName", "Get-PipWheelPackageNames", "Get-PipWheelDownloadSpecs", "Test-PipWheelPackages")

    foreach ($fileName in $targets) {
        $filePath = Join-Path $subscriptsDir $fileName

        It "$fileName に pip 関連の重複定義が残っていない" {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($filePath, [ref]$null, [ref]$null)
            $defined = @()
            foreach ($functionAst in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
                if ($pipFunctions -contains $functionAst.Name) {
                    $defined += $functionAst.Name
                }
            }
            ($defined -join ", ") | Should Be ""
        }
    }
}

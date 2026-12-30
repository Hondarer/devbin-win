# CiInstall.Tests.ps1
# GitHub Actions のランナーへの、画面を出さない導入のテスト
# 一時ディレクトリの模擬の一覧と配布物を使います。外部と通信せず、ユーザーの環境変数も変えません。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

# ハッシュテーブルを packages.psd1 の書き方の文字列にします。
function ConvertTo-TestDataText {
    param($Value)

    if ($Value -is [hashtable]) {
        return "@{ " + ((@($Value.Keys | Sort-Object) | ForEach-Object { "'$_' = $(ConvertTo-TestDataText $Value[$_])" }) -join "; ") + " }"
    }
    if ($Value -is [array]) { return "@(" + ((@($Value) | ForEach-Object { ConvertTo-TestDataText $_ }) -join ", ") + ")" }
    if ($Value -is [bool]) { return "`$$Value".ToLowerInvariant() }
    return "'" + ([string]$Value -replace "'", "''") + "'"
}

function Save-TestCatalog {
    param([hashtable]$Fixture)

    $body = "@{ Packages = " + (ConvertTo-TestDataText @($Fixture.Packages)) + " }"
    [System.IO.File]::WriteAllText($Fixture.Context.ConfigPath, $body, (New-Object System.Text.UTF8Encoding($true)))
}

# 部品の定義を一覧に加え、配布物の ZIP を packages に置きます。Sha256 は、置いた ZIP の値です。
function Add-TestTool {
    param(
        [hashtable]$Fixture,
        [string]$ShortName,
        [string[]]$Entries,
        [string]$Version = "1.0.0",
        [string[]]$DependsOn = @(),
        [string[]]$PathDirs = @(),
        [string[]]$DetectFiles = @(),
        [hashtable]$Extra = @{}
    )

    $package = New-TestPackage -ShortName $ShortName -Version $Version -DependsOn $DependsOn -PathDirs $PathDirs -DetectFiles $DetectFiles -Extra $Extra
    $archivePath = Join-Path $Fixture.Context.PackagesDir "$ShortName-$Version.zip"
    if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath }
    New-TestArchive -Path $archivePath -Entries $Entries
    $package.DownloadUrl = "https://example.invalid/$ShortName-$Version.zip"
    $package.Sha256 = Get-FileSha256 -Path $archivePath
    $Fixture.Packages = @($Fixture.Packages | Where-Object { $_.ShortName -ne $ShortName }) + $package
    Save-TestCatalog -Fixture $Fixture
}

# 一覧は、定義の順に lib、app (lib が必要)、tail (PATH の後段)、pair (検出するファイルが 2 つ) です。
function New-TestCiFixture {
    $root = New-TestDirectory
    New-Item -ItemType Directory -Path (Join-Path $root "repo\subscripts\config"), (Join-Path $root "repo\packages") -Force | Out-Null
    $fixture = @{
        Root     = $root
        Context  = New-DevbinContext -InstallDir (Join-Path $root "runner\devbin-win\bin") -SubscriptsDir (Join-Path $root "repo\subscripts")
        PathFile = Join-Path $root "github-path"
        EnvFile  = Join-Path $root "github-env"
        Packages = @()
    }
    foreach ($path in @($fixture.PathFile, $fixture.EnvFile)) { [System.IO.File]::WriteAllText($path, "") }

    Add-TestTool -Fixture $fixture -ShortName "lib" -Entries @("lib.exe") -DetectFiles @("lib.exe")
    Add-TestTool -Fixture $fixture -ShortName "app" -Entries @("app.exe", "Scripts\run.exe") -DependsOn @("lib") `
        -PathDirs @("app", "app\Scripts") -DetectFiles @("app\app.exe") -Extra @{
            ExtractStrategy = "TargetDirectory"; TargetDirectory = "app"; SkipIfCommand = "app"
            EnvVars = @{ APP_HOME = "app"; APP_OPTOUT = "1" }; EnvVarIsLiteral = @("APP_OPTOUT")
        }
    Add-TestTool -Fixture $fixture -ShortName "tail" -Entries @("bin\tail.exe") -PathDirs @("tail\bin") -DetectFiles @("tail\bin\tail.exe") -Extra @{
        ExtractStrategy = "TargetDirectory"; TargetDirectory = "tail"; PathPosition = "Append"
    }
    Add-TestTool -Fixture $fixture -ShortName "pair" -Entries @("pair.exe", "second.exe") -PathDirs @("pair") -DetectFiles @("pair\pair.exe", "pair\second.exe") -Extra @{
        ExtractStrategy = "TargetDirectory"; TargetDirectory = "pair"
    }
    return $fixture
}

# ユーザーの設定を変える関数が呼ばれたら、失敗にします。
function Register-TestCiMocks {
    foreach ($name in @("Sync-ComponentManagerPath", "Set-ComponentEnvVars", "Initialize-DevbinComponentStorage", "Set-DevbinUserEnvironmentValue")) {
        Mock $name -ModuleName Devbin { throw "user settings must not be changed" }
    }
    Mock Invoke-WebRequest -ModuleName Devbin { throw "network is not available" }
    Mock Start-Sleep -ModuleName Devbin { }
}

function Invoke-TestCiInstall {
    param([hashtable]$Fixture, [string]$Tools)
    return Invoke-CiToolInstall -Tools $Tools -Context $Fixture.Context -PathFile $Fixture.PathFile -EnvFile $Fixture.EnvFile
}

# GITHUB_PATH の行を、導入先からの相対パスにして「,」でつなぎます。導入先そのものは「.」です。
function Get-TestCiPathText {
    param([hashtable]$Fixture)
    $installDir = (Resolve-Path $Fixture.Context.InstallDir).Path
    return (@([System.IO.File]::ReadAllLines($Fixture.PathFile) | ForEach-Object {
        $relative = $_.Substring($installDir.Length).TrimStart('\', '/') -replace '/', '\'
        if ($relative) { $relative } else { "." }
    }) -join ",")
}

function Get-TestCiInstalledNames {
    param([hashtable]$Fixture)
    return ((Read-Manifest -InstallDir $Fixture.Context.InstallDir).components.Keys | Join-SortedText)
}

Describe "Resolve-CiToolSelection" {

    $packages = @(
        (New-TestPackage -ShortName "lib"),
        (New-TestPackage -ShortName "app" -DependsOn @("lib")),
        (New-TestPackage -ShortName "nasm")
    )

    It "空白と改行で区切り、重複をまとめ、依存する道具を先に加える" {
        foreach ($case in @(
            @{ Tools = "app"; Expected = "lib,app" },
            @{ Tools = "nasm nasm"; Expected = "nasm" },
            @{ Tools = "nasm NASM"; Expected = "nasm" },
            @{ Tools = "  app`r`n`tnasm`n"; Expected = "lib,app,nasm" },
            @{ Tools = "app lib"; Expected = "lib,app" }
        )) {
            $selection = Resolve-CiToolSelection -Tools $case.Tools -Packages $packages
            $selection.Success | Should Be $true
            ($selection.ShortNames -join ",") | Should Be $case.Expected
        }
    }

    It "空の指定はエラーにする" {
        foreach ($tools in @("", "  `r`n ")) {
            $selection = Resolve-CiToolSelection -Tools $tools -Packages $packages
            $selection.Success | Should Be $false
            ($selection.Errors -join ",") | Should Be "道具の名前が指定されていません"
        }
    }

    It "知らない名前は、すべてエラーに示す" {
        $selection = Resolve-CiToolSelection -Tools "nasmm app other" -Packages $packages
        $selection.Success | Should Be $false
        ($selection.Errors -join ",") | Should Be "packages.psd1 に定義がない道具です: nasmm,packages.psd1 に定義がない道具です: other"
    }
}

Describe "New-CiChangePlan" {

    # 計画の内容を「Install=...|Reinstall=...」の形にします。
    function Get-TestPlanText {
        param($Plan)
        return "Install=$(@($Plan.Install | ForEach-Object { $_.ShortName }) -join '+')|Reinstall=$(@($Plan.Reinstall | ForEach-Object { $_.ShortName }) -join '+')"
    }

    It "指定した道具だけを変え、指定していない導入済みの道具を変えない" {
        $installDir = New-TestDirectory
        try {
            foreach ($name in @("old.exe", "outdated.exe", "hidden.dll", "retired.exe")) {
                New-Item -ItemType File -Path (Join-Path $installDir $name) -Force | Out-Null
            }
            $packages = @(
                (New-TestPackage -ShortName "old" -Version "2.0.0" -DetectFiles @("old.exe")),
                (New-TestPackage -ShortName "outdated" -Version "2.0.0" -DetectFiles @("outdated.exe")),
                (New-TestPackage -ShortName "hidden" -DetectFiles @("hidden.dll") -Extra @{ Hidden = $true }),
                (New-TestPackage -ShortName "new" -DetectFiles @("new.exe"))
            )
            $components = @{
                old      = (New-TestManifestEntry -Version "1.0.0" -Files @("old.exe"))
                outdated = (New-TestManifestEntry -Version "1.0.0" -Files @("outdated.exe"))
                hidden   = (New-TestManifestEntry -Files @("hidden.dll"))
                retired  = (New-TestManifestEntry -Files @("retired.exe"))
            }

            $plan = New-CiChangePlan -ShortNames @("new", "outdated") -Packages $packages -Manifest (New-TestManifest -Components $components) `
                -InstallDir $installDir -PackagesDir (Join-Path $installDir "packages")

            $plan.Success | Should Be $true
            $plan.IsEmpty | Should Be $false
            Get-TestPlanText $plan | Should Be "Install=new|Reinstall=outdated"
            (@($plan.Retire).Count + @($plan.Uninstall).Count + @($plan.Forget).Count) | Should Be 0

            # 導入済みで版が同じなら、何もしません。
            $components.old.version = "2.0.0"
            $plan = New-CiChangePlan -ShortNames @("old") -Packages $packages -Manifest (New-TestManifest -Components $components) `
                -InstallDir $installDir -PackagesDir (Join-Path $installDir "packages")
            $plan.IsEmpty | Should Be $true
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "入れ直す道具のディレクトリの中にある、指定していない導入済みの道具も入れ直して残す" {
        $installDir = New-TestDirectory
        try {
            foreach ($name in @("python3\python.exe", "python3\Scripts\lint.exe")) {
                New-Item -ItemType File -Path (Join-Path $installDir $name) -Force | Out-Null
            }
            $packages = @(
                (New-TestPackage -ShortName "python" -Version "2.0.0" -DetectFiles @("python3\python.exe") -Extra @{ TargetDirectory = "python3" }),
                (New-TestPackage -ShortName "lint" -DependsOn @("python") -DetectFiles @("python3\Scripts\lint.exe") -Extra @{ ExtractStrategy = "PipInstall" }),
                (New-TestPackage -ShortName "other" -DependsOn @("python") -DetectFiles @("python3\Scripts\other.exe") -Extra @{ ExtractStrategy = "PipInstall" })
            )
            $manifest = New-TestManifest -Components @{
                python = (New-TestManifestEntry -Version "1.0.0" -Files @("python3"))
                lint   = (New-TestManifestEntry -Files @("python3\Scripts\lint.exe"))
            }

            $plan = New-CiChangePlan -ShortNames @("python") -Packages $packages -Manifest $manifest -InstallDir $installDir -PackagesDir (Join-Path $installDir "packages")
            Get-TestPlanText $plan | Should Be "Install=|Reinstall=python+lint"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "Invoke-CiToolInstall" {

    Register-TestCiMocks
    # ランナーに同じコマンドがある状態です。
    Mock Test-ExternalCommandExists -ModuleName Devbin { return $true }

    It "依存する道具も導入し、PATH と環境変数を GitHub Actions のファイルに書く" {
        $fixture = New-TestCiFixture
        try {
            $output = Invoke-TestCiInstall -Fixture $fixture -Tools "tail app pair" 6>&1
            $result = @($output)[-1]
            ($result.Errors -join ",") | Should Be ""
            $result.Success | Should Be $true
            Get-TestCiInstalledNames $fixture | Should Be "app,lib,pair,tail"

            # 後の行ほど PATH の前に来るため、PATH では「導入先、app、app\Scripts、pair、(ランナーの PATH)、tail\bin」に当たる順です。
            # app は SkipIfCommand の条件に合いますが、必ず加えます。
            Get-TestCiPathText $fixture | Should Be "tail\bin,pair,app\Scripts,app,."

            $envLines = [System.IO.File]::ReadAllLines($fixture.EnvFile)
            ($envLines -join "|") | Should Be "APP_HOME=$(Join-Path $fixture.Context.InstallDir 'app')|APP_OPTOUT=1"

            # UTF-8 の BOM がなく、行末が改行で終わること
            foreach ($path in @($fixture.PathFile, $fixture.EnvFile)) {
                $bytes = [System.IO.File]::ReadAllBytes($path)
                ($bytes[0] -eq 0xEF) | Should Be $false
                $bytes[$bytes.Length - 1] | Should Be 10
            }

            $text = (@($output | Select-Object -First (@($output).Count - 1)) | ForEach-Object { "$_" }) -join "`n"
            $text.Contains("導入した道具:`n  tail  1.0.0`n  lib   1.0.0`n  app   1.0.0`n  pair  1.0.0") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "2 回目の呼び出しでは道具を加え、前の道具と全体の PATH の順序を保つ" {
        $fixture = New-TestCiFixture
        try {
            (Invoke-TestCiInstall -Fixture $fixture -Tools "app").Success | Should Be $true
            # 指定していない app の版が古くなっても、更新しません。
            Add-TestTool -Fixture $fixture -ShortName "app" -Version "2.0.0" -Entries @("app.exe", "Scripts\run.exe") -DependsOn @("lib") `
                -PathDirs @("app", "app\Scripts") -DetectFiles @("app\app.exe") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "app" }
            [System.IO.File]::WriteAllText($fixture.PathFile, "")
            (Invoke-TestCiInstall -Fixture $fixture -Tools "tail").Success | Should Be $true

            Get-TestCiInstalledNames $fixture | Should Be "app,lib,tail"
            (Read-Manifest -InstallDir $fixture.Context.InstallDir).components["app"].version | Should Be "1.0.0"
            Get-TestCiPathText $fixture | Should Be "tail\bin,app\Scripts,app,."

            # 指定すれば、定義の版に更新します。
            (Invoke-TestCiInstall -Fixture $fixture -Tools "app").Success | Should Be $true
            (Read-Manifest -InstallDir $fixture.Context.InstallDir).components["app"].version | Should Be "2.0.0"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    # 失敗した場合の表示と、GitHub Actions のファイルに何も書かないことを確かめます。
    function Assert-TestCiFailure {
        param([hashtable]$Fixture, [string]$Tools, [string]$Expected)
        $result = Invoke-TestCiInstall -Fixture $Fixture -Tools $Tools
        ($result.Errors -join "|") | Should Be $Expected
        $result.Success | Should Be $false
        (Get-Item $Fixture.PathFile).Length | Should Be 0
        (Get-Item $Fixture.EnvFile).Length | Should Be 0
    }

    It "空の指定と知らない名前では、何も導入しない" {
        $fixture = New-TestCiFixture
        try {
            Assert-TestCiFailure -Fixture $fixture -Tools "" -Expected "道具の名前が指定されていません"
            Assert-TestCiFailure -Fixture $fixture -Tools "app appp" -Expected "packages.psd1 に定義がない道具です: appp"
            (Test-Path $fixture.Context.InstallDir) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "定義に Sha256 がない道具があれば、何も導入しない" {
        $fixture = New-TestCiFixture
        try {
            $fixture.Packages[0].Remove("Sha256")
            Save-TestCatalog -Fixture $fixture
            $result = Invoke-TestCiInstall -Fixture $fixture -Tools "tail"
            $result.Success | Should Be $false
            ($result.Errors -join "|") | Should Match "Sha256 がありません: lib"
            (Test-Path $fixture.Context.InstallDir) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "取得できない道具は、最後のエラーをすべて示す" {
        $fixture = New-TestCiFixture
        try {
            foreach ($name in @("lib", "pair")) { Remove-Item -LiteralPath (Join-Path $fixture.Context.PackagesDir "$name-1.0.0.zip") }
            Assert-TestCiFailure -Fixture $fixture -Tools "app tail pair" `
                -Expected "lib を取得できません: network is not available|pair を取得できません: network is not available"
            Get-TestCiInstalledNames $fixture | Should Be ""
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "SHA-256 が一致しない道具は、定義の値と実際の値を示す" {
        $fixture = New-TestCiFixture
        try {
            $expected = $fixture.Packages[2].Sha256
            $global:DevbinTestBody = "wrong"
            Mock Invoke-WebRequest -ModuleName Devbin { [System.IO.File]::WriteAllText($OutFile, $global:DevbinTestBody) } -ParameterFilter { "$Uri" -like "*/tail-*" }
            $archivePath = Join-Path $fixture.Context.PackagesDir "tail-1.0.0.zip"
            [System.IO.File]::WriteAllText($archivePath, "wrong")
            $actual = Get-FileSha256 -Path $archivePath
            Assert-TestCiFailure -Fixture $fixture -Tools "tail" -Expected "tail の SHA-256 が一致しません (定義: $expected、実際: $actual)"
            Get-TestCiInstalledNames $fixture | Should Be ""
        } finally {
            Remove-Variable -Name DevbinTestBody -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "導入の失敗では、依存する道具も含めて示す" {
        $fixture = New-TestCiFixture
        try {
            $archivePath = Join-Path $fixture.Context.PackagesDir "lib-1.0.0.zip"
            [System.IO.File]::WriteAllText($archivePath, "not a zip")
            $fixture.Packages[0].Sha256 = Get-FileSha256 -Path $archivePath
            Save-TestCatalog -Fixture $fixture
            Assert-TestCiFailure -Fixture $fixture -Tools "app tail" -Expected "lib を導入できません|app を導入できません"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "導入後のファイルが 1 つでも足りなければ失敗にする" {
        $fixture = New-TestCiFixture
        try {
            Add-TestTool -Fixture $fixture -ShortName "pair" -Entries @("pair.exe") -PathDirs @("pair") -DetectFiles @("pair\pair.exe", "pair\second.exe") -Extra @{
                ExtractStrategy = "TargetDirectory"; TargetDirectory = "pair"
            }
            Assert-TestCiFailure -Fixture $fixture -Tools "pair" -Expected "pair の導入後のファイルがありません: pair\second.exe"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "ユーザーの設定を変えない" {
        foreach ($name in @("Sync-ComponentManagerPath", "Set-ComponentEnvVars", "Initialize-DevbinComponentStorage", "Set-DevbinUserEnvironmentValue")) {
            Assert-MockCalled $name -ModuleName Devbin -Times 0 -Exactly -Scope Describe
        }
    }
}

Describe "Install-CiTools.ps1" {

    # subscripts を一時ディレクトリへ複製し、別のプロセスで実行します。環境変数は、このプロセスの分だけを変えて元に戻します。
    # 戻り値: ExitCode / Text (標準出力)
    function Invoke-TestCiScript {
        param([hashtable]$Fixture, [string]$Tools, [hashtable]$Environment)

        $names = @("GITHUB_ACTIONS", "GITHUB_PATH", "GITHUB_ENV", "RUNNER_TEMP")
        $saved = @{}
        foreach ($name in $names) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
        try {
            foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $Environment[$name]) }
            $scriptPath = Join-Path $Fixture.Context.SubscriptsDir "Install-CiTools.ps1"
            $lines = & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $scriptPath -Tools $Tools
            return @{ ExitCode = $LASTEXITCODE; Text = ($lines -join "`n") }
        } finally {
            foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }
    }

    function New-TestCiScriptFixture {
        $fixture = New-TestCiFixture
        foreach ($name in @("Devbin", "Install-CiTools.ps1")) {
            Copy-Item -Path (Join-Path (Get-DevbinSubscriptsDir) $name) -Destination $fixture.Context.SubscriptsDir -Recurse
        }
        $fixture.Environment = @{ GITHUB_ACTIONS = "true"; GITHUB_PATH = $fixture.PathFile; GITHUB_ENV = $fixture.EnvFile; RUNNER_TEMP = (Join-Path $fixture.Root "runner") }
        return $fixture
    }

    It "GitHub Actions 以外では、何も変えずに終了コード 1 で終わる" {
        $fixture = New-TestCiScriptFixture
        try {
            foreach ($name in @("GITHUB_ACTIONS", "GITHUB_PATH", "GITHUB_ENV", "RUNNER_TEMP")) {
                $environment = $fixture.Environment.Clone()
                $environment.Remove($name)
                $run = Invoke-TestCiScript -Fixture $fixture -Tools "tail" -Environment $environment
                $run.ExitCode | Should Be 1
                $run.Text | Should Match "Manage-Bin\.cmd"
                $run.Text | Should Not Match "::error::"
            }
            (Test-Path $fixture.Context.InstallDir) | Should Be $false
            (Get-Item $fixture.PathFile).Length | Should Be 0
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "RUNNER_TEMP の devbin-win\bin へ導入し、成功すれば 0、失敗すれば 1 を返す" {
        $fixture = New-TestCiScriptFixture
        try {
            $run = Invoke-TestCiScript -Fixture $fixture -Tools "tailx" -Environment $fixture.Environment
            $run.ExitCode | Should Be 1
            $run.Text | Should Match "::error::packages\.psd1 .*: tailx"
            (Get-Item $fixture.PathFile).Length | Should Be 0

            $run = Invoke-TestCiScript -Fixture $fixture -Tools "tail`npair" -Environment $fixture.Environment
            $run.ExitCode | Should Be 0
            $run.Text | Should Match "  tail  1\.0\.0"
            Get-TestCiPathText $fixture | Should Be "tail\bin,pair,."
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "action.yml が、入力を環境変数で渡して Install-CiTools.ps1 を呼び出す" {
        $action = [System.IO.File]::ReadAllText((Join-Path (Get-DevbinRepoRoot) "action.yml"))
        $action | Should Match 'using: composite'
        $action | Should Match 'shell: powershell'
        $action | Should Match 'DEVBIN_CI_TOOLS: \$\{\{ inputs\.tools \}\}'
        $action | Should Match 'subscripts\\Install-CiTools\.ps1" -Tools \$env:DEVBIN_CI_TOOLS'
        # run の中に式を直接書くと、入力の値がスクリプトとして解釈されます。
        ($action.Substring($action.IndexOf("run: |")) -match '\$\{\{') | Should Be $false
    }
}

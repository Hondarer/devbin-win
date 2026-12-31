# TestHelpers.ps1
# テスト共通のモジュールインポートおよび一時ディレクトリ管理ヘルパー

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:SubscriptsDir = Join-Path $script:RepoRoot "subscripts"

# InModuleScope スコープ内からの参照を可能にするための環境変数を設定します (現在のプロセス内でのみ有効)。
$env:DEVBIN_TESTS_DIR = $PSScriptRoot

function Import-DevbinModules {
    Import-Module (Join-Path $script:SubscriptsDir "Devbin") -Force -ErrorAction Stop

    # テストが、実行した人の環境変数を読み書きしないようにします。
    # データの保存先の環境変数は、テストの一時ディレクトリではなく、実際の保存先を基準に設定と解除を行うためです。
    # 読み書きを伴うテストでは、呼び出し元の処理か、次の 2 つの関数を Mock で置き換えます。
    & (Get-Module Devbin) {
        function script:Get-DevbinUserEnvironmentValue { param([string]$Name) return $null }
        function script:Set-DevbinUserEnvironmentValue {
            param([string]$Name, [string]$Value)
            throw "テストでは、ユーザーの環境変数を変更できません: $Name"
        }
    }
}

function Get-DevbinSubscriptsDir {
    return $script:SubscriptsDir
}

function Get-DevbinRepoRoot {
    return $script:RepoRoot
}

# テスト専用の一時ディレクトリを作成します (呼び出し側で Remove-TestDirectory により破棄)。
function New-TestDirectory {
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ("devbin-test-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $path -Force | Out-Null
    return $path
}

function Remove-TestDirectory {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    $tempRoot = [System.IO.Path]::GetTempPath()
    # 一時ディレクトリ外のファイル削除を防止するため、絶対パスを検証した上で削除します。
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    if (-not $fullPath.StartsWith([System.IO.Path]::GetFullPath($tempRoot), [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove a directory outside the temp area: $fullPath"
    }
    if (Test-Path $fullPath) {
        Remove-Item $fullPath -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 値を文字コードの順に並べ、「,」でつなぎます。一覧を比べるときに使います。
# Sort-Object の並びは PowerShell の版と文化によって変わるため (node.exe と node_modules など)、期待値との比較には使いません。
function Join-SortedText {
    param([Parameter(ValueFromPipeline = $true)][string]$Value)

    begin { $values = New-Object 'System.Collections.Generic.List[string]' }
    process { $values.Add($Value) }
    end {
        $values.Sort([StringComparer]::Ordinal)
        return ($values -join ",")
    }
}

# 利用者が作るリンクの代わりに、ディレクトリへのリンクを作ります。Windows では、権限が要らないジャンクションにします。
function New-TestDirectoryLink {
    param([string]$Path, [string]$Target)

    New-Item -ItemType Directory -Path (Split-Path $Path -Parent) -Force | Out-Null
    $linkType = if ($env:OS -eq "Windows_NT") { "Junction" } else { "SymbolicLink" }
    New-Item -ItemType $linkType -Path $Path -Value $Target | Out-Null
}

# テスト用のパッケージ定義ハッシュテーブルを生成します。
function New-TestPackage {
    param(
        [string]$ShortName,
        [string]$Version = "1.0.0",
        [string[]]$DependsOn = @(),
        [string[]]$PathDirs = @(),
        [string[]]$DetectFiles = @(),
        [hashtable]$Extra = @{}
    )

    $package = @{
        Name = $ShortName
        ShortName = $ShortName
        Version = $Version
        ArchivePattern = "$ShortName.*\.zip$"
        ExtractStrategy = "Standard"
        DependsOn = $DependsOn
        PathDirs = $PathDirs
        EnvVars = @{}
        DetectFiles = $DetectFiles
    }
    foreach ($key in $Extra.Keys) {
        $package[$key] = $Extra[$key]
    }
    return $package
}

# コンポーネント情報からテスト用のインストール済みマニフェストを生成します。
function New-TestManifest {
    param(
        [hashtable]$Components = @{}
    )

    $manifest = @{
        version = 1
        components = @{}
    }
    foreach ($shortName in $Components.Keys) {
        $manifest.components[$shortName] = $Components[$shortName]
    }
    return $manifest
}

function New-TestManifestEntry {
    param(
        [string]$Version = "1.0.0",
        [string]$ArchiveFile = "(test)",
        [string[]]$Files = @(),
        [string[]]$PathDirs = @(),
        [hashtable]$EnvVars = @{}
    )

    return @{
        version = $Version
        archiveFile = $ArchiveFile
        files = $Files
        pathDirs = $PathDirs
        envVars = $EnvVars
        installedAt = "2026-01-01T00:00:00Z"
    }
}

# テスト用の ZIP アーカイブを生成します (指定の相対パスにファイルを作成して圧縮)。末尾が「\」の項目は、空のフォルダーにします。
function New-TestArchive {
    param(
        [string]$Path,
        [string[]]$Entries
    )

    $stagingDir = New-TestDirectory
    try {
        foreach ($entry in $Entries) {
            $full = Join-Path $stagingDir $entry
            if ($entry.EndsWith("\")) {
                New-Item -ItemType Directory -Path $full -Force | Out-Null
                continue
            }
            $parent = Split-Path $full -Parent
            if ($parent -and -not (Test-Path $parent)) {
                New-Item -ItemType Directory -Path $parent -Force | Out-Null
            }
            Set-Content -LiteralPath $full -Value $entry -Encoding ASCII
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory($stagingDir, $Path)
    } finally {
        Remove-TestDirectory -Path $stagingDir
    }
}

# 標準出力と標準エラーへ 1 行ずつ書き、環境変数 DEVBIN_TEST_EXIT_CODE の終了コードを返すコマンドを作ります。
# DEVBIN_TEST_CREATE_FILE があれば、そのファイルを作ります (複数は | で区切ります)。python.exe の代わりにも使えるよう、-c はソースの展開の結果だけをまね、-m pip download は何もせずに成功します。
function New-TestConsoleCommand {
    param([string]$Path)

    if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        # 同じセッションで何度でも作れるよう、クラス名を毎回変えます。
        $className = "DevbinTestCommand" + [Guid]::NewGuid().ToString("N")
        Add-Type -OutputType ConsoleApplication -OutputAssembly $Path -TypeDefinition @"
public static class $className {
    public static int Main(string[] args) {
        if (args.Length > 3 && args[0] == "-c") {
            System.IO.Directory.CreateDirectory(System.IO.Path.Combine(args[3], "pip-1", "src"));
            return 0;
        }
        if (args.Length > 2 && args[2] == "download") { return 0; }
        System.Console.WriteLine("stdout line");
        System.Console.Error.WriteLine("stderr line");
        string file = System.Environment.GetEnvironmentVariable("DEVBIN_TEST_CREATE_FILE");
        foreach (string path in (file ?? "").Split(new char[] { '|' }, System.StringSplitOptions.RemoveEmptyEntries)) {
            System.IO.Directory.CreateDirectory(System.IO.Path.GetDirectoryName(path));
            System.IO.File.WriteAllText(path, "x");
        }
        return int.Parse(System.Environment.GetEnvironmentVariable("DEVBIN_TEST_EXIT_CODE"));
    }
}
"@
    } else {
        $lines = @(
            '#!/bin/sh'
            'if [ "$1" = -c ]; then mkdir -p "$4/pip-1/src"; exit 0; fi'
            'if [ "$3" = download ]; then exit 0; fi'
            'echo "stdout line"; echo "stderr line" >&2'
            'IFS="|"; for f in $DEVBIN_TEST_CREATE_FILE; do mkdir -p "$(dirname "$f")"; echo x > "$f"; done'
            'exit $DEVBIN_TEST_EXIT_CODE'
        )
        [System.IO.File]::WriteAllText($Path, ($lines -join "`n") + "`n")
        & chmod +x $Path
    }
}

# powershell.exe がない環境では、実行中の PowerShell で代えます。戻り値: 代えた場合 $true
function Enable-TestPowerShellCommand {
    if (Get-Command powershell.exe -ErrorAction SilentlyContinue) { return $false }
    $global:DevbinTestHostPath = (Get-Process -Id $PID).Path
    function global:powershell.exe { & $global:DevbinTestHostPath -NoProfile @args }
    return $true
}

function Disable-TestPowerShellCommand {
    Remove-Item -Path Function:\powershell.exe -ErrorAction SilentlyContinue
    Remove-Variable -Name DevbinTestHostPath -Scope Global -ErrorAction SilentlyContinue
}

# 画面の状態を作り、操作計画の作成と適用、画面の更新までを、画面の操作と同じ順に行います。
function Invoke-TestMenuApply {
    param([hashtable]$State)
    $global:DevbinTestState = $State
    return InModuleScope Devbin {
        $state = $global:DevbinTestState
        $plan = New-ComponentChangePlan -Packages $state.Packages -Items $state.Items -Checked $state.Checked -Reinstall $state.Reinstall `
            -Statuses $state.Statuses -Manifest $state.Manifest -InstallDir $state.InstallDir -PackagesDir $state.PackagesDir -DisableReasons $state.DisableReasons
        $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $state.Packages -InstallDir $state.InstallDir -ScriptDir $state.ScriptDir -Manifest $state.Manifest
        Update-MenuStatuses -State $state -Plan $plan -Outcome $outcome
        $outcome
    }
}

function New-TestMenuState {
    param([hashtable]$Fixture)
    $global:DevbinTestFixture = $Fixture
    return InModuleScope Devbin {
        $fixture = $global:DevbinTestFixture
        Initialize-MenuState -Packages $fixture.Packages -Manifest $fixture.Manifest -InstallDir $fixture.InstallDir -ScriptDir (Join-Path $fixture.InstallDir "subscripts")
    }
}

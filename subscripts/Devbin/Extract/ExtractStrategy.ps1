# ExtractStrategy.ps1
# パッケージ定義の ExtractStrategy に応じた抽出処理のディスパッチ

# パッケージ定義に基づく抽出処理のディスパッチおよび事後スクリプト (PostSetupScript) の実行
function Invoke-ExtractStrategy {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$PackageConfig,

        [Parameter(Mandatory=$false)]
        [string]$ArchiveFile = "",

        [Parameter(Mandatory)]
        [string]$BinDir,

        [Parameter(Mandatory)]
        [string]$ScriptDir,

        [string]$PackagesDir = "",

        [array]$Packages = @(),

        [string]$TempDir = "",

        # 呼び出し元へ、画面に示す失敗の理由を返します (FailureMessage)。展開した後の処理の失敗と、SHA-256 の不一致に設定します。
        # SHA-256 の不一致では、定義の値と実際の値も返します (SourceFailure)。
        [hashtable]$Outcome = @{}
    )

    # 一時ディレクトリは実行ごとに分離 (呼び出し元から指定された場合はそれを優先)
    $ownsTempDir = [string]::IsNullOrWhiteSpace($TempDir)
    if ($ownsTempDir) {
        $TempDir = New-DevbinTempDirectory -Prefix "devbin-extract"
    } elseif (-not [System.IO.Path]::IsPathRooted($TempDir)) {
        $TempDir = [System.IO.Path]::GetFullPath($TempDir)
    }

    $strategy = $PackageConfig.ExtractStrategy

    Write-Host "  Extracting $($PackageConfig.Name) using $strategy strategy..."

    $targetPath = $null

    try {
        # 準備の後にファイルが変わった場合に備え、展開や実行の直前にも、定義の SHA-256 と照合します。
        $mismatch = Get-PackageArchiveMismatch -PackageConfig $PackageConfig -ArchiveFile $ArchiveFile
        if ($mismatch) {
            $Outcome.SourceFailure = $mismatch
            $Outcome.FailureMessage = "$(Split-Path $ArchiveFile -Leaf) の $($mismatch.Message)"
            throw $Outcome.FailureMessage
        }

        switch ($strategy) {
            "Standard" {
                Invoke-StandardExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir | Out-Null
            }
            "Subdirectory" {
                Invoke-SubdirectoryExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir -ExtractPath $PackageConfig.ExtractPath -FilePattern $PackageConfig.FilePattern -RenameFiles $PackageConfig.RenameFiles | Out-Null
            }
            "SubdirectoryToTarget" {
                Invoke-SubdirectoryToTargetExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir -ExtractPath $PackageConfig.ExtractPath -TargetDirectory $PackageConfig.TargetDirectory | Out-Null
            }
            "VersionNormalized" {
                $targetPath = Invoke-VersionNormalizedExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir -VersionPattern $PackageConfig.VersionPattern -TargetDirectory $PackageConfig.TargetDirectory
            }
            "TargetDirectory" {
                $targetPath = Invoke-TargetDirectoryExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir -Config $PackageConfig
            }
            "JarWithWrapper" {
                if (-not (Invoke-JarWithWrapperExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -Config $PackageConfig)) { return $false }
            }
            "SingleExecutable" {
                Invoke-SingleExecutableExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -Config $PackageConfig | Out-Null
            }
            "NativeInstaller" {
                Invoke-NativeInstallerExtract -ArchiveFile $ArchiveFile -TempDir $TempDir -Config $PackageConfig | Out-Null
            }
            "MsiExtract" {
                Invoke-MsiExtractExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir -Config $PackageConfig | Out-Null
            }
            "MsiInstall" {
                Invoke-MsiInstallExtract -ArchiveFile $ArchiveFile -TempDir $TempDir -Config $PackageConfig | Out-Null
            }
            "BurnMsiExtract" {
                Invoke-BurnMsiExtractExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir -Config $PackageConfig | Out-Null
            }
            "SelfExtractingArchive" {
                $targetPath = Invoke-SelfExtractingArchiveExtract `
                    -ArchiveFile $ArchiveFile `
                    -BinDir $BinDir `
                    -Config $PackageConfig `
                    -ScriptDir $ScriptDir
            }
            "InnoSetup" {
                $targetPath = Invoke-InnoSetupExtract -ArchiveFile $ArchiveFile -BinDir $BinDir -TempDir $TempDir -Config $PackageConfig
            }
            "VSBuildTools" {
                return Invoke-VSBuildToolsExtract -BinDir $BinDir -ScriptDir $ScriptDir -Config $PackageConfig
            }
            "PipInstall" {
                return Invoke-PipInstallStrategy -BinDir $BinDir -Config $PackageConfig -PackagesDir $PackagesDir -Packages $Packages -Outcome $Outcome
            }
            "NpmInstall" {
                return Invoke-NpmInstallStrategy -BinDir $BinDir -Config $PackageConfig -PackagesDir $PackagesDir -Outcome $Outcome
            }
            default {
                Write-Host "    Unknown strategy: $strategy" -ForegroundColor Red
                return $false
            }
        }

        # 事後スクリプト (PostSetupScript) の実行。0 以外の終了コードは、部品を使えない失敗として扱います。
        # PowerShell スクリプト (.ps1) はセッション汚染や exit による呼び出し元終了を防ぐため別プロセスで起動
        if ($PackageConfig.PostSetupScript) {
            $scriptTargetPath = if ($targetPath) { $targetPath } else { $BinDir }
            $scriptPath = Join-Path $ScriptDir "config\templates\$($PackageConfig.PostSetupScript)"
            if (Test-Path $scriptPath) {
                Write-Host "    Running post-setup script: $($PackageConfig.PostSetupScript)"
                $command = @{ FilePath = $scriptPath; ArgumentList = @("-TargetPath", $scriptTargetPath) }
                if ([System.IO.Path]::GetExtension($scriptPath) -ieq ".ps1") {
                    $command = @{ FilePath = "powershell.exe"; ArgumentList = @("-ExecutionPolicy", "Bypass", "-File", $scriptPath, "-TargetPath", $scriptTargetPath) }
                }
                $exitCode = Invoke-ExternalCommand @command
                if ($exitCode -ne 0) {
                    $Outcome.FailureMessage = "導入後の設定のスクリプト ($($PackageConfig.PostSetupScript)) が失敗しました (終了コード $exitCode)。原因を取り除いてから、もう一度適用してください"
                    throw "Post-setup script failed with exit code ${exitCode}: $($PackageConfig.PostSetupScript)"
                }
            } else {
                Write-Host "    Warning: Post-setup script not found: $scriptPath" -ForegroundColor Yellow
            }
        }

        Write-Host "    $($PackageConfig.Name) extraction completed."
        return $true
    }
    catch {
        Write-Host "    Error: Failed to extract $($PackageConfig.Name)" -ForegroundColor Red
        Write-Host "    $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
    finally {
        # 自関数内で作成した一時ディレクトリは、処理の成否に関わらず確実に削除
        if ($ownsTempDir) {
            Remove-DevbinTempDirectory -Path $TempDir
        }
    }
}

# アーカイブを一時ディレクトリへ展開し、部品のファイルを置く場所 (絶対パス) の一覧を求めます。導入先には何も置きません。
# 導入と同じ抽出戦略の処理を、ファイルを置く直前 (Assert-ComponentPlacementPaths) で止めるため、実際に置く場所と一致します。
# 一覧を求められない場合は、何も返しません。導入先へ別のプログラムが直接書き込む戦略 (自己解凍、pip、npm など) は、展開せずに終わります。
# BurnMsiExtract は、最初の MSI のファイルだけを返します。
function Get-ArchivePlacementPaths {
    param(
        [hashtable]$PackageConfig,
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$ScriptDir
    )

    $strategies = @("Standard", "Subdirectory", "SubdirectoryToTarget", "VersionNormalized", "TargetDirectory",
        "JarWithWrapper", "SingleExecutable", "MsiExtract", "BurnMsiExtract", "InnoSetup")
    if (-not $ArchiveFile -or $strategies -notcontains [string]$PackageConfig.ExtractStrategy) { return }

    Write-Host "  bin の中にリンクがあるため、配布物の中を確かめています: $($PackageConfig.Name)"
    $preview = @{ Paths = @() }
    $script:ComponentPlacementPreview = $preview
    try {
        # 途中で止めることによる失敗の表示を出しません。
        Invoke-ExtractStrategy -PackageConfig $PackageConfig -ArchiveFile $ArchiveFile -BinDir $BinDir -ScriptDir $ScriptDir 6>$null | Out-Null
    } finally {
        $script:ComponentPlacementPreview = $null
    }
    return $preview.Paths
}

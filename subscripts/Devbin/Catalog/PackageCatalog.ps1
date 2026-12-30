# PackageCatalog.ps1
# パッケージ定義 (カタログ) の読み込みおよび整合性検証

$script:DevbinRequiredPackageKeys = @(
    "Name", "ShortName", "Version", "ArchivePattern",
    "ExtractStrategy", "DependsOn", "PathDirs", "EnvVars", "DetectFiles"
)

# 指定された ShortName に一致するパッケージ設定を取得
function Get-PackageByShortName {
    param(
        [string]$ShortName,
        [array]$Packages
    )

    foreach ($package in $Packages) {
        if ($package.ShortName -eq $ShortName) {
            return $package
        }
    }
    return $null
}

# 配布物の SHA-256 の定義を検証し、検出されたエラー一覧を返却
# DownloadUrl がある部品には、Sha256 と、照合しない理由 (Sha256Exempt) のどちらか一方が必要です。
function Test-PackageSha256Definition {
    param([hashtable]$Package)

    $shortName = [string]$Package.ShortName
    $hasSha256 = $Package.ContainsKey("Sha256")
    $hasExempt = $Package.ContainsKey("Sha256Exempt")

    if (-not $hasSha256 -and -not $hasExempt -and -not [string]::IsNullOrWhiteSpace([string]$Package.DownloadUrl)) {
        "DownloadUrl の配布物の Sha256 がありません: $shortName (Update-PackageSha256.ps1 で値を書いてください)"
    }
    if ($hasSha256 -and $hasExempt) {
        "Sha256 と Sha256Exempt の両方が指定されています: $shortName"
    }
    if ($hasSha256 -and -not (Test-Sha256Text -Value ([string]$Package.Sha256))) {
        "Sha256 が 64 桁の 16 進数ではありません: $shortName"
    }
    if ($hasExempt -and [string]::IsNullOrWhiteSpace([string]$Package.Sha256Exempt)) {
        "Sha256Exempt の理由が空です: $shortName"
    }
}

# パッケージ定義の改訂番号を取得 (Revision が未定義の場合は 0)
function Get-PackageRevision {
    param([hashtable]$PackageConfig)

    if ($PackageConfig.ContainsKey("Revision")) {
        return [int]$PackageConfig.Revision
    }
    return 0
}

# パッケージ定義群の整合性を検証し、検出されたエラー一覧を返却
# 検証項目: 必須プロパティの有無、ShortName の重複、配布物の SHA-256 の定義、Revision の値、未定義の依存パッケージ、循環依存
function Test-PackageCatalog {
    param([array]$Packages)

    $errors = @()
    $seen = @{}

    foreach ($package in $Packages) {
        $shortName = if ($package.ContainsKey("ShortName")) { [string]$package.ShortName } else { "" }
        if ([string]::IsNullOrWhiteSpace($shortName)) {
            $errors += "ShortName が指定されていないパッケージ定義があります"
            continue
        }

        foreach ($key in $script:DevbinRequiredPackageKeys) {
            if (-not $package.ContainsKey($key)) {
                $errors += "必須プロパティが存在しません: $shortName の $key"
            }
        }

        if ($seen.ContainsKey($shortName)) {
            $errors += "ShortName が重複しています: $shortName"
        }
        $seen[$shortName] = $true

        $errors += @(Test-PackageSha256Definition -Package $package)
        if ($package.ContainsKey("Revision") -and -not ($package.Revision -is [int] -and $package.Revision -ge 0)) {
            $errors += "Revision は 0 以上の整数で指定してください: $shortName の $($package.Revision)"
        }
    }

    $shortNames = @($Packages | ForEach-Object { [string]$_.ShortName } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $resolution = Resolve-DependencyOrder -ShortNames $shortNames -Packages $Packages
    if (-not $resolution.Success) {
        $errors += $resolution.Errors
    }

    return @($errors)
}

# パッケージ定義ファイルを読み込み、整合性検証結果とあわせて返却
# 戻り値: Success (ブール値) / Packages (配列) / Errors (エラーメッセージ配列) を含むオブジェクト
function Import-PackageCatalog {
    param(
        [string]$Path,
        [switch]$SkipValidation
    )

    try {
        $data = Import-DevbinDataFile -Path $Path
    } catch {
        return [PSCustomObject]@{
            Success  = $false
            Packages = @()
            Errors   = @($_.Exception.Message)
        }
    }

    if (-not ($data -is [hashtable]) -or -not $data.ContainsKey("Packages")) {
        return [PSCustomObject]@{
            Success  = $false
            Packages = @()
            Errors   = @("パッケージ定義に Packages が存在しません: $Path")
        }
    }

    $packages = @($data.Packages)
    $errors = if ($SkipValidation) { @() } else { @(Test-PackageCatalog -Packages $packages) }

    return [PSCustomObject]@{
        Success  = ($errors.Count -eq 0)
        Packages = $packages
        Errors   = @($errors)
    }
}

# パッケージの展開先ディレクトリ名を取得 (TargetDirectory が未定義の場合は ShortName を適用)
function Get-PackageTargetDirectory {
    param([hashtable]$PackageConfig)

    if ($PackageConfig.ContainsKey("TargetDirectory") -and -not [string]::IsNullOrWhiteSpace([string]$PackageConfig.TargetDirectory)) {
        return [string]$PackageConfig.TargetDirectory
    }
    return [string]$PackageConfig.ShortName
}

# Python の展開先ディレクトリを InstallDir 配下の絶対パスとして取得
# パッケージ定義の TargetDirectory を参照することで、バージョン更新時の修正箇所を集約
function Get-PythonDirectory {
    param(
        [array]$Packages,
        [string]$InstallDir,
        [string]$ShortName = "python"
    )

    $package = Get-PackageByShortName -ShortName $ShortName -Packages $Packages
    if (-not $package) {
        return ""
    }

    return (Join-Path $InstallDir (Get-PackageTargetDirectory -PackageConfig $package))
}

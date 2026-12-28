# VsBuildToolsDownload.ps1
# Visual Studio Build Tools の定義解析およびダウンロード実行

# VSBuildTools 戦略のパッケージ定義から Setup-VSBT.ps1 実行用のパラメーターハッシュテーブルを構築
function Get-VsBuildToolsParameters {
    param([hashtable]$PackageConfig)

    if (-not $PackageConfig.ContainsKey("VSBTConfig")) {
        throw "VSBTConfig が定義されていません: $($PackageConfig.ShortName)"
    }

    $config = $PackageConfig.VSBTConfig
    return @{
        MSVCVersion = $config.MSVCVersion
        SDKVersion  = $config.SDKVersion
        Target      = $config.Target
        HostArch    = $config.HostArch
    }
}

# Setup-VSBT.ps1 をダウンロード専用モード (-DownloadOnly) で実行
# 戻り値: Success / Skipped / Message を持つ結果オブジェクト
function Invoke-VsBuildToolsDownload {
    param(
        [hashtable]$PackageConfig,
        [string]$SubscriptsDir
    )

    if (-not $PackageConfig) {
        return [PSCustomObject]@{
            Success = $true
            Skipped = $true
            Message = "VSBuildTools の対象がありません"
        }
    }

    $vsbtScript = Join-Path $SubscriptsDir "Setup-VSBT.ps1"
    if (-not (Test-Path $vsbtScript)) {
        return [PSCustomObject]@{
            Success = $false
            Skipped = $false
            Message = "Setup-VSBT.ps1 が見つかりません: $vsbtScript"
        }
    }

    try {
        $parameters = Get-VsBuildToolsParameters -PackageConfig $PackageConfig
    } catch {
        return [PSCustomObject]@{
            Success = $false
            Skipped = $false
            Message = $_.Exception.Message
        }
    }

    # 既定値は相対パスのため、実行したフォルダーによらず、導入の処理と同じ場所を渡します。
    $parameters.DownloadsPath = Join-Path (Split-Path -Parent $SubscriptsDir) "packages\vsbt"
    $parameters.DownloadOnly = $true
    $parameters.AcceptLicense = $true
    $parameters.SkipDevbinModuleImport = $true

    Write-Host "Executing Setup-VSBT.ps1 with parameters:"
    Write-Host "  MSVCVersion: $($parameters.MSVCVersion)"
    Write-Host "  SDKVersion: $($parameters.SDKVersion)"
    Write-Host "  Target: $($parameters.Target)"
    Write-Host "  HostArch: $($parameters.HostArch)"
    Write-Host ""

    $exitCode = Invoke-VsBuildToolsScript -ScriptPath $vsbtScript -Parameters $parameters

    if ($exitCode -ne 0) {
        return [PSCustomObject]@{
            Success = $false
            Skipped = $false
            Message = "Setup-VSBT.ps1 が終了コード $exitCode で終了しました"
        }
    }

    return [PSCustomObject]@{
        Success = $true
        Skipped = $false
        Message = "Visual Studio Build Tools を取得しました"
    }
}

# Setup-VSBT.ps1 を実行し、出力を画面へ送って、終了コードだけを返します。
# Setup-VSBT.ps1 は成功すると終了コードを設定しないため、以前のコマンドの終了コードで判定しないよう、先に 0 にします。
function Invoke-VsBuildToolsScript {
    param(
        [string]$ScriptPath,
        [hashtable]$Parameters
    )

    $global:LASTEXITCODE = 0
    & $ScriptPath @Parameters | Out-Host
    return $LASTEXITCODE
}

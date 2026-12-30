# PackageAcquisition.ps1
# パッケージ資材取得処理の統合エントリーポイント
#
# 対象パッケージの絞り込み、ダウンロード、検証、および旧資材の整理を一元管理します。
# 外部取得スクリプト (Get-Packages.ps1) およびインストール中の不足資材取得処理から共通利用されます。

# pip wheel キャッシュの取得要否を判定
# 対象が絞り込まれている場合は、Python 関連パッケージが含まれる場合のみ取得
function Test-ShouldAcquirePipWheels {
    param(
        [array]$TargetPackages,
        [string[]]$RequestedShortNames = @()
    )

    if (-not $RequestedShortNames -or @($RequestedShortNames).Count -eq 0) {
        return $true
    }

    $pipRelated = @("python", "get-pip")
    $targetShortNames = @($TargetPackages | ForEach-Object { [string]$_.ShortName })

    foreach ($shortName in $targetShortNames) {
        if ($pipRelated -contains $shortName) {
            return $true
        }
    }

    # PipInstall 戦略のパッケージが対象に含まれる場合は取得対象と判定
    foreach ($package in $TargetPackages) {
        if ([string]$package.ExtractStrategy -eq "PipInstall") {
            return $true
        }
    }

    return $false
}

# パッケージ定義から、ShortNames に含まれない pip の部品を除外
# wheel の保存先は 1 つで、取得のたびに一式を置き換えます。Invoke-PackageAcquisition へ渡す一覧をこの関数で絞ると、
# 導入する部品の wheel だけを、互いに消し合わずに取得できます。CI の導入で使います。
function Select-PackagesForPipAcquisition {
    param(
        [array]$Packages,
        [string[]]$ShortNames = @()
    )

    return @($Packages | Where-Object { [string]$_.ExtractStrategy -ne "PipInstall" -or $ShortNames -contains [string]$_.ShortName })
}

# パッケージ資材の取得処理を実行 (アーカイブ、VSBT、npm キャッシュ、pip wheel)
# 戻り値: Success / Messages / FailedShortNames / Failures を持つ結果オブジェクト
#   Failures : アーカイブを取得できなかった部品ごとの理由 (New-PackageSourceFailure のオブジェクト)
function Invoke-PackageAcquisition {
    param(
        [array]$Packages,
        [PSCustomObject]$Context,
        [string[]]$ShortNames = @(),
        [switch]$Force,
        [switch]$AllowOfflineAcquisition
    )

    $messages = @()
    $failedShortNames = @()
    $failures = @()
    $success = $true

    if ($Context -and (Test-DevbinOfflineMode -PackagesDir $Context.PackagesDir) -and -not $AllowOfflineAcquisition) {
        return [PSCustomObject]@{
            Success          = $false
            Messages         = @("packages\OFFLINE があるため、パッケージの取得はしません")
            FailedShortNames = @()
            Failures         = @()
        }
    }

    try {
        $targetPackages = Select-TargetPackages -Packages $Packages -ShortNames $ShortNames
    } catch {
        return [PSCustomObject]@{
            Success          = $false
            Messages         = @($_.Exception.Message)
            FailedShortNames = @()
            Failures         = @()
        }
    }

    if (-not (Test-Path $Context.PackagesDir)) {
        Write-Host "Creating packages directory..."
        New-Item -ItemType Directory -Path $Context.PackagesDir -Force | Out-Null
    }

    $vsbtPackage = $targetPackages | Where-Object { $_.ExtractStrategy -eq "VSBuildTools" } | Select-Object -First 1
    $npmInstallPackages = @($targetPackages | Where-Object { $_.ExtractStrategy -eq "NpmInstall" })
    $pipInstallPackages = @($targetPackages | Where-Object { $_.ExtractStrategy -eq "PipInstall" })
    $archiveTargets = @(Get-ArchiveDownloadTargets -Packages $targetPackages)

    if ($archiveTargets.Count -eq 0 -and -not $vsbtPackage -and
        $npmInstallPackages.Count -eq 0 -and $pipInstallPackages.Count -eq 0) {
        return [PSCustomObject]@{
            Success          = $false
            Messages         = @("取得対象が見つかりません")
            FailedShortNames = @()
            Failures         = @()
        }
    }

    # Visual Studio Build Tools のダウンロード
    if ($vsbtPackage) {
        Write-Host ""
        Write-Host "=== Visual Studio Build Tools Download ===" -ForegroundColor Cyan
        Write-Host ""

        $vsbtResult = Invoke-VsBuildToolsDownload -PackageConfig $vsbtPackage -SubscriptsDir $Context.SubscriptsDir
        $messages += $vsbtResult.Message
        if (-not $vsbtResult.Success) {
            $success = $false
            $failedShortNames += [string]$vsbtPackage.ShortName
        }
        Write-Host ""
    }

    # 一般アーカイブパッケージのダウンロード
    if ($archiveTargets.Count -gt 0) {
        Write-Host "=== File Download Started ==="
        Write-Host "Downloading files to packages directory."
        if ($ShortNames -and @($ShortNames).Count -gt 0) {
            Write-Host "Selected packages: $((@($targetPackages | ForEach-Object { $_.ShortName })) -join ', ')"
        }
        Write-Host "Total packages: $($archiveTargets.Count)"
        if ($Force) {
            Write-Host "Force download mode: overwriting existing files." -ForegroundColor Yellow
        }

        $archiveResult = Invoke-ArchiveDownload -Targets $archiveTargets -PackagesDir $Context.PackagesDir -Force:$Force

        Write-Host ""
        Write-Host "Download Summary:"
        Write-Host "Success: $($archiveResult.SuccessCount) / $($archiveResult.TotalCount)"

        if ($archiveResult.Success) {
            Write-Host ""
            Write-Host "All files downloaded successfully." -ForegroundColor Green
            Write-Host ""
            Write-Host "Unblocking downloaded files..."
            Unblock-PackageFiles -PackagesDir $Context.PackagesDir
            $messages += "アーカイブを $($archiveResult.SuccessCount) 件取得しました"
        } else {
            $success = $false
            $failedShortNames += $archiveResult.FailedShortNames
            $failures += @($archiveResult.Failures | Where-Object { $_ })
            $messages += "アーカイブの取得に失敗しました: $($archiveResult.FailedShortNames -join ', ')"
            Write-Host ""
            Write-Host "$($archiveResult.TotalCount - $archiveResult.SuccessCount) file(s) failed to download." -ForegroundColor Yellow
            Write-Host "既存の資材はそのまま残しています。ネットワークを確認して再実行してください。"
        }
    }

    # npm オフラインキャッシュの構築
    if ($npmInstallPackages.Count -gt 0) {
        Write-Host ""
        Write-Host "=== npm Cache Download ===" -ForegroundColor Cyan
        Write-Host ""

        $npmResult = Invoke-NpmCacheDownload -NpmInstallPackages $npmInstallPackages -PackagesDir $Context.PackagesDir -Force:$Force
        $messages += $npmResult.Message
        if (-not $npmResult.Success) {
            $success = $false
            $failedShortNames += $npmResult.FailedShortNames
            Write-Host $npmResult.Message -ForegroundColor Yellow
        } else {
            Write-Host $npmResult.Message
        }
    }

    # pip wheel キャッシュのダウンロード
    # 共有キャッシュを現行カタログ一式へ置き換えるため、対象が一部でもカタログ全体の PipInstall を取得する
    # 一部だけでよい場合は、呼び出し元が Select-PackagesForPipAcquisition で Packages を絞る
    if (Test-ShouldAcquirePipWheels -TargetPackages $targetPackages -RequestedShortNames $ShortNames) {
        Write-Host ""
        Write-Host "=== Pip Wheel Download ===" -ForegroundColor Cyan
        Write-Host ""

        $catalogPipInstallPackages = @($Packages | Where-Object { [string]$_.ExtractStrategy -eq "PipInstall" })
        $pipResult = Invoke-PipWheelDownload `
            -Packages $Packages `
            -PipInstallPackages $catalogPipInstallPackages `
            -DestinationDir $Context.PipPackagesDir `
            -IncludeCorePackages

        $messages += $pipResult.Message
        if ($pipResult.Skipped) {
            Write-Host $pipResult.Message
            Write-Host "Wheel files will be downloaded during installation."
        } elseif ($pipResult.Success) {
            Write-Host $pipResult.Message
        } else {
            $success = $false
            Write-Host $pipResult.Message -ForegroundColor Yellow
        }
    }

    $isPartialSelection = ($ShortNames -and @($ShortNames).Count -gt 0)
    if ($success -and -not $isPartialSelection) {
        Write-Host ""
        Write-Host "=== Unused Package Cleanup ==="
        $keepPaths = @(Get-ManagedPackageKeepRelativePaths -Packages $Packages -PackagesDir $Context.PackagesDir)
        $cleanup = Remove-UnreferencedPackageFiles -PackagesDir $Context.PackagesDir -KeepRelativePaths $keepPaths
        if ($cleanup.RemovedCount -gt 0) {
            $messages += "未使用のパッケージ資材を $($cleanup.RemovedCount) 件削除しました"
        }
    }

    return [PSCustomObject]@{
        Success          = $success
        Messages         = @($messages)
        FailedShortNames = @($failedShortNames | Select-Object -Unique)
        Failures         = @($failures)
    }
}

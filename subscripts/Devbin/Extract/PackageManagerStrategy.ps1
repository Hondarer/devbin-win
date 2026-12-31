# PackageManagerStrategy.ps1
# pip および npm のローカルキャッシュを用いたオフライン導入戦略

# pip の導入の記録のディレクトリ (site-packages の <名前>-<版>.dist-info) の絶対パスを返します。
# PackageName には、markitdown[all]==1.0 のような指定も使えます。省略すると、すべてのパッケージのものを返します。
function Get-PipDistInfoDirectories {
    param(
        [string]$PythonDir,
        [string]$PackageName = ""
    )

    $sitePackages = Join-Path $PythonDir "Lib\site-packages"
    if (-not (Test-Path -LiteralPath $sitePackages -PathType Container)) { return }
    # 追加機能と版の指定は、ディレクトリの名前と別に扱います。
    $normalizedName = Get-NormalizedPipPackageName -Name ($PackageName -split '\[|==', 2)[0]
    foreach ($directory in @(Get-ChildItem -LiteralPath $sitePackages -Filter "*.dist-info" -Directory)) {
        if (-not $normalizedName -or (Get-NormalizedPipPackageName -Name ($directory.Name -split '-')[0]) -eq $normalizedName) {
            Join-Path $sitePackages $directory.Name
        }
    }
}

# ファイルが 1 つもない .dist-info を削除します。pip を実行する前に呼び出します。
# pip は、中身を確かめずに、名前だけで導入済みと判断します。依存するパッケージのものが残っていても、導入が省かれます。
# 削除できなければ、例外を発生させます。
function Remove-EmptyPipDistInfo {
    param([string]$PythonDir)

    foreach ($path in @(Get-PipDistInfoDirectories -PythonDir $PythonDir)) {
        if (Get-PathLinks -RootPath $PythonDir -Paths @($path) -IncludeSelf) { continue }
        $removal = Remove-DirectoryTree -Path $path -OnlyIfEmpty
        if ($removal.Success) {
            Write-Host "    Removed empty directory: $(Split-Path $path -Leaf)"
        } elseif ($removal.InUseOrAccessDenied) {
            throw "空のフォルダーを削除できません: $path ($($removal.ErrorMessage))"
        }
    }
}

function Invoke-PipInstallStrategy {
    param(
        [string]$BinDir,
        [hashtable]$Config,
        [string]$PackagesDir = "",
        [array]$Packages = @(),
        [hashtable]$Outcome = @{}
    )

    if ([string]::IsNullOrWhiteSpace($PackagesDir)) {
        $PackagesDir = Get-DevbinDefaultPackagesDir
    }

    $pipPackage = $Config.PipPackage
    if ([string]::IsNullOrWhiteSpace($pipPackage)) {
        Write-Host "    Error: PipPackage not specified in config" -ForegroundColor Red
        return $false
    }

    $version = if ($Config.ContainsKey("Version")) { $Config.Version } else { "" }
    $packageSpec = if (-not [string]::IsNullOrWhiteSpace($version)) { "$pipPackage==$version" } else { $pipPackage }

    Write-Host "    Installing $($Config.Name) via pip ($packageSpec)..."

    # Python の配置先パスをパッケージ定義の TargetDirectory から解決
    $pythonDir = Get-PythonDirectory -Packages $Packages -InstallDir $BinDir
    if ([string]::IsNullOrWhiteSpace($pythonDir)) {
        $pythonDir = Join-Path $BinDir "python"
    }
    $pythonExe = Join-Path $pythonDir "python.exe"
    if (-not (Test-Path $pythonExe)) {
        Write-Host "    Error: Python not found at: $pythonExe" -ForegroundColor Red
        return $false
    }

    try {
        $pipPackagesDir = Join-Path $PackagesDir "pip-packages"
        $requiredPipWheels = Get-PipWheelPackageNames -PackageConfigs @($Config)
        $missingWheels = Test-PipWheelPackages -DirectoryPath $pipPackagesDir -PackageNames $requiredPipWheels

        if ($missingWheels.Count -gt 0) {
            Write-Host "    Error: pip wheel cache is incomplete: $($missingWheels -join ', ')" -ForegroundColor Red
            Write-Host "    Please run Get-Packages.ps1 to prepare packages\pip-packages." -ForegroundColor Yellow
            return $false
        }

        Remove-EmptyPipDistInfo -PythonDir $pythonDir

        Write-Host "    Using offline installation with local wheel files..."
        $pipPackagesAbsPath = $pipPackagesDir
        $exitCode = Invoke-ExternalCommand -FilePath $pythonExe -ArgumentList @(
            "-m", "pip", "install", "--no-warn-script-location", "--no-index", "--find-links=$pipPackagesAbsPath", $packageSpec)

        if ($exitCode -ne 0) {
            Write-Host "    Error: pip install failed (exit code: $exitCode)" -ForegroundColor Red
            $Outcome.FailureMessage = "pip install が失敗しました (終了コード $exitCode)。原因を取り除いてから、もう一度適用してください"
            return $false
        }

        # pip は、導入を省いた場合にも 0 を返します。
        $missingPackages = @($requiredPipWheels | Where-Object {
            @(Get-PipDistInfoDirectories -PythonDir $pythonDir -PackageName $_ | Where-Object { Test-Path -LiteralPath (Join-Path $_ "RECORD") -PathType Leaf }).Count -eq 0
        })
        if ($missingPackages.Count -gt 0) {
            Write-Host "    Error: installed pip package was not found: $($missingPackages -join ', ')" -ForegroundColor Red
            $Outcome.FailureMessage = "pip install の後に、パッケージの導入の記録 (.dist-info の RECORD) がありません: $($missingPackages -join ', ')"
            return $false
        }
        if (-not (Test-InstalledDetectFiles -BinDir $BinDir -Config $Config -Outcome $Outcome)) { return $false }

        Write-Host "    $($Config.Name) installation completed."
        return $true
    } catch {
        Write-Host "    Error: Failed to install $($Config.Name): $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "    $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

# pip または npm の実行の後に、部品の検出用のファイルがあるかを確かめます。定義に DetectFiles がなければ $true を返します。
function Test-InstalledDetectFiles {
    param(
        [string]$BinDir,
        [hashtable]$Config,
        [hashtable]$Outcome
    )

    $detectFiles = @($Config.DetectFiles | Where-Object { $_ })
    if ($detectFiles.Count -eq 0 -or (Test-ComponentFiles -InstallDir $BinDir -DetectFiles $detectFiles)) { return $true }
    Write-Host "    Error: installed file was not found: $($detectFiles -join ', ')" -ForegroundColor Red
    $Outcome.FailureMessage = "導入の後に、部品のファイルがありません: $($detectFiles -join ', ')"
    return $false
}

# NpmInstall 戦略: bin を prefix として、保存済みの npm キャッシュから npm install -g --offline を実行
function Invoke-NpmInstallStrategy {
    param(
        [string]$BinDir,
        [hashtable]$Config,
        [string]$PackagesDir = "",
        [hashtable]$Outcome = @{}
    )

    $npmCmd = Join-Path $BinDir "npm.cmd"
    if (-not (Test-Path $npmCmd)) {
        Write-Host "    Error: npm not found at: $npmCmd" -ForegroundColor Red
        return $false
    }

    if ([string]::IsNullOrWhiteSpace($PackagesDir)) {
        $PackagesDir = Get-DevbinDefaultPackagesDir
    }

    $installed = Invoke-NpmInstallFromCache `
        -NpmCommandPath $npmCmd `
        -BinDir $BinDir `
        -PackagesDir $PackagesDir `
        -PackageConfig $Config
    return ($installed -and (Test-InstalledDetectFiles -BinDir $BinDir -Config $Config -Outcome $Outcome))
}

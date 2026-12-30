# ComponentSource.ps1
# インストール対象ソースファイルの配置確認および不足時の取得処理

function Get-PackagesDirectory {
    param([string]$ScriptDir)

    if (-not [string]::IsNullOrWhiteSpace($ScriptDir)) {
        $repoDir = Split-Path -Parent $ScriptDir
        $candidate = Join-Path $repoDir "packages"
        return $candidate
    }

    return "packages"
}

# Get-Packages が packages.psd1 の版で保存するアーカイブのファイル名を返します (DownloadUrl が無い場合は "")。
function Get-ComponentArchiveFileName {
    param([hashtable]$PackageConfig)

    if ([string]::IsNullOrWhiteSpace((Get-PackageBaseFileName -Package $PackageConfig))) {
        return ""
    }
    return (Get-PackageDownloadFileName -Package $PackageConfig)
}

function Find-ComponentArchiveFile {
    param(
        [hashtable]$PackageConfig,
        [string]$PackagesDir
    )

    if ([string]::IsNullOrWhiteSpace($PackagesDir) -or -not (Test-Path -LiteralPath $PackagesDir -PathType Container)) {
        return $null
    }

    # DownloadUrl がある場合は、Get-Packages が packages.psd1 の版で保存するファイル名だけを使います。
    # ArchivePattern は旧版のアーカイブにも一致するため、定義と異なる版をインストールしないよう照合に使いません。
    $downloadFileName = Get-ComponentArchiveFileName -PackageConfig $PackageConfig
    if (-not [string]::IsNullOrWhiteSpace($downloadFileName)) {
        $candidatePath = Join-Path $PackagesDir $downloadFileName
        if (Test-Path -LiteralPath $candidatePath -PathType Leaf) {
            return $candidatePath
        }
        return $null
    }

    $archivePattern = if ($PackageConfig.ContainsKey("ArchivePattern")) { [string]$PackageConfig.ArchivePattern } else { "" }
    if (-not [string]::IsNullOrWhiteSpace($archivePattern)) {
        $archiveFiles = @(Get-ChildItem -Path $PackagesDir -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match $archivePattern })
        if ($archiveFiles.Count -gt 0) {
            return $archiveFiles[0].FullName
        }
    }

    return $null
}

# packages.psd1 の版と異なるため使用しない、ArchivePattern に一致するアーカイブのファイル名を返します。
function Get-MismatchedComponentArchiveNames {
    param(
        [hashtable]$PackageConfig,
        [string]$PackagesDir
    )

    $archivePattern = if ($PackageConfig.ContainsKey("ArchivePattern")) { [string]$PackageConfig.ArchivePattern } else { "" }
    $downloadFileName = Get-ComponentArchiveFileName -PackageConfig $PackageConfig
    if ([string]::IsNullOrWhiteSpace($archivePattern) -or [string]::IsNullOrWhiteSpace($downloadFileName) -or
        [string]::IsNullOrWhiteSpace($PackagesDir) -or -not (Test-Path -LiteralPath $PackagesDir -PathType Container)) {
        return @()
    }

    return @(Get-ChildItem -Path $PackagesDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $archivePattern -and $_.Name -ne $downloadFileName } |
        ForEach-Object { $_.Name })
}

function Test-VsBuildToolsSourceAvailable {
    param(
        [hashtable]$PackageConfig,
        [string]$PackagesDir
    )

    $downloadsPath = Join-Path $PackagesDir "vsbt"
    $channelPath = Join-Path $downloadsPath "channel_release.json"
    $manifestPath = Join-Path $downloadsPath "manifest_release.json"
    if (-not (Test-Path -LiteralPath $channelPath -PathType Leaf)) {
        return $false
    }
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        return $false
    }

    $target = "x64"
    if ($PackageConfig.ContainsKey("VSBTConfig") -and $PackageConfig.VSBTConfig -and $PackageConfig.VSBTConfig.ContainsKey("Target")) {
        $targetValue = [string]$PackageConfig.VSBTConfig.Target
        if (-not [string]::IsNullOrWhiteSpace($targetValue)) {
            $target = $targetValue
        }
    }

    $payloadDir = Join-Path $downloadsPath $target
    if (-not (Test-Path -LiteralPath $payloadDir -PathType Container)) {
        return $false
    }

    $payloadFiles = @(Get-ChildItem -LiteralPath $payloadDir -Recurse -File -ErrorAction SilentlyContinue)
    return ($payloadFiles.Count -gt 0)
}

# 部品の配布物が packages にすべてそろっているかを調べます。
function Test-ComponentSourceAvailable {
    param(
        [hashtable]$PackageConfig,
        [string]$PackagesDir
    )

    return @(Get-ComponentMissingSourceNames -PackageConfig $PackageConfig -PackagesDir $PackagesDir).Count -eq 0
}

function Test-ComponentTreeSourceAvailable {
    param(
        [string]$ShortName,
        [array]$Packages,
        [string]$PackagesDir
    )

    $order = @(Resolve-Dependencies -ShortName $ShortName -Packages $Packages)
    if ($order.Count -eq 0) {
        return $false
    }

    foreach ($name in $order) {
        $package = Get-PackageByShortName -ShortName $name -Packages $Packages
        if ($null -eq $package) {
            return $false
        }
        if (-not (Test-ComponentSourceAvailable -PackageConfig $package -PackagesDir $PackagesDir)) {
            return $false
        }
    }

    return $true
}

function Write-ComponentSourceMissing {
    param(
        [string]$ShortName,
        [string]$PackagesDir,
        [string]$Detail = ""
    )

    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        Write-Host "    Error: $Detail" -ForegroundColor Red
    }

    if (Test-DevbinOfflineMode -PackagesDir $PackagesDir) {
        Write-Host "    packages\OFFLINE があるため、不足資材の取得はしません。" -ForegroundColor Yellow
        Write-Host "    不足している資材を packages に置いてから再実行してください。" -ForegroundColor Yellow
        return
    }

    Write-Host "    Please run: .\subscripts\Get-Packages.ps1 -PackageShortNames $ShortName" -ForegroundColor Yellow
}

# 不足しているパッケージアーカイブやキャッシュを取得します。
# パッケージ取得スクリプトと共通の Invoke-PackageAcquisition を経由して取得します。
function Invoke-PackageAcquisitionForShortNames {
    param(
        [string[]]$ShortNames,
        [string]$InstallDir,
        [string]$ScriptDir,
        [array]$Packages = @(),
        [switch]$WithInstalledRuntimes,
        # 呼び出し元へ、取得の結果 (Invoke-PackageAcquisition の戻り値) を Acquisition に返します。
        [hashtable]$Outcome = @{}
    )

    $context = New-DevbinContext -InstallDir $InstallDir -SubscriptsDir $ScriptDir
    $originalPath = $env:PATH
    # Python のインストール先ディレクトリはパッケージ定義の TargetDirectory から取得します。
    $pythonDir = Get-PythonDirectory -Packages $Packages -InstallDir $InstallDir
    $pythonScriptsDir = if ([string]::IsNullOrWhiteSpace($pythonDir)) { "" } else { Join-Path $pythonDir "Scripts" }

    try {
        # インストール済みの Node.js と Python を使用して npm キャッシュと wheel を取得できるよう、環境変数 PATH の先頭に追加します。
        # 導入処理が更新するのはユーザー環境変数の PATH だけで、同じ計画の中で導入した直後は、実行中のプロセスの PATH に含まれないためです。
        # 導入の途中のファイルだけが残ったものは、PATH にある使えるものを隠さないよう追加しません。
        if ($WithInstalledRuntimes) {
            $pathEntries = @()
            if (-not [string]::IsNullOrWhiteSpace($pythonDir) -and (Test-PipCommand -PythonCommandPath (Join-Path $pythonDir "python.exe"))) {
                $pathEntries += @(@($pythonDir, $pythonScriptsDir) | Where-Object { Test-Path $_ })
            }
            if (Test-NpmCommand -NpmCommandPath (Join-Path $InstallDir "npm.cmd")) {
                $pathEntries += $InstallDir
            }
            if ($pathEntries.Count -gt 0) {
                $env:PATH = ($pathEntries -join ';') + ";" + $env:PATH
            }
        }

        Write-Host "    ダウンロード対象: $($ShortNames -join ', ')"
        $result = Invoke-PackageAcquisition -Packages $Packages -Context $context -ShortNames $ShortNames
        $Outcome.Acquisition = $result
        if (-not $result.Success) {
            foreach ($message in $result.Messages) {
                Write-Host "    $message" -ForegroundColor Yellow
            }
        }
        return $result.Success
    } finally {
        $env:PATH = $originalPath
    }
}

# 取得の結果 (Invoke-PackageAcquisitionForShortNames の Outcome) から、部品の配布物を用意できない理由を求めます。
# 戻り値: New-PackageSourceFailure のオブジェクト。理由が分からなければ $null
function Get-ComponentSourceFailure {
    param(
        [string]$ShortName,
        [hashtable]$Outcome
    )

    if (-not $Outcome.Acquisition) { return $null }
    $failure = $Outcome.Acquisition.Failures | Where-Object { $_ -and $_.ShortName -eq $ShortName } | Select-Object -First 1
    if ($failure) { return $failure }

    $message = $Outcome.Acquisition.Messages | Where-Object { $_ } | Select-Object -Last 1
    if ($Outcome.Acquisition.Success -or -not $message) { return $null }
    return New-PackageSourceFailure -ShortName $ShortName -Message $message
}

# インストールに必要なソースファイル (アーカイブ、npm キャッシュ、pip wheel) を検証・準備します。
# ファイルが存在しない場合と、アーカイブの SHA-256 が定義と一致しない場合は自動取得を試行し、取得できない場合は Success = $false を返します。
# そのときの Failure は、用意できない理由です (New-PackageSourceFailure のオブジェクト。分からなければ $null)。
function Resolve-ComponentSource {
    param(
        [string]$ShortName,
        [hashtable]$PackageConfig,
        [array]$Packages,
        [string]$InstallDir,
        [string]$ScriptDir,
        [string]$PackagesDir
    )

    $archiveFile = $null
    $result = [PSCustomObject]@{
        Success     = $false
        ArchiveFile = $null
        Failure     = $null
    }
    $acquisitionOutcome = @{}
    $offline = Test-DevbinOfflineMode -PackagesDir $PackagesDir
    $strategy = if ($PackageConfig.ContainsKey("ExtractStrategy")) { [string]$PackageConfig.ExtractStrategy } else { "" }

    if ($strategy -eq "NpmInstall") {
        $npmCacheStatus = Get-NpmCacheStatus -PackageConfig $PackageConfig -PackagesDir $PackagesDir
        if (-not $npmCacheStatus.IsValid) {
            Write-Host "  npm キャッシュが見つからないか、定義と一致しません。" -ForegroundColor Yellow
            Write-Host "    不足: $($npmCacheStatus.Missing -join ', ')"
            if ($npmCacheStatus.Invalid.Count -gt 0) {
                Write-Host "    不正: $($npmCacheStatus.Invalid -join ', ')"
            }

            if ($offline) {
                Write-ComponentSourceMissing -ShortName $ShortName -PackagesDir $PackagesDir
                return $result
            }

            Write-Host "  ダウンロードを試みます..." -ForegroundColor Yellow
            Invoke-PackageAcquisitionForShortNames -ShortNames @($ShortName) -InstallDir $InstallDir -ScriptDir $ScriptDir -Packages $Packages -WithInstalledRuntimes -Outcome $acquisitionOutcome | Out-Null

            $npmCacheStatus = Get-NpmCacheStatus -PackageConfig $PackageConfig -PackagesDir $PackagesDir
            if (-not $npmCacheStatus.IsValid) {
                Write-Host "      Missing: $($npmCacheStatus.Missing -join ', ')" -ForegroundColor Red
                Write-Host "      Invalid: $($npmCacheStatus.Invalid -join ', ')" -ForegroundColor Red
                $result.Failure = Get-ComponentSourceFailure -ShortName $ShortName -Outcome $acquisitionOutcome
                Write-ComponentSourceMissing -ShortName $ShortName -PackagesDir $PackagesDir -Detail "npm package cache is not valid for '$ShortName'"
                return $result
            }
        }
    }
    elseif ($strategy -eq "PipInstall") {
        $pipPackagesDir = Join-Path $PackagesDir "pip-packages"
        $requiredPipWheels = Get-PipWheelPackageNames -PackageConfigs @($PackageConfig)
        $missingPipWheels = @(Test-PipWheelPackages -DirectoryPath $pipPackagesDir -PackageNames $requiredPipWheels)

        if ($missingPipWheels.Count -gt 0) {
            Write-Host "  pip wheel ファイルが見つかりません。" -ForegroundColor Yellow
            Write-Host "    不足: $($missingPipWheels -join ', ')"

            if ($offline) {
                Write-ComponentSourceMissing -ShortName $ShortName -PackagesDir $PackagesDir
                return $result
            }

            Write-Host "  ダウンロードを試みます..." -ForegroundColor Yellow
            Invoke-PackageAcquisitionForShortNames -ShortNames @($ShortName) -InstallDir $InstallDir -ScriptDir $ScriptDir -Packages $Packages -WithInstalledRuntimes -Outcome $acquisitionOutcome | Out-Null

            $missingPipWheels = @(Test-PipWheelPackages -DirectoryPath $pipPackagesDir -PackageNames $requiredPipWheels)
            if ($missingPipWheels.Count -gt 0) {
                $result.Failure = Get-ComponentSourceFailure -ShortName $ShortName -Outcome $acquisitionOutcome
                Write-ComponentSourceMissing -ShortName $ShortName -PackagesDir $PackagesDir -Detail "pip wheel files not found for '$ShortName': $($missingPipWheels -join ', ')"
                return $result
            }
        }
    }
    elseif ($strategy -eq "VSBuildTools") {
        if ($offline -and -not (Test-VsBuildToolsSourceAvailable -PackageConfig $PackageConfig -PackagesDir $PackagesDir)) {
            Write-ComponentSourceMissing -ShortName $ShortName -PackagesDir $PackagesDir -Detail "VS Build Tools cache not found for '$ShortName'"
            return $result
        }
    }
    else {
        $archiveFile = Find-ComponentArchiveFile -PackageConfig $PackageConfig -PackagesDir $PackagesDir
        $mismatch = Get-PackageArchiveMismatch -PackageConfig $PackageConfig -ArchiveFile $archiveFile
        if ([string]::IsNullOrWhiteSpace($archiveFile) -or $mismatch) {
            $expectedFileName = Get-ComponentArchiveFileName -PackageConfig $PackageConfig
            $missingDetail = if ($mismatch) { "$(Split-Path $archiveFile -Leaf) の $($mismatch.Message)" } elseif ($expectedFileName) { "Archive not found for '$ShortName' (file: $expectedFileName)" } else { "Archive not found for '$ShortName' (pattern: $($PackageConfig.ArchivePattern))" }
            foreach ($mismatchedName in @(Get-MismatchedComponentArchiveNames -PackageConfig $PackageConfig -PackagesDir $PackagesDir)) {
                Write-Host "    packages.psd1 の定義 ($expectedFileName) と版が異なるため使用しません: $mismatchedName" -ForegroundColor Yellow
            }

            if ($offline) {
                $result.Failure = $mismatch
                Write-ComponentSourceMissing -ShortName $ShortName -PackagesDir $PackagesDir -Detail $missingDetail
                return $result
            }

            if (-not $mismatch) { Write-Host "  アーカイブが見つかりません。ダウンロードを試みます..." }
            $resolution = Resolve-DependencyOrder -ShortNames @($ShortName) -Packages $Packages
            if (-not $resolution.Success) {
                foreach ($message in $resolution.Errors) {
                    Write-Host "    Error: $message" -ForegroundColor Red
                }
                return $result
            }
            $downloadTargets = @($resolution.Order | Select-Object -Unique)
            if (-not $downloadTargets -or $downloadTargets.Count -eq 0) {
                $downloadTargets = @($ShortName)
            }

            Invoke-PackageAcquisitionForShortNames -ShortNames $downloadTargets -InstallDir $InstallDir -ScriptDir $ScriptDir -Packages $Packages -Outcome $acquisitionOutcome | Out-Null

            $archiveFile = Find-ComponentArchiveFile -PackageConfig $PackageConfig -PackagesDir $PackagesDir
            # 取得し直せなかった場合も手元のファイルは残っているため、もう一度照合します。
            $mismatch = Get-PackageArchiveMismatch -PackageConfig $PackageConfig -ArchiveFile $archiveFile
            if ([string]::IsNullOrWhiteSpace($archiveFile) -or $mismatch) {
                $result.Failure = Get-ComponentSourceFailure -ShortName $ShortName -Outcome $acquisitionOutcome
                if (-not $result.Failure) { $result.Failure = $mismatch }
                Write-ComponentSourceMissing -ShortName $ShortName -PackagesDir $PackagesDir -Detail $missingDetail
                return $result
            }
        }
    }

    $result.Success = $true
    $result.ArchiveFile = $archiveFile
    return $result
}

# 部品の配布物のうち、packages にないものの名前を返します。すべてそろっていれば何も返しません。
# VerifySha256 を指定すると、アーカイブの SHA-256 を照合し、定義と一致しないものも「ない」ものとして返します。
# 照合はファイル全体を読むため、画面の表示では行わず、変更を始める前の準備だけで行います。
function Get-ComponentMissingSourceNames {
    param(
        [hashtable]$PackageConfig,
        [string]$PackagesDir,
        [switch]$VerifySha256
    )

    $strategy = if ($PackageConfig.ContainsKey("ExtractStrategy")) { [string]$PackageConfig.ExtractStrategy } else { "" }
    $pipPackagesDir = Join-Path $PackagesDir "pip-packages"

    if ($strategy -eq "NpmInstall") {
        if (-not (Get-NpmCacheStatus -PackageConfig $PackageConfig -PackagesDir $PackagesDir).IsValid) {
            "npm のキャッシュ (npm-packages\$($PackageConfig.ShortName))。取得には、導入済みの npm が必要です"
        }
        return
    }
    if ($strategy -eq "PipInstall") {
        foreach ($name in @(Test-PipWheelPackages -DirectoryPath $pipPackagesDir -PackageNames @(Get-PipWheelPackageNames -PackageConfigs @($PackageConfig)))) {
            "$name の wheel (pip-packages)。取得には、導入済みの Python が必要です"
        }
        return
    }
    if ($strategy -eq "VSBuildTools") {
        if (-not (Test-VsBuildToolsSourceAvailable -PackageConfig $PackageConfig -PackagesDir $PackagesDir)) {
            "Visual Studio Build Tools の配布物 (vsbt)"
        }
        return
    }

    $archiveFile = Find-ComponentArchiveFile -PackageConfig $PackageConfig -PackagesDir $PackagesDir
    if ([string]::IsNullOrWhiteSpace($archiveFile)) {
        $fileName = Get-ComponentArchiveFileName -PackageConfig $PackageConfig
        if ($fileName) { $fileName } else { "ファイル名が $($PackageConfig.ArchivePattern) に一致するファイル" }
    } elseif ($VerifySha256) {
        $mismatch = Get-PackageArchiveMismatch -PackageConfig $PackageConfig -ArchiveFile $archiveFile
        if ($mismatch) { "$(Split-Path $archiveFile -Leaf)。$($mismatch.Message)" }
    }
    # オンラインでは、Python の初期設定 (python-setup.ps1) が不足している wheel を導入中に取得するため、不足として扱いません。
    if ($strategy -eq "CopyToPackages" -and (Test-DevbinOfflineMode -PackagesDir $PackagesDir)) {
        foreach ($name in @(Test-PipWheelPackages -DirectoryPath $pipPackagesDir -PackageNames @(Get-PipWheelPackageNames -IncludeCorePackages))) {
            "$name の wheel (pip-packages)"
        }
    }
}

# npm が動くかを調べます。導入の途中のファイルだけが残った npm は、npm.cmd があっても動きません。
function Test-NpmCommand {
    param([string]$NpmCommandPath)

    return (Test-ExternalCommandSucceeds -FilePath $NpmCommandPath -ArgumentList @("--version"))
}

# Python の pip が動くかを調べます。次のものは、python.exe があっても動きません。
# 導入の途中のファイルだけが残った Python と、Windows が既定で置く python.exe (Microsoft Store を案内するだけの別名) です。
function Test-PipCommand {
    param([string]$PythonCommandPath)

    return (Test-ExternalCommandSucceeds -FilePath $PythonCommandPath -ArgumentList @("-m", "pip", "--version"))
}

# npm または pip の部品の配布物を、変更を始める前ではなく、導入の途中で取得するかを調べます。
# 取得に使う npm または pip が動かず、Node.js または Python を同じ計画で導入または再インストールする場合は、その前には取得できないためです。
# 記録や実行ファイルがあっても壊れていて動かないものがあるため、記録の有無ではなく、実際に動くかどうかで判断します。
# 対象は、取得に失敗しても、いま使えているものを失わない部品だけです。
#   npm の部品    : 既存のパッケージを先に削除しないため、状態によらず対象です。
#   pip の部品    : 再インストールでは、既存のファイルを削除してから配布物を取得します。そのため、使えない部品 (DeferrableShortNames) だけが対象です。
# DeferrableShortNames には、新しくインストールする部品と、壊れている部品の ShortName を指定します。計画の中の Python が壊れている場合は、一緒に再インストールする部品も加えます。
function Test-ComponentSourceDeferred {
    param(
        [hashtable]$PackageConfig,
        [string[]]$PlannedShortNames,
        [string[]]$DeferrableShortNames,
        [array]$Packages,
        [string]$InstallDir,
        [string]$PackagesDir
    )

    $runtimeName = switch ([string]$PackageConfig.ExtractStrategy) { "NpmInstall" { "nodejs" } "PipInstall" { "python" } default { return $false } }
    if (Test-DevbinOfflineMode -PackagesDir $PackagesDir) {
        return $false
    }
    if ($runtimeName -eq "python" -and $DeferrableShortNames -notcontains $PackageConfig.ShortName) {
        return $false
    }
    if ($PlannedShortNames -notcontains $runtimeName) {
        return $false
    }

    # 導入先のものと、取得の処理が PATH から選ぶものを調べます。
    if ($runtimeName -eq "nodejs") {
        return (-not (Test-NpmCommand -NpmCommandPath (Join-Path $InstallDir "npm.cmd")) -and -not (Test-NpmCommand -NpmCommandPath "npm.cmd"))
    }
    $pythonDir = Get-PythonDirectory -Packages $Packages -InstallDir $InstallDir
    return (-not (Test-PipCommand -PythonCommandPath (Join-Path $pythonDir "python.exe")) -and -not (Test-PipCommand -PythonCommandPath "python.exe"))
}

# インストールと再インストールに必要な配布物を、変更を始める前にそろえます。packages にないものは取得を試みます。
# ShortNames には計画で導入するすべての部品を、DeferrableShortNames には Test-ComponentSourceDeferred に渡す部品を指定します。
# 計画の部品が依存する CopyToPackages の部品 (pip 本体など) は、導入済みで計画に入らない場合も、packages のファイルを導入に使うため対象に加えます。
# 戻り値: 用意できなかった配布物 (ShortName / Name / Item / Failure) の一覧。すべてそろえば何も返しません。
#   Failure : 用意できなかった理由 (New-PackageSourceFailure のオブジェクト。分からなければ $null)
function Get-ChangePlanMissingSources {
    param(
        [string[]]$ShortNames,
        [string[]]$DeferrableShortNames = @(),
        [array]$Packages,
        [string]$InstallDir,
        [string]$ScriptDir
    )

    $packagesDir = Get-PackagesDirectory -ScriptDir $ScriptDir
    $offline = Test-DevbinOfflineMode -PackagesDir $packagesDir

    $requiredNames = foreach ($shortName in $ShortNames) {
        $package = Get-PackageByShortName -ShortName $shortName -Packages $Packages
        foreach ($dependencyName in @(if ($package -and $package.ContainsKey("DependsOn")) { $package.DependsOn }) | Where-Object { $_ }) {
            $dependency = Get-PackageByShortName -ShortName $dependencyName -Packages $Packages
            if ($dependency -and [string]$dependency.ExtractStrategy -eq "CopyToPackages") { $dependencyName }
        }
        $shortName
    }

    foreach ($shortName in @($requiredNames | Where-Object { $_ } | Select-Object -Unique)) {
        $package = Get-PackageByShortName -ShortName $shortName -Packages $Packages
        if (-not $package) { continue }
        if (Test-ComponentSourceDeferred -PackageConfig $package -PlannedShortNames $ShortNames -DeferrableShortNames $DeferrableShortNames `
                -Packages $Packages -InstallDir $InstallDir -PackagesDir $packagesDir) {
            continue
        }

        $acquisitionFailed = $false
        $failure = $null
        $missingNames = @()
        try {
            if ([string]$package.ExtractStrategy -eq "VSBuildTools" -and -not $offline) {
                # 配布物が一式そろっているかはファイルの有無では分からないため、取得処理に照合と不足分の取得を任せます。
                $acquisitionOutcome = @{}
                $acquisitionFailed = -not (Invoke-PackageAcquisitionForShortNames -ShortNames @($shortName) -InstallDir $InstallDir -ScriptDir $ScriptDir -Packages $Packages -Outcome $acquisitionOutcome |
                    Select-Object -Last 1)
                $failure = Get-ComponentSourceFailure -ShortName $shortName -Outcome $acquisitionOutcome
                $missingNames = @(Get-ComponentMissingSourceNames -PackageConfig $package -PackagesDir $packagesDir)
            } else {
                $missingNames = @(Get-ComponentMissingSourceNames -PackageConfig $package -PackagesDir $packagesDir -VerifySha256)
                if ($missingNames.Count -gt 0) {
                    Write-Host ""
                    Write-Host "  $($package.Name) の配布物を準備中..."
                    $source = Resolve-ComponentSource -ShortName $shortName -PackageConfig $package -Packages $Packages `
                        -InstallDir $InstallDir -ScriptDir $ScriptDir -PackagesDir $packagesDir
                    $failure = $source.Failure
                    $missingNames = @(Get-ComponentMissingSourceNames -PackageConfig $package -PackagesDir $packagesDir -VerifySha256)
                }
            }
        } catch {
            Write-Host "    Error: $($_.Exception.Message)" -ForegroundColor Red
            $acquisitionFailed = $true
            $failure = New-PackageSourceFailure -ShortName $shortName -Message $_.Exception.Message
        }

        if ($acquisitionFailed -and $missingNames.Count -eq 0) {
            $missingNames = @("配布物の取得に失敗しました")
        }
        foreach ($missingName in $missingNames) {
            [PSCustomObject]@{ ShortName = $shortName; Name = [string]$package.Name; Item = $missingName; Failure = $failure }
        }
    }
}

# ComponentInstall.ps1
# コンポーネントのインストールおよび再インストール (更新)

# 単一のコンポーネントをインストールします。
# SkipRegistration を指定すると、ユーザーの環境変数、PATH、データの保存先を設定しません。ファイルの配置と導入の記録は、指定しない場合と同じです。
# ユーザーの設定がほかの処理に届かない、CI の導入で使います。
function Install-Component {
    param(
        [string]$ShortName,
        [array]$Packages,
        [string]$InstallDir,
        [string]$ScriptDir,
        [hashtable]$Manifest,
        [switch]$SkipDeps,
        # 再インストールの一部として呼ばれた場合は見出しを出さず、完了メッセージを再インストール向けにします。
        [switch]$Reinstall,
        [switch]$SkipRegistration,
        [hashtable]$InProgress = @{},
        # 呼び出し元へ、失敗の種類と理由を返します (記録の保存の失敗は RecordFailed、画面に示す理由は FailureMessage、配布物を使えない理由は SourceFailure)。
        [hashtable]$Outcome = @{}
    )

    $pkg = Get-PackageByShortName -ShortName $ShortName -Packages $Packages
    if (-not $pkg) {
        Write-Host "Error: Package '$ShortName' not found" -ForegroundColor Red
        return $false
    }

    if (-not $Reinstall) {
        # 途中で止まった部品は、残っているファイルを消してから入れ直します。
        if (Test-ComponentInProgress -Manifest $Manifest -ShortName $ShortName) {
            return (Update-Component -ShortName $ShortName -Packages $Packages -InstallDir $InstallDir -ScriptDir $ScriptDir -Manifest $Manifest -SkipRegistration:$SkipRegistration -Outcome $Outcome)
        }
        # インストール済みの場合は処理をスキップします。
        if (Test-ComponentInstalled -Manifest $Manifest -ShortName $ShortName -Packages $Packages -InstallDir $InstallDir) {
            Write-Host "  '$ShortName' は既にインストール済みです" -ForegroundColor Cyan
            return $true
        }
    }

    # 依存コンポーネントを先行してインストールします。
    if (-not $SkipDeps) {
        $deps = if ($pkg.ContainsKey("DependsOn")) { @($pkg.DependsOn) } else { @() }
        # 循環依存による無限再帰を防止するため、処理中のコンポーネントを追跡します。
        $InProgress[$ShortName] = $true
        foreach ($dep in $deps) {
            if ($InProgress.ContainsKey($dep)) {
                Write-Host "Error: 循環依存を検出しました: $ShortName -> $dep" -ForegroundColor Red
                return $false
            }
            if ((Test-ComponentInProgress -Manifest $Manifest -ShortName $dep) -or
                -not (Test-ComponentInstalled -Manifest $Manifest -ShortName $dep -Packages $Packages -InstallDir $InstallDir)) {
                Write-Host ""
                Write-Host "  依存コンポーネントをインストール: $dep" -ForegroundColor Cyan
                $depResult = Install-Component `
                    -ShortName $dep `
                    -Packages $Packages `
                    -InstallDir $InstallDir `
                    -ScriptDir $ScriptDir `
                    -Manifest $Manifest `
                    -SkipRegistration:$SkipRegistration `
                    -InProgress $InProgress
                if (-not $depResult) {
                    Write-Host "Error: Failed to install dependency '$dep'" -ForegroundColor Red
                    return $false
                }
            }
        }
        $InProgress.Remove($ShortName)
    }

    Write-Host ""
    if (-not $Reinstall) {
        Write-Host "=== $($pkg.Name) をインストール中 ==="
        Write-Host ""
    }

    # インストール先ディレクトリを作成
    if (-not (Test-Path $InstallDir)) {
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    }

    # CopyToPackages 戦略の場合は展開をスキップします (ファイルは packages ディレクトリ内に保持)。
    if ($pkg.ExtractStrategy -eq "CopyToPackages") {
        $pathDirs = if ($pkg.ContainsKey("PathDirs")) { @($pkg.PathDirs) } else { @() }
        $packagesDir = Get-PackagesDirectory -ScriptDir $ScriptDir
        $version = if (Get-Command Resolve-PackageVersion -ErrorAction SilentlyContinue) {
            Resolve-PackageVersion -PackageConfig $pkg -PackagesDir $packagesDir
        } else {
            if ($pkg.ContainsKey("Version")) { $pkg.Version } else { "" }
        }
        Add-ComponentToManifest `
            -Manifest $Manifest `
            -ShortName $ShortName `
            -Version $version `
            -Revision (Get-PackageRevision -PackageConfig $pkg) `
            -ArchiveFile "(no-extract)" `
            -Files @() `
            -PathDirs $pathDirs
        return $true
    }

    # インストールに必要なファイルを取得・検証します。
    $packagesDir = Get-PackagesDirectory -ScriptDir $ScriptDir
    $source = Resolve-ComponentSource `
        -ShortName $ShortName `
        -PackageConfig $pkg `
        -Packages $Packages `
        -InstallDir $InstallDir `
        -ScriptDir $ScriptDir `
        -PackagesDir $packagesDir

    if (-not $source.Success) {
        $Outcome.SourceFailure = $source.Failure
        return $false
    }
    $archiveFile = $source.ArchiveFile

    # npm install -g は npm がグローバル ツリーを管理するため、置いたファイルではなく、要求したパッケージのディレクトリを記録します。
    $isNpmInstall = ($pkg.ExtractStrategy -eq "NpmInstall")

    # ここから後は、環境変数とファイルを変えます。途中で止まった場合に見分けられるよう、先に「作業中」の印を保存します。
    $startParams = @{ ShortName = $ShortName; InstallDir = $InstallDir; Manifest = $Manifest }
    if ($isNpmInstall) {
        $startParams.Files = @(Get-NpmRequestedPackageNames -PackageConfig $pkg | ForEach-Object { Join-Path "node_modules" ($_ -replace '/', '\') })
        $startParams.ArchiveFile = $script:NpmManagedArchiveName
    }
    if (-not (Start-ComponentChange @startParams)) {
        $Outcome.RecordFailed = $true
        return $false
    }

    # ユーザー設定・キャッシュの保存先 (data 配下) を用意し、未設定の環境変数だけを設定します。
    # 導入処理 (公式インストーラーなど) が最初の設定を書き込む時点で保存先が決まっているよう、配置より前に設定します。
    $storageEnvNames = @()
    try {
        if (-not $SkipRegistration) { $storageEnvNames = @(Initialize-DevbinComponentStorage -ShortName $ShortName) }
        if ($storageEnvNames.Count -gt 0) {
            Write-Host "  ユーザー データの保存先を設定しました: $($storageEnvNames -join ', ')"
            Sync-EnvironmentVariables -VariableNames $storageEnvNames -Indent 4 | Out-Null
        }
    } catch {
        Write-Host "    Warning: ユーザー データの保存先を設定できません: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    $targetDir = if ($pkg.ContainsKey("TargetDirectory")) { [string]$pkg.TargetDirectory } else { "" }
    $targetPath = if ($targetDir) { Join-Path $InstallDir $targetDir } else { "" }
    # 登録済みのフォントが導入先に残っていると、OS が開いているため上書きできません。導入後の設定のスクリプトが登録し直します。
    if ($targetPath -and (Test-Path -LiteralPath $targetPath -PathType Container)) { Remove-FontRegistrationsPointingToPath -Path $targetPath }

    # 抽出戦略を実行します。途中で止まっても、置いたファイルを次の適用で消せるよう、置く場所を先に記録します。
    try {
        $canPlace = $true
        if (-not $isNpmInstall) {
            $placement = Get-ComponentPlacementDirectory -PackageConfig $pkg -Packages $Packages
            $canPlace = Start-ComponentPlacement -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest -Outcome $Outcome @placement
            if (-not $canPlace) { $Outcome.RecordFailed = $true }
        }
        $result = if ($canPlace) {
            Invoke-ExtractStrategy `
                -PackageConfig $pkg `
                -ArchiveFile $(if ($archiveFile) { $archiveFile } else { "" }) `
                -BinDir $InstallDir `
                -ScriptDir $ScriptDir `
                -PackagesDir $packagesDir `
                -Packages $Packages `
                -Outcome $Outcome
        } else {
            $false
        }
        # 置いたファイルの一覧。npm の部品は、要求したパッケージのディレクトリだけを記録し、削除は npm uninstall -g で行います。
        $installedFiles = @(if ($result) {
            if ($isNpmInstall) {
                Get-NpmComponentOwnedPaths -BinDir $InstallDir -PackageConfig $pkg
            } else {
                Get-ComponentPlacedFiles -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest
            }
        })
    } catch {
        Write-Host "    Error: $($_.Exception.Message)" -ForegroundColor Red
        $result = $false
    } finally {
        Stop-ComponentPlacement
    }

    if (-not $result) {
        Write-Host "  Error: Extraction failed for '$ShortName'" -ForegroundColor Red
        # npm の部品のファイルは、npm が管理します。
        if (-not $isNpmInstall) {
            Remove-IncompleteComponentFiles -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest
        }
        # 導入されていない状態で保存先の環境変数だけが残らないよう、今回設定したものを解除します。
        if ($storageEnvNames.Count -gt 0) {
            try {
                foreach ($envName in $storageEnvNames) {
                    Set-DevbinUserEnvironmentValue -Name $envName -Value $null
                }
                Sync-EnvironmentVariables -VariableNames $storageEnvNames -Indent 4 | Out-Null
                Write-Host "  ユーザー データの保存先の設定を解除しました: $($storageEnvNames -join ', ')"
            } catch {
                Write-Host "    Warning: ユーザー データの保存先を解除できません: $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
        return $false
    }

    if ($targetDir -and -not $isNpmInstall) {
        # 利用者のファイルなどがあるディレクトリへ重ねて導入した場合は、ディレクトリではなく、置いたファイルを記録しています。
        # 導入の前からあって上書きした検出用のファイルは一覧に現れないため、加えます。
        $installedSet = ConvertTo-ComponentPathSet -Paths $installedFiles
        $otherFiles = Get-OtherComponentFiles -Manifest $Manifest -ShortName $ShortName
        $installedFiles += @(if ($pkg.ContainsKey("DetectFiles")) { $pkg.DetectFiles }) | Where-Object {
            $_ -and -not (Test-ComponentPathCovered -Path $_ -PathSet $installedSet) -and -not $otherFiles.ContainsKey($_) -and
            (Test-Path -LiteralPath (Join-Path $InstallDir $_) -PathType Leaf)
        }
    }

    $pathDirs = if ($pkg.ContainsKey("PathDirs")) { @($pkg.PathDirs) } else { @() }

    # コンポーネント固有の環境変数を設定します。
    $envVarsConfig = if ($pkg.ContainsKey("EnvVars")) { $pkg.EnvVars } else { @{} }
    $appliedEnvVars = @{}
    $hasBrowserConfig = Test-ComponentUsesEdge -PackageConfig $pkg
    if ($envVarsConfig.Count -gt 0 -or $hasBrowserConfig) {
        Write-Host ""
        if (-not $SkipRegistration) { Write-Host "  環境変数を設定中..." }
        try {
            $appliedEnvVars = Resolve-ComponentEnvVars -InstallDir $InstallDir -PackageConfig $pkg
            # 途中で止まっても、アンインストールで解除できるよう、設定する値を先に記録します。
            $Manifest.components[$ShortName].envVars = $appliedEnvVars
            if (-not (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest)) {
                $Outcome.RecordFailed = $true
                throw "Failed to save the installation record"
            }
            if (-not $SkipRegistration) { Set-ComponentEnvVars -Values $appliedEnvVars }
        } catch {
            Write-Host "    Error: Failed to configure runtime environment: $($_.Exception.Message)" -ForegroundColor Red
            if (-not $isNpmInstall) {
                Remove-IncompleteComponentFiles -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest
            }
            return $false
        }
    }

    # インストール情報をマニフェストに記録します。
    if ($isNpmInstall) {
        $version = Get-NpmGlobalPackageVersion -BinDir $InstallDir -PackageName ([string]$pkg.NpmPackage)
        $archiveFileName = $script:NpmManagedArchiveName
    } else {
        $version = if (Get-Command Resolve-PackageVersion -ErrorAction SilentlyContinue) {
            Resolve-PackageVersion -PackageConfig $pkg -PackagesDir $packagesDir -ArchiveFile $(if ($archiveFile) { $archiveFile } else { "" })
        } else {
            if ($pkg.ContainsKey("Version")) { $pkg.Version } else { "" }
        }
        $archiveFileName = Split-Path $(if ($archiveFile) { $archiveFile } else { "(no-archive)" }) -Leaf
    }
    Add-ComponentToManifest `
        -Manifest $Manifest `
        -ShortName $ShortName `
        -Version $version `
        -Revision (Get-PackageRevision -PackageConfig $pkg) `
        -ArchiveFile $archiveFileName `
        -Files $installedFiles `
        -EmptyDirectories @($Manifest.components[$ShortName].emptyDirectories | Where-Object { $_ }) `
        -PathDirs $pathDirs `
        -EnvVars $appliedEnvVars

    if (-not $SkipRegistration) {
        Write-Host ""
        Write-Host "  PATH を更新中..."
        Sync-ComponentManagerPath -InstallDir $InstallDir -Packages $Packages -Manifest $Manifest
    }

    Invoke-PackageLifecycleScripts `
        -PackageConfig $pkg `
        -Phase "Install" `
        -InstallDir $InstallDir `
        -ScriptDir $ScriptDir

    Write-Host ""
    if ($Reinstall) {
        Write-Host "  $($pkg.Name) の再インストールが完了しました"
    } else {
        Write-Host "  $($pkg.Name) のインストールが完了しました"
    }

    return $true
}

# Start-ComponentPlacement に渡す、部品のファイルを置くディレクトリ (導入先からの相対パス) とその扱いを返します。
# OwnsDirectory は、部品の TargetDirectory かどうかです。pip の部品を置く Python のディレクトリなどは含めません。
# ListExisting は、そのディレクトリに置くファイルが前もって分からない処理かどうかです。アーカイブから写すファイルは、写す前に記録します。
function Get-ComponentPlacementDirectory {
    param(
        [hashtable]$PackageConfig,
        [array]$Packages
    )

    $strategy = [string]$PackageConfig.ExtractStrategy
    $directory = switch ($strategy) {
        "PipInstall"   {
            $pythonConfig = Get-PackageByShortName -ShortName "python" -Packages $Packages
            if ($pythonConfig) { Get-PackageTargetDirectory -PackageConfig $pythonConfig } else { "python" }
        }
        "VSBuildTools" { [string]$PackageConfig.ExtractedName }
        default        { [string]$PackageConfig.TargetDirectory }
    }
    return @{
        # 名前が展開するまで決まらないディレクトリ (jdk-{0}) は、中のファイルを 1 つずつ記録します。
        Directory    = $(if ($directory -like "*{0}*") { "" } else { $directory })
        OwnsDirectory = ($strategy -ne "PipInstall" -and $strategy -ne "VSBuildTools")
        ListExisting = [bool](@("PipInstall", "VSBuildTools", "SelfExtractingArchive", "InnoSetup") -contains $strategy -or $PackageConfig.PostSetupScript)
    }
}

# 部品のファイルを置く場所 (絶対パス) のうち、定義から分かるものを返します。bin の外へ導入する部品は、何も返しません。
# 配布物の中身から決まるものは含みません (Get-ArchivePlacementPaths)。
function Get-ComponentPlacementPaths {
    param(
        [hashtable]$PackageConfig,
        [array]$Packages,
        [string]$InstallDir
    )

    if (Test-ComponentOfficialRooted -PackageConfig $PackageConfig) { return }
    $names = @($PackageConfig.DetectFiles) + @($PackageConfig.PathDirs) + (Get-ComponentPlacementDirectory -PackageConfig $PackageConfig -Packages $Packages).Directory
    if ($PackageConfig.PostExtract) { $names += @($PackageConfig.PostExtract.CopyFiles | ForEach-Object { $_.Destination }) }
    if ([string]$PackageConfig.ExtractStrategy -eq "NpmInstall") {
        $names += @(Get-NpmRequestedPackageNames -PackageConfig $PackageConfig | ForEach-Object { Join-Path "node_modules" ($_ -replace '/', '\') })
    }
    $names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { Join-Path $InstallDir $_ }
}

# コンポーネントの再インストール (更新) を実行します。途中で止まった部品の続きにも使います。
# 失敗した場合は、記録に「作業中」の印を残して $false を返します。npm の部品の配布物を取得できない場合は、何も変えません。
# SkipRegistration の意味は、Install-Component と同じです。
function Update-Component {
    param(
        [string]$ShortName,
        [array]$Packages,
        [string]$InstallDir,
        [string]$ScriptDir,
        [hashtable]$Manifest,
        [switch]$SkipRegistration,
        # 呼び出し元へ失敗の種類と理由を返します (削除の失敗は RemovalFailed、記録の保存の失敗は RecordFailed、導入の失敗の理由は FailureMessage、配布物を使えない理由は SourceFailure)。
        [hashtable]$Outcome = @{}
    )

    $pkg = Get-PackageByShortName -ShortName $ShortName -Packages $Packages
    if (-not $pkg) {
        Write-Host "Error: Package '$ShortName' not found" -ForegroundColor Red
        return $false
    }

    Write-Host ""
    Write-Host "=== $($pkg.Name) を再インストール中 ==="
    Write-Host ""

    $previousFiles = @(Get-ComponentRecordedFiles -ShortName $ShortName -PackageConfig $pkg -InstallDir $InstallDir -Manifest $Manifest)

    # npm install -g は既存のパッケージを npm 自身が置き換えるため、先に削除しません。
    # 先に削除すると、導入に失敗したときにパッケージが失われます。「作業中」の印も、配布物がそろってから Install-Component が付けます。
    if ($pkg.ExtractStrategy -ne "NpmInstall") {
        if (-not (Start-ComponentChange -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest -Files $previousFiles)) {
            $Outcome.RecordFailed = $true
            return $false
        }

        # 上書き展開すると、Node.js 付属の npm と既存の node_modules が混ざり、直後の npm の実行が失敗します。
        $hasCleanupPatterns = $pkg.ContainsKey("CleanupPatterns")
        $hasTargetDirectory = $pkg.ContainsKey("TargetDirectory")
        if ($hasCleanupPatterns -or $hasTargetDirectory -or $previousFiles.Count -gt 0) {
            Write-Host "  既存のファイルを削除中..."
        }
        $removed = Remove-ComponentInstalledFiles `
            -ShortName $ShortName `
            -PackageConfig $pkg `
            -InstallDir $InstallDir `
            -Manifest $Manifest `
            -Files $previousFiles
        if (-not $removed) {
            $Outcome.RemovalFailed = $true
            return $false
        }
        $Manifest.components[$ShortName].files = @()
    }

    # 導入が終わるまで、PATH から外します。
    if (-not $SkipRegistration) {
        Write-Host "  PATH を更新中..."
        Sync-ComponentManagerPath -InstallDir $InstallDir -Packages $Packages -Manifest $Manifest
    }

    # コンポーネントを再インストールします。
    $result = Install-Component `
        -ShortName $ShortName `
        -Packages $Packages `
        -InstallDir $InstallDir `
        -ScriptDir $ScriptDir `
        -Manifest $Manifest `
        -SkipDeps `
        -Reinstall `
        -SkipRegistration:$SkipRegistration `
        -Outcome $Outcome

    return $result
}

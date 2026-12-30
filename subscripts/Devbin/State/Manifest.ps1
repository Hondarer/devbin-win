# Manifest.ps1
# インストールマニフェスト (.devbin-manifest.json) の入出力およびファイルスナップショット管理

$script:ManifestFileName = ".devbin-manifest.json"
$script:ManifestVersion = 1
# npm で導入した部品の記録で、archiveFile に入れる値
$script:NpmManagedArchiveName = "(npm install -g)"

# マニフェストファイルの絶対パスを取得
function Get-ManifestPath {
    param([string]$InstallDir)
    return Join-Path $InstallDir $script:ManifestFileName
}

# マニフェストファイルを読み込み (ファイルが存在しない場合は初期構造のハッシュテーブルを返却)
function Read-Manifest {
    param([string]$InstallDir)

    $manifestPath = Get-ManifestPath $InstallDir

    if (-not (Test-Path $manifestPath)) {
        return @{
            version = $script:ManifestVersion
            components = @{}
        }
    }

    try {
        $json = Get-Content $manifestPath -Raw -Encoding UTF8
        $obj = $json | ConvertFrom-Json

        # JSON からデシリアライズされた PSCustomObject をハッシュテーブルへ変換
        $manifest = @{
            version = $obj.version
            components = @{}
        }

        foreach ($prop in $obj.components.PSObject.Properties) {
            $comp = $prop.Value
            $manifest.components[$prop.Name] = @{
                installedAt = $comp.installedAt
                version     = if ($comp.PSObject.Properties["version"]) { $comp.version } else { "" }
                # 番号のない記録と、整数として読めない値は 0 とみなします。
                revision    = [int]($comp.revision -as [int])
                archiveFile = $comp.archiveFile
                files = @($comp.files)
                # 項目のない記録は、空とみなします。
                emptyDirectories = @($comp.emptyDirectories | Where-Object { $_ })
                pathDirs = @($comp.pathDirs)
                envVars = @{}
            }
            if ($comp.envVars) {
                foreach ($envProp in $comp.envVars.PSObject.Properties) {
                    $manifest.components[$prop.Name].envVars[$envProp.Name] = $envProp.Value
                }
            }
            # 「作業中」の印 (ComponentProgress.ps1)。印のない記録には、これらの項目がありません。
            if ($comp.PSObject.Properties["inProgress"] -and $comp.inProgress) {
                $manifest.components[$prop.Name].inProgress = $true
                if ($comp.PSObject.Properties["placementDirectory"]) {
                    $manifest.components[$prop.Name].placementDirectory = [string]$comp.placementDirectory
                    $manifest.components[$prop.Name].existingFiles = @($comp.existingFiles)
                }
            }
        }

        return $manifest
    } catch {
        Write-Host "Warning: Failed to read manifest: $($_.Exception.Message)" -ForegroundColor Yellow
        return @{
            version = $script:ManifestVersion
            components = @{}
        }
    }
}

# マニフェストをアトミックに保存 (一時ファイル書き込み後に置換、失敗時は既存ファイルを保持)
# 置換の直後に電源が切れても中身が失われないよう、置換の前に、一時ファイルの中身をディスクへ書き出します。
# see: https://learn.microsoft.com/en-us/dotnet/api/system.io.filestream.flush (Flush(true))
# 戻り値: 保存成功時は $true、失敗時は $false
function Write-Manifest {
    param(
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    $manifestPath = Get-ManifestPath $InstallDir
    $tmpPath = "$manifestPath.tmp"

    try {
        $json = $Manifest | ConvertTo-Json -Depth 10
        $encoding = [System.Text.Encoding]::UTF8
        $stream = [System.IO.File]::Create($tmpPath)
        try {
            foreach ($bytes in @($encoding.GetPreamble(), $encoding.GetBytes($json))) {
                $stream.Write($bytes, 0, $bytes.Length)
            }
            $stream.Flush($true)
        } finally {
            $stream.Dispose()
        }

        if (Test-Path $manifestPath) {
            [System.IO.File]::Replace($tmpPath, $manifestPath, [System.Management.Automation.Language.NullString]::Value)
        } else {
            [System.IO.File]::Move($tmpPath, $manifestPath)
        }
        return $true
    } catch {
        Write-Host "Error: Failed to write manifest: $($_.Exception.Message)" -ForegroundColor Red
        if (Test-Path $tmpPath) {
            Remove-Item $tmpPath -Force -ErrorAction SilentlyContinue
        }
        return $false
    }
}

# コンポーネント情報をマニフェストに追加または更新
function Add-ComponentToManifest {
    param(
        [hashtable]$Manifest,
        [string]$ShortName,
        [string]$Version = "",
        # パッケージ定義の改訂番号。どの改訂の内容か分からない場合は、指定せずに 0 とします。
        [int]$Revision = 0,
        [string]$ArchiveFile,
        [string[]]$Files,
        # 空のまま作ったディレクトリ。利用者のファイルなどが入っていれば残すため、中身ごと削除する Files と分けます。
        [string[]]$EmptyDirectories = @(),
        [string[]]$PathDirs,
        [hashtable]$EnvVars = @{}
    )

    $Manifest.components[$ShortName] = @{
        installedAt = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        version     = $Version
        revision    = $Revision
        archiveFile = $ArchiveFile
        files = $Files
        emptyDirectories = $EmptyDirectories
        pathDirs = $PathDirs
        envVars = $EnvVars
    }
}

# コンポーネント情報をマニフェストから削除
function Remove-ComponentFromManifest {
    param(
        [hashtable]$Manifest,
        [string]$ShortName
    )

    if ($Manifest.components.ContainsKey($ShortName)) {
        $Manifest.components.Remove($ShortName)
    }
}

# 該当コンポーネントがインストールされているかを検証
# マニフェストは devbin が最後に操作した結果です。NpmInstall コンポーネントは利用者が npm -g で追加・削除できるため、
# Packages と InstallDir を渡した場合は、マニフェストではなく npm のグローバル ツリーの実物で判定します。
# 途中で止まった部品も、記録とファイルが残るため含めます。使えるかどうかは、Get-ComponentStatus で判定します。
function Test-ComponentInstalled {
    param(
        [hashtable]$Manifest,
        [string]$ShortName,
        [array]$Packages = @(),
        [string]$InstallDir = ""
    )

    if (Test-ComponentInProgress -Manifest $Manifest -ShortName $ShortName) {
        return $true
    }

    if (-not [string]::IsNullOrWhiteSpace($InstallDir) -and @($Packages).Count -gt 0) {
        $pkg = Get-PackageByShortName -ShortName $ShortName -Packages $Packages
        if ($pkg -and [string]$pkg.ExtractStrategy -eq "NpmInstall" -and $pkg.ContainsKey("NpmPackage")) {
            return -not [string]::IsNullOrWhiteSpace((Get-NpmGlobalPackageVersion -BinDir $InstallDir -PackageName ([string]$pkg.NpmPackage)))
        }
    }

    return $Manifest.components.ContainsKey($ShortName)
}

# 検出対象ファイル (DetectFiles) がファイルシステム上に実在するかを検証
function Test-ComponentFiles {
    param(
        [string]$InstallDir,
        [string[]]$DetectFiles
    )

    if (-not $DetectFiles -or $DetectFiles.Count -eq 0) {
        return $false
    }

    foreach ($file in $DetectFiles) {
        $fullPath = Join-Path $InstallDir $file
        if (Test-Path $fullPath) {
            return $true
        }
    }
    return $false
}

# 対象ディレクトリ内のファイルスナップショット (ファイルの相対パスの集合) を取得
# 利用者のファイルを部品のファイルとして記録しないよう、シンボリック リンクとジャンクションの先のファイルは含めません。
# 調べられないディレクトリがあれば、その場所を示す例外を発生させます。
function Get-DirectorySnapshot {
    param([string]$InstallDir)

    $snapshot = @{}

    if (-not (Test-Path $InstallDir)) {
        return $snapshot
    }

    $rootPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallDir).TrimEnd('\', '/')
    foreach ($filePath in (Get-DirectoryFilePaths -Path $rootPath)) {
        # マニフェストファイル自身はスナップショットから除外
        if ([System.IO.Path]::GetFileName($filePath) -eq $script:ManifestFileName) {
            continue
        }
        $snapshot[$filePath.Substring($rootPath.Length).TrimStart('\', '/')] = $true
    }

    return $snapshot
}

# レガシーインストール (マニフェスト不在) のディレクトリを走査し、検出されたコンポーネント情報から初期マニフェストを生成
function Initialize-LegacyManifest {
    param(
        [string]$InstallDir,
        [array]$Packages
    )

    $manifest = @{
        version = $script:ManifestVersion
        components = @{}
    }

    Write-Host "既存インストールを検出しました。マニフェストを生成します..." -ForegroundColor Cyan

    foreach ($pkg in $Packages) {
        $shortName = $pkg.ShortName
        $detectFiles = if ($pkg.ContainsKey("DetectFiles")) { @($pkg.DetectFiles) } else { @() }

        if ($detectFiles.Count -eq 0) {
            continue
        }

        $filesExist = Test-ComponentFiles -InstallDir (Get-ComponentRootDirectory -InstallDir $InstallDir -PackageConfig $pkg) -DetectFiles $detectFiles
        if ($filesExist) {
            $pathDirs = if ($pkg.ContainsKey("PathDirs")) { @($pkg.PathDirs) } else { @() }
            $envVars = if ($pkg.ContainsKey("EnvVars")) { $pkg.EnvVars } else { @{} }
            $version = if ($pkg.ContainsKey("Version")) { $pkg.Version } else { "" }

            # どの改訂の内容か分からないため、改訂番号は記録しません (0 とみなし、定義に番号があれば更新ありとします)。
            Add-ComponentToManifest `
                -Manifest $manifest `
                -ShortName $shortName `
                -Version $version `
                -ArchiveFile "(legacy)" `
                -Files @() `
                -PathDirs $pathDirs `
                -EnvVars $envVars

            Write-Host "  検出: $($pkg.Name)" -ForegroundColor Cyan
        }
    }

    return $manifest
}

# インストール先ディレクトリおよびマニフェストを初期化
# マニフェストが存在せず既存ファイルが検出された場合は、レガシーマニフェストを自動生成して保存
# 途中で止まった部品がある場合は、途中のファイルの範囲を確定して保存
# 戻り値: Manifest (ハッシュテーブル) / LegacyDetected (ブール値) / Saved (ブール値) / InterruptedResolved (途中のファイルの範囲を確定できたか) を含むオブジェクト
function Initialize-ComponentManifest {
    param(
        [string]$InstallDir,
        [array]$Packages
    )

    if (-not (Test-Path $InstallDir)) {
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    }

    $manifest = Read-Manifest -InstallDir $InstallDir
    $interruptedResolved = Resolve-InterruptedComponentFiles -InstallDir $InstallDir -Manifest $manifest
    $manifestPath = Get-ManifestPath -InstallDir $InstallDir
    $legacyDetected = $false
    $saved = $true

    if (-not (Test-Path $manifestPath)) {
        $existingFiles = Get-ChildItem -Path $InstallDir -File -ErrorAction SilentlyContinue
        if ($existingFiles -and $existingFiles.Count -gt 0) {
            $legacyDetected = $true
            $manifest = Initialize-LegacyManifest -InstallDir $InstallDir -Packages $Packages
            $saved = Write-Manifest -InstallDir $InstallDir -Manifest $manifest
        }
    }

    return [PSCustomObject]@{
        Manifest       = $manifest
        LegacyDetected = $legacyDetected
        Saved          = $saved
        InterruptedResolved = $interruptedResolved
    }
}

# 導入の記録が、npm で導入した部品のものかを調べます。
function Test-ComponentRecordNpmManaged {
    param([hashtable]$ComponentData)

    return ([string]$ComponentData.archiveFile -eq $script:NpmManagedArchiveName)
}

# 記録と定義のパスを比べるため、区切り文字と大文字・小文字をそろえ、末尾の区切り文字を除きます。
function ConvertTo-ComponentPathKey {
    param([string]$Path)

    return ($Path -replace '/', '\').TrimEnd('\').ToLowerInvariant()
}

# パスの一覧を、Test-ComponentPathCovered で照合するためのハッシュテーブルへ変換します (空の項目は除外)。
function ConvertTo-ComponentPathSet {
    param([string[]]$Paths)

    $set = @{}
    foreach ($path in @($Paths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $set[(ConvertTo-ComponentPathKey -Path $path)] = $true
    }
    return $set
}

# Path が PathSet のいずれかと一致するか、いずれかの配下にあるかを判定します。
# TargetDirectory を持つ部品はディレクトリ名だけを記録するため、上位のディレクトリもさかのぼって照合します。
# InsideOnly を指定した場合は、一致するものを含めず、配下にあるかだけを判定します。
function Test-ComponentPathCovered {
    param(
        [string]$Path,
        [hashtable]$PathSet,
        [switch]$InsideOnly
    )

    $key = ConvertTo-ComponentPathKey -Path $Path
    if (-not $InsideOnly -and $PathSet.ContainsKey($key)) {
        return $true
    }

    $separatorIndex = $key.LastIndexOf('\')
    while ($separatorIndex -gt 0) {
        $key = $key.Substring(0, $separatorIndex)
        if ($PathSet.ContainsKey($key)) {
            return $true
        }
        $separatorIndex = $key.LastIndexOf('\')
    }
    return $false
}

# 廃止した部品 (導入の記録にあり、パッケージ定義にない部品) の ShortName を返します。
function Get-RetiredComponentNames {
    param(
        [hashtable]$Manifest,
        [array]$Packages
    )

    $defined = @{}
    foreach ($package in $Packages) {
        $defined[[string]$package.ShortName] = $true
    }
    return @($Manifest.components.Keys | Where-Object { -not $defined.ContainsKey([string]$_) } | Sort-Object)
}

# 廃止した部品が記録しているパスを、Test-ComponentPathCovered で照合できるハッシュテーブルで返します。
function Get-RetiredComponentPaths {
    param(
        [hashtable]$Manifest,
        [array]$Packages
    )

    $paths = @()
    foreach ($shortName in @(Get-RetiredComponentNames -Manifest $Manifest -Packages $Packages)) {
        $paths += @($Manifest.components[$shortName].files)
    }
    return (ConvertTo-ComponentPathSet -Paths $paths)
}

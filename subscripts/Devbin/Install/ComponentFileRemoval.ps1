# ComponentFileRemoval.ps1
# 削除するファイルの列挙、使用中の確認、およびインストール済みファイルの削除処理

# 対象コンポーネント以外のコンポーネントがマニフェストに記録しているファイルを収集します。
function Get-OtherComponentFiles {
    param(
        [hashtable]$Manifest,
        [string]$ShortName
    )

    $result = @{}
    foreach ($otherShortName in $Manifest.components.Keys) {
        if ($otherShortName -eq $ShortName) { continue }
        $otherData = $Manifest.components[$otherShortName]
        foreach ($file in @($otherData.files) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) {
            $result[$file] = $true
        }
    }

    return $result
}

# ほかのプログラムが使用中のファイルかを調べます。
# 共有しない指定で書き込み用に開き、共有違反 (ERROR_SHARING_VIOLATION = 32) で失敗した場合だけを使用中とします。書き込まないため、中身と日時は変わりません。
# 書き込み用に開くのは、ハンドルを閉じた後もイメージとして割り当てられたままの実行中の exe と読み込み済みの DLL も、共有違反になるためです。
# 読み取り専用のファイルなど、ほかの理由で開けないファイルは使用中とせず、削除の結果に従います。
# see: https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-createfilew (dwShareMode)
# see: https://learn.microsoft.com/en-us/windows-hardware/drivers/ddi/ntifs/nf-ntifs-mmflushimagesection (MmFlushForWrite)
# see: https://github.com/microsoft/Windows-driver-samples/blob/main/filesys/fastfat/create.c (割り当て中のイメージを書き込み用に開くと STATUS_SHARING_VIOLATION)
function Test-FileInUse {
    param([string]$Path)

    $existingPath = Resolve-ExistingPath -Path $Path
    if (-not $existingPath) { return $false }
    try {
        $stream = [System.IO.File]::Open($existingPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $stream.Dispose()
        return $false
    } catch {
        return (Test-SharingViolation -Exception $_.Exception)
    }
}

# コンポーネント自身が実行時に生成したファイル (自己更新時のバックアップ等) を、CleanupPatterns に基づいて列挙します。
# パターンは $InstallDir からの相対パスで、ファイル名部分にのみワイルドカードを使用できます。
# 他コンポーネントがマニフェストに記録しているファイルは含めません。
function Get-ComponentCleanupFiles {
    param(
        [string]$ShortName,
        [hashtable]$PackageConfig,
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    if (-not $PackageConfig.ContainsKey("CleanupPatterns")) { return }

    $allOtherFiles = Get-OtherComponentFiles -Manifest $Manifest -ShortName $ShortName
    foreach ($pattern in @($PackageConfig.CleanupPatterns) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) {
        $relativeDir = Split-Path $pattern -Parent
        $leafPattern = Split-Path $pattern -Leaf
        $searchDir = if ($relativeDir) { Join-Path $InstallDir $relativeDir } else { $InstallDir }
        if (-not (Test-Path $searchDir -PathType Container)) { continue }

        foreach ($item in @(Get-ChildItem -LiteralPath $searchDir -Filter $leafPattern -File -Force -ErrorAction SilentlyContinue)) {
            $relativePath = if ($relativeDir) { Join-Path $relativeDir $item.Name } else { $item.Name }
            if (-not $allOtherFiles.ContainsKey($relativePath)) {
                $relativePath
            }
        }
    }
}

# pip の部品の導入の記録 (site-packages の <名前>-<版>.dist-info) の相対パスを返します。
function Get-PipDistInfoPaths {
    param(
        [hashtable]$PackageConfig,
        [string]$InstallDir
    )

    $packageName = [string]$PackageConfig.PipPackage
    foreach ($rootName in @(Get-ComponentRootDirectories -Paths @($PackageConfig.DetectFiles))) {
        foreach ($path in @(Get-PipDistInfoDirectories -PythonDir (Join-Path $InstallDir $rootName) -PackageName $packageName)) {
            Join-Path $rootName "Lib\site-packages\$(Split-Path $path -Leaf)"
        }
    }
}

# 相対パス一覧から、ルートディレクトリ名を重複なく抽出します。
function Get-ComponentRootDirectories {
    param([string[]]$Paths)

    return @($Paths |
        Where-Object { $_ } |
        ForEach-Object { ($_ -split '[\\\/]')[0] } |
        Where-Object { $_ } |
        Sort-Object -Unique)
}

# ファイルの記録がない部品が、ディレクトリをその部品のものとして持つかを調べます。
# 検出用のファイルが配下にあるか、導入の記録の PathDirs が配下を指す場合に、持つとします。
# それ以外のディレクトリは、部品の配置が変わる前から利用者が使っている可能性があるため、持つとみなしません。
function Test-ComponentOwnsDirectory {
    param(
        [string]$DirectoryName,
        [string[]]$DetectFiles,
        [string[]]$PathDirs,
        [string]$RootDir
    )

    $directorySet = ConvertTo-ComponentPathSet -Paths @($DirectoryName)
    foreach ($name in @($DetectFiles | Where-Object { $_ })) {
        if ((Test-ComponentPathCovered -Path $name -PathSet $directorySet) -and (Test-Path -LiteralPath (Join-Path $RootDir $name))) { return $true }
    }
    return @($PathDirs | Where-Object { $_ -and (Test-ComponentPathCovered -Path $_ -PathSet $directorySet) }).Count -gt 0
}

# コンポーネントの削除で取り除くファイルとディレクトリの、存在するものの一覧 (Name / Path) を返します。
# 変更を始める前の使用中の確認と、実際の削除で範囲がずれないよう、両方でこの一覧を使います。
# 他のコンポーネントの記録にある共有ファイルおよびディレクトリは含めません。
function Get-ComponentRemovalTargets {
    param(
        [string]$ShortName,
        [hashtable]$PackageConfig,
        [string]$InstallDir,
        [hashtable]$Manifest,
        [string[]]$Files = @(),
        # 導入の記録の PathDirs
        [string[]]$PathDirs = @()
    )

    $rootDir = Get-ComponentRootDirectory -InstallDir $InstallDir -PackageConfig $PackageConfig
    $detectFiles = @(if ($PackageConfig.ContainsKey("DetectFiles")) { @($PackageConfig.DetectFiles) | Where-Object { $_ } })
    $recordedFiles = @($Files | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    # 途中で止まった部品の記録には、置くファイルをすべて加えてあるため、記録にないものを推測して加えません。
    $hasFileRecord = $recordedFiles.Count -gt 0 -or (Test-ComponentInProgress -Manifest $Manifest -ShortName $ShortName)
    # マニフェストに記録されない実行時の生成ファイル
    $names = @(Get-ComponentCleanupFiles -ShortName $ShortName -PackageConfig $PackageConfig -InstallDir $rootDir -Manifest $Manifest)

    if (Test-ComponentOfficialRooted -PackageConfig $PackageConfig) {
        # 公式の導入先 (HOME 配下や %LOCALAPPDATA%) へ導入したコンポーネントは、公式のアンインストール手順と同じく、DetectFiles と CleanupPatterns に一致するファイルだけを削除します。
        # 公式の導入先のディレクトリ (.local など) は他のツールやツール自身のデータと共有するため、ディレクトリ単位の削除は行いません。
        $names += @($detectFiles | Where-Object { Test-Path -LiteralPath (Join-Path $rootDir $_) -PathType Leaf })
    } else {
        $allOtherFiles = Get-OtherComponentFiles -Manifest $Manifest -ShortName $ShortName
        if ($hasFileRecord) {
            # TargetDirectory へ導入した部品は、そのディレクトリを記録しているため、ディレクトリごと削除します。
            # 記録にない TargetDirectory は、利用者のものである可能性があるため、削除しません。
            $names += @($recordedFiles | Where-Object { -not $allOtherFiles.ContainsKey($_) })
        } elseif ($PackageConfig.ContainsKey("TargetDirectory") -and $PackageConfig.TargetDirectory -and
            (Test-Path -LiteralPath (Join-Path $rootDir $PackageConfig.TargetDirectory)) -and
            (Test-ComponentOwnsDirectory -DirectoryName $PackageConfig.TargetDirectory -DetectFiles $detectFiles -PathDirs $PathDirs -RootDir $rootDir)) {
            $names += $PackageConfig.TargetDirectory
        } else {
            # ファイル一覧が存在しない場合 (マニフェストを持たないレガシー導入など) は所有関係を特定できないため、
            # DetectFiles と、そのルート ディレクトリのうち、この部品が持ち、他コンポーネントから参照されていないものを対象にします。
            $names += $detectFiles
            if ([string]$PackageConfig.ExtractStrategy -eq "PipInstall") {
                # pip の部品のルート ディレクトリは Python のものです。pip が導入済みとみなして導入を省かないよう、pip の導入の記録だけを加えます。
                $names += @(Get-PipDistInfoPaths -PackageConfig $PackageConfig -InstallDir $rootDir)
                $detectFiles = @()
            }
            foreach ($rootName in @(Get-ComponentRootDirectories -Paths $detectFiles)) {
                if (-not (Test-Path -LiteralPath (Join-Path $rootDir $rootName) -PathType Container)) { continue }
                if (-not (Test-ComponentOwnsDirectory -DirectoryName $rootName -DetectFiles $detectFiles -PathDirs $PathDirs -RootDir $rootDir)) { continue }
                $otherReferences = @($allOtherFiles.Keys | Where-Object { $_ -match "^$([regex]::Escape($rootName))[\\\/]" })
                if ($otherReferences.Count -eq 0) {
                    $names += $rootName
                }
            }
        }
    }

    foreach ($name in $names) {
        $fullPath = Join-Path $rootDir $name
        if (Resolve-ExistingPath -Path $fullPath) {
            [PSCustomObject]@{ Name = $name; Path = $fullPath }
        }
    }
}

# 部品のものとして記録するファイルとディレクトリの一覧を返します。
# 導入の記録に一覧がない部品 (レガシー導入など) は、検出用のファイルを消した後も続きから削除できるよう、いま削除の対象になるものを返します。
function Get-ComponentRecordedFiles {
    param(
        [string]$ShortName,
        [hashtable]$PackageConfig,
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    $componentData = $Manifest.components[$ShortName]
    $files = @(if ($componentData) { $componentData.files | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } })
    if ($files.Count -gt 0 -or [string]$PackageConfig.ExtractStrategy -eq "NpmInstall" -or (Test-ComponentOfficialRooted -PackageConfig $PackageConfig)) {
        return $files
    }
    return @(Get-ComponentRemovalTargets -ShortName $ShortName -PackageConfig $PackageConfig -InstallDir $InstallDir -Manifest $Manifest `
            -PathDirs @(if ($componentData) { $componentData.pathDirs }) | ForEach-Object { $_.Name })
}

# 1 つのファイルまたはディレクトリを削除します。-Quiet を指定すると、失敗だけを表示します。
# 戻り値: 削除できたか、すでになければ $true
function Remove-ComponentPath {
    param(
        [string]$Path,
        [string]$Name,
        [switch]$Quiet
    )

    $existingPath = Resolve-ExistingPath -Path $Path
    if (-not $existingPath) { return $true }

    $errorMessage = ""
    if ((Test-Path -LiteralPath $existingPath -PathType Container) -or [System.IO.Directory]::Exists($existingPath)) {
        $removal = Remove-DirectoryTree -Path $Path
        if (-not $removal.Success) { $errorMessage = $removal.ErrorMessage }
    } else {
        try {
            # 読み取り専用のものは、属性を外さないと削除できません。リンクの属性は、先のものを変えないよう、変更しません。
            $attributes = [System.IO.File]::GetAttributes($existingPath)
            if (($attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0 -and ($attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
                [System.IO.File]::SetAttributes($existingPath, [System.IO.FileAttributes]::Normal)
            }
            Remove-FileWithRetry -Path $existingPath
        } catch {
            $errorMessage = $_.Exception.GetBaseException().Message
        }
    }

    if (Resolve-ExistingPath -Path $Path) {
        Write-Host "    Error: Failed to remove '$Name': $errorMessage" -ForegroundColor Red
        return $false
    }
    if (-not $Quiet) { Write-Host "    Removed: $Name" }
    return $true
}

# 部品のファイルを削除した後に、空になったディレクトリを、下から順に削除します。導入先 ($InstallDir) 自体は残します。
# 対象は、Files のファイルが入っていたディレクトリとその上位と、部品が空のまま作ったディレクトリ (導入の記録の emptyDirectories) です。
# 中身が 1 つもない場合だけ削除します。利用者やほかの部品のファイル、リンク、もともとあった空のディレクトリが入っていれば残します。
# ほかの部品が記録しているディレクトリと、リンクの先になるディレクトリも残します。
# 空のディレクトリを削除しないと、pip が空の .dist-info を見て、導入済みと判断し、再インストールで何も導入しません。
# 前の削除が途中で止まった場合にも取り除けるよう、Files には、すでにないファイルも指定できます。
function Remove-ComponentEmptyDirectories {
    param(
        [string]$ShortName,
        [string]$InstallDir,
        [hashtable]$Manifest,
        [string[]]$Files = @()
    )

    $separators = [char[]]@('\', '/')
    $directories = @{}
    foreach ($file in $Files) {
        $directory = ([string]$file).TrimEnd($separators)
        while (($index = $directory.LastIndexOfAny($separators)) -gt 0) {
            $directory = $directory.Substring(0, $index)
            $key = ConvertTo-ComponentPathKey -Path $directory
            if ($directories.ContainsKey($key)) { break }
            $directories[$key] = $directory
        }
    }
    if ($Manifest.components.ContainsKey($ShortName)) {
        foreach ($directory in @($Manifest.components[$ShortName].emptyDirectories | Where-Object { $_ })) {
            $directories[(ConvertTo-ComponentPathKey -Path $directory)] = $directory
        }
    }
    foreach ($name in @($Manifest.components.Keys | Where-Object { $_ -ne $ShortName })) {
        foreach ($path in @(@($Manifest.components[$name].files) + @($Manifest.components[$name].emptyDirectories) | Where-Object { $_ })) {
            # ほかの部品のファイルは多いため、時間のかかる関数を呼び出しません。ハッシュテーブルは大文字と小文字を区別しません。
            $directories.Remove(([string]$path).Replace('/', '\').TrimEnd('\'))
        }
    }

    $removed = @{}
    $linkCache = @{}
    # 下のディレクトリのパスは、必ず上位のディレクトリのパスより長くなります。
    foreach ($key in @($directories.Keys | Sort-Object -Property Length -Descending)) {
        $path = Join-Path $InstallDir $directories[$key]
        $existingPath = Resolve-ExistingPath -Path $path
        if (-not $existingPath -or -not [System.IO.Directory]::Exists($existingPath)) { continue }
        if (Get-PathLinks -RootPath $InstallDir -Paths @($path) -IncludeSelf -Cache $linkCache) { continue }
        try {
            if ([System.IO.Directory]::EnumerateFileSystemEntries($existingPath).GetEnumerator().MoveNext()) { continue }
        } catch {
            continue
        }
        if ((Remove-DirectoryTree -Path $path -OnlyIfEmpty).Success) { $removed[$key] = $directories[$key] }
    }
    # 上位のディレクトリも削除した場合は、最も上のものだけを示します。
    foreach ($key in @($removed.Keys | Sort-Object)) {
        $index = $key.LastIndexOf('\')
        if ($index -lt 0 -or -not $removed.ContainsKey($key.Substring(0, $index))) { Write-Host "    Removed directory: $($removed[$key])" }
    }
}

# 導入の途中で失敗した部品が置いたファイルを削除します。適用し直すと最初から導入できるようにするためです。
# 対象は Get-ComponentPlacedFiles の範囲だけです。削除できないファイルがあれば、画面に示し、次の適用で消せるよう記録に残します。
function Remove-IncompleteComponentFiles {
    param(
        [string]$ShortName,
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    try {
        $files = @(Get-ComponentPlacedFiles -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest)
    } catch {
        # 範囲が分からないため削除せず、記録をそのまま残します。次に記録を読み込むときに、範囲を求め直します。
        Write-Host "    Error: フォルダーの中を調べられないため、導入の途中のファイルを残します: $($_.Exception.Message)" -ForegroundColor Red
        return
    }
    $componentData = $Manifest.components[$ShortName]
    $componentData.files = @()
    $componentData.Remove("placementDirectory")
    $componentData.Remove("existingFiles")
    if ($files.Count -eq 0 -and @($componentData.emptyDirectories | Where-Object { $_ }).Count -eq 0) { return }
    Write-Host "  導入の途中のファイルを削除中..."
    Remove-FontRegistrationsPointingToPath -Path @($files | ForEach-Object { Join-Path $InstallDir $_ })
    $componentData.files = @($files | Where-Object { -not (Remove-ComponentPath -Path (Join-Path $InstallDir $_) -Name $_ -Quiet) })
    Remove-ComponentEmptyDirectories -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest -Files $files
}

# インストール成果物を削除します。対象は Get-ComponentRemovalTargets の一覧です。
# 戻り値: すべて削除できれば $true。1 つでも削除できなければ、その時点で止めて $false を返します。
function Remove-ComponentInstalledFiles {
    param(
        [string]$ShortName,
        [hashtable]$PackageConfig,
        [string]$InstallDir,
        [hashtable]$Manifest,
        [string[]]$Files = @()
    )

    # MSI でインストールしたものは msiexec /x で削除し、製品登録と MSI が追加した PATH も取り除きます。
    if ((Test-ComponentOfficialRooted -PackageConfig $PackageConfig) -and [string]$PackageConfig.ExtractStrategy -eq "MsiInstall") {
        Invoke-MsiProductUninstall -Config $PackageConfig | Out-Null
    }

    $pathDirs = @(if ($Manifest.components.ContainsKey($ShortName)) { $Manifest.components[$ShortName].pathDirs })
    $targets = @(Get-ComponentRemovalTargets -ShortName $ShortName -PackageConfig $PackageConfig -InstallDir $InstallDir -Manifest $Manifest -Files $Files -PathDirs $pathDirs)
    # 変更を始める前にも確かめますが、計画に現れない部品 (参照元がなくなった非表示の依存先) もあるため、消す直前にも確かめます。
    $link = Get-PathLinks -RootPath $InstallDir -Paths @($targets | ForEach-Object { $_.Path }) | Select-Object -First 1
    if ($link) {
        $description = Get-LinkDescription -RootPath $InstallDir -Path $link
        Write-Host "    Error: 削除するファイルがリンクの先にあります: $($description.Item) (リンクの先: $($description.Target))" -ForegroundColor Red
        return $false
    }
    $rootDir = Get-ComponentRootDirectory -InstallDir $InstallDir -PackageConfig $PackageConfig
    # 前の適用が途中で止まってファイルがなくなった場合も登録を残さないよう、記録と検出用のファイルのパスも指定します。
    $knownNames = @($Files) + @(if ($PackageConfig.ContainsKey("DetectFiles")) { $PackageConfig.DetectFiles })
    Remove-FontRegistrationsPointingToPath -Path (@($targets | ForEach-Object { $_.Path }) +
        @($knownNames | Where-Object { $_ } | ForEach-Object { Join-Path $rootDir $_ }))

    foreach ($target in $targets) {
        if (-not (Remove-ComponentPath -Path $target.Path -Name $target.Name)) { return $false }
    }

    if (-not (Test-ComponentOfficialRooted -PackageConfig $PackageConfig)) {
        Remove-ComponentEmptyDirectories -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest -Files (@($Files) + @($targets | ForEach-Object { $_.Name }))
    }
    return $true
}

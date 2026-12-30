# ArchiveExtraction.ps1
# 各抽出戦略で共通利用されるアーカイブ展開・パス解決ヘルパー

# アーカイブファイルのゾーン識別子 (Mark-of-the-Web) を解除
function Unblock-ArchiveFile {
    param([string]$ArchiveFile)

    try {
        Unblock-File -Path $ArchiveFile -ErrorAction SilentlyContinue
    } catch {
        # ゾーン識別子の解除に失敗した場合も処理を継続
    }
}

# ZIP から、指定したパス (ファイル、またはディレクトリの配下すべて) のファイルだけを取り出し
# パスは ZIP のルートからの相対パスで、大文字と小文字を区別しません。
# ファイルが 1 つもないパスがあれば、配布物の構成が変わったと判断して例外を送出します。
function Expand-ZipIncludePaths {
    param(
        [string]$ZipPath,
        [string]$DestinationPath,
        [string[]]$IncludePaths
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $paths = @($IncludePaths | ForEach-Object { ($_ -replace '\\', '/').Trim('/') })
    $foundPaths = @{}
    $separator = [System.IO.Path]::DirectorySeparatorChar
    $root = [System.IO.Path]::GetFullPath($DestinationPath).TrimEnd('\', '/') + $separator

    $archive = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $archive.Entries) {
            $entryName = $entry.FullName -replace '\\', '/'
            # 末尾が区切り文字のエントリはディレクトリです。空のディレクトリは導入先に作らないため、取り出しません。
            if ($entryName.EndsWith('/')) { continue }

            $includePath = $null
            foreach ($path in $paths) {
                if ($entryName -eq $path -or $entryName.StartsWith("$path/", [StringComparison]::OrdinalIgnoreCase)) {
                    $includePath = $path
                    break
                }
            }
            if (-not $includePath) { continue }
            $foundPaths[$includePath] = $true

            # 「..」などを含むエントリで、展開先の外へ書き込まないことを確かめます。
            $filePath = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $entryName.Replace([char]'/', $separator)))
            if (-not $filePath.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
                throw "The archive entry is outside the destination directory: $entryName"
            }
            [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($filePath)) | Out-Null
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $filePath, $false)
        }
    } finally {
        $archive.Dispose()
    }

    $missingPaths = @($paths | Where-Object { -not $foundPaths.ContainsKey($_) })
    if ($missingPaths.Count -gt 0) {
        throw "ArchiveIncludePaths のパスが配布物にありません: $($missingPaths -join ', ')"
    }
}

# アーカイブを一時ディレクトリに展開 (拡張子に応じて .NET の ZipFile または tar.exe を使用)
# IncludePaths を指定すると、そのパスのファイルだけを取り出します (ZIP だけに対応)。
function Expand-ArchiveToTemp {
    param(
        [string]$ArchiveFile,
        [string]$TempDir,
        [string[]]$IncludePaths = @()
    )

    if (Test-Path $TempDir) {
        Remove-Item -Path $TempDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $TempDir | Out-Null

    $fileExtension = [System.IO.Path]::GetExtension($ArchiveFile).ToLower()
    $includePathList = @($IncludePaths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($includePathList.Count -gt 0 -and $fileExtension -ne ".zip") {
        throw "ArchiveIncludePaths is supported only for .zip files: $ArchiveFile"
    }

    if ($fileExtension -eq ".zip") {
        # Expand-Archive は PSModulePath の状態によって PowerShell 7 用の Microsoft.PowerShell.Archive (1.2.x) が
        # Windows PowerShell 5.1 に読み込まれ、ExtractToDirectory の引数不一致で失敗するため、.NET の API を直接使用
        # (展開先は直前に作成した空のディレクトリのため、上書き指定は不要)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $sessionPath = $ExecutionContext.SessionState.Path
        $zipPath = $sessionPath.GetUnresolvedProviderPathFromPSPath($ArchiveFile)
        $destinationPath = $sessionPath.GetUnresolvedProviderPathFromPSPath($TempDir)
        if ($includePathList.Count -gt 0) {
            Expand-ZipIncludePaths -ZipPath $zipPath -DestinationPath $destinationPath -IncludePaths $includePathList
        } else {
            [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $destinationPath)
        }
    }
    elseif ($fileExtension -in @(".7z", ".zst", ".xz")) {
        $tarPath = "$env:WINDIR\System32\tar.exe"
        if (Test-Path $tarPath) {
            Write-Host "    Using Windows built-in tar.exe (libarchive) for $fileExtension extraction..."

            $absoluteArchive = (Resolve-Path $ArchiveFile).Path
            $absoluteTempDir = (Resolve-Path $TempDir).Path

            $exitCode = Invoke-ExternalCommand -FilePath $tarPath -ArgumentList @("-xf", $absoluteArchive, "-C", $absoluteTempDir)

            if ($exitCode -ne 0) {
                throw "tar.exe extraction failed with exit code: $exitCode"
            }

            Write-Host "    Successfully extracted $fileExtension file using tar.exe"
        } else {
            throw "tar.exe not found at expected location: $tarPath"
        }
    }
    else {
        throw "Unsupported file type: $fileExtension"
    }
}

# 展開先一時ディレクトリからソースルートパスを特定
function Get-ExtractedSourcePath {
    param([string]$TempDir)

    $extractedItems = Get-ChildItem -Path $TempDir
    $extractedFolders = $extractedItems | Where-Object { $_.PSIsContainer }

    if (-not $extractedFolders -and ($extractedItems | Where-Object { -not $_.PSIsContainer })) {
        # サブディレクトリが存在せずファイルのみの場合は TempDir を返却
        return $TempDir
    }
    elseif ($extractedFolders.Count -eq 1) {
        # 単一のルートディレクトリが存在する場合はそのフルパスを返却
        return $extractedFolders[0].FullName
    }
    elseif ($extractedFolders.Count -gt 1) {
        # 複数のディレクトリが存在する場合は TempDir を返却
        return $TempDir
    }

    return $null
}

# 1 つのファイルを配置先へコピー (配置先のディレクトリがなければ作成)
# 使用中のファイルへのコピーの失敗などは終了しないエラーのため、-ErrorAction Stop で例外にします。
# 古いファイルが残ったまま、またはファイルが不足したまま、導入の成功として記録しないためです。
function Copy-ComponentFile {
    param(
        [string]$SourcePath,
        [string]$DestinationPath,
        [switch]$UseLongPath
    )

    $destinationDir = Split-Path $DestinationPath -Parent
    if ($UseLongPath) {
        if (-not (New-LongPathDirectory -Path $destinationDir) -or
            -not (Copy-LongPathFile -SourcePath $SourcePath -DestinationPath $DestinationPath)) {
            throw "Failed to copy '$DestinationPath'"
        }
        return
    }

    try {
        if ($destinationDir -and -not (Test-Path -LiteralPath $destinationDir)) {
            New-Item -ItemType Directory -Path $destinationDir -Force -ErrorAction Stop | Out-Null
        }
        Copy-FileWithRetry -SourcePath $SourcePath -DestinationPath $DestinationPath
    } catch {
        throw "Failed to copy '$DestinationPath': $($_.Exception.Message)"
    }
}

# 展開したディレクトリの配下のファイルを、相対パスを保って配置先へコピー
# FilePattern はファイル名の正規表現、RenameFiles はファイル名の置き換え、Flatten は配置先の直下への配置の指定です。
# FilePattern も Flatten も指定しない場合は、配布物の構成をそのまま写すため、空のディレクトリも作成します。
# OpenCppCoverage の Plugins\Exporter のように、空のディレクトリがないと起動できない部品があるためです。
# ReplaceDirectories (配置先からの相対パス) は、写す前に、以前の中身を残さず取り除くディレクトリです。
# 対象のファイルが 1 つもなければ、部品を使えないため例外にします。戻り値: 配置したファイルの相対パス
function Copy-ExtractedFiles {
    param(
        [string]$SourceDir,
        [string]$DestinationDir,
        [string]$FilePattern = "",
        [hashtable]$RenameFiles = $null,
        [switch]$Flatten,
        [switch]$UseLongPath,
        [string[]]$ReplaceDirectories = @()
    )

    $sourceRoot = (Resolve-Path -LiteralPath $SourceDir -ErrorAction Stop).ProviderPath
    $items = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -ErrorAction Stop)
    $files = @($items | Where-Object { -not $_.PSIsContainer -and (-not $FilePattern -or $_.Name -match $FilePattern) })
    if ($files.Count -eq 0) {
        throw "No file to install was found in '$SourceDir' (FilePattern: '$FilePattern')"
    }

    $relativePaths = @(foreach ($file in $files) {
        $relativePath = if ($Flatten) { $file.Name } else { $file.FullName.Substring($sourceRoot.Length).TrimStart('\', '/') }
        if ($RenameFiles -and $RenameFiles.ContainsKey($file.Name)) {
            $newName = [string]$RenameFiles[$file.Name]
            $parentDir = Split-Path $relativePath -Parent
            $relativePath = if ($parentDir) { Join-Path $parentDir $newName } else { $newName }
            Write-Host "    Renaming: $($file.Name) -> $newName"
        }
        $relativePath
    })
    $destinationPaths = @($relativePaths | ForEach-Object { Join-Path $DestinationDir $_ })

    # 配下にファイルが 1 つもないディレクトリです。ファイルのあるディレクトリは、ファイルを写すときに作ります。
    $emptyDirectories = @(if (-not $FilePattern -and -not $Flatten) {
        $parentDirectories = @{}
        foreach ($file in $files) {
            # 長いパスで例外になる .NET Framework の Path と FileInfo.DirectoryName は使いません。
            $directory = $file.FullName
            while ($true) {
                $directory = $directory.Substring(0, $directory.LastIndexOfAny([char[]]@('\', '/')))
                if ($directory.Length -le $sourceRoot.Length -or $parentDirectories.ContainsKey($directory)) { break }
                $parentDirectories[$directory] = $true
            }
        }
        $items | Where-Object { $_.PSIsContainer -and -not $parentDirectories.ContainsKey($_.FullName) } |
            ForEach-Object { Join-Path $DestinationDir $_.FullName.Substring($sourceRoot.Length).TrimStart('\', '/') }
    })

    if ($ReplaceDirectories.Count -gt 0) {
        # 取り除いた後では、リンクがあったことが分かりません。
        Assert-ComponentPlacementPaths -Paths ($destinationPaths + $emptyDirectories)
        foreach ($directory in $ReplaceDirectories) {
            $directoryPath = Join-Path $DestinationDir $directory
            if (-not (Test-Path -LiteralPath $directoryPath)) { continue }
            $removal = Remove-DirectoryTree -Path $directoryPath
            if (-not $removal.Success) { throw $removal.ErrorMessage }
        }
    }
    Register-ComponentPlacement -Paths $destinationPaths -EmptyDirectories $emptyDirectories

    foreach ($directory in $emptyDirectories) {
        if ($UseLongPath) {
            if (-not (New-LongPathDirectory -Path $directory)) { throw "Failed to create '$directory'" }
        } elseif (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -ItemType Directory -Path $directory -Force -ErrorAction Stop | Out-Null
        }
    }
    for ($i = 0; $i -lt $files.Count; $i++) {
        Copy-ComponentFile -SourcePath $files[$i].FullName -DestinationPath $destinationPaths[$i] -UseLongPath:$UseLongPath
        $relativePaths[$i]
    }
}

# 抽出後処理 (PostExtract) でコピーする追加ファイルのパスを解決
function Resolve-PostExtractSourcePath {
    param(
        [string]$SourcePath,
        [string]$ScriptDir = ""
    )

    if ([string]::IsNullOrWhiteSpace($SourcePath)) {
        return $SourcePath
    }

    if ([System.IO.Path]::IsPathRooted($SourcePath)) {
        return $SourcePath
    }

    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($ScriptDir)) {
        $repositoryRoot = Split-Path -Parent $ScriptDir
        if (-not [string]::IsNullOrWhiteSpace($repositoryRoot)) {
            $candidates += Join-Path $repositoryRoot $SourcePath
        }
    }
    $candidates += $SourcePath

    foreach ($candidate in @($candidates | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }

    return $candidates[0]
}

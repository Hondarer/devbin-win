# TargetDirectoryStrategy.ps1
# VersionNormalized および TargetDirectory 戦略: 指定ターゲットディレクトリへの展開

# VersionNormalized 戦略: フォルダ名からバージョン番号を抽出し、正規化名ターゲットディレクトリへ展開
function Invoke-VersionNormalizedExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [string]$VersionPattern,
        [string]$TargetDirectory
    )

    Unblock-ArchiveFile $ArchiveFile
    Expand-ArchiveToTemp -ArchiveFile $ArchiveFile -TempDir $TempDir

    $sourcePath = Get-ExtractedSourcePath $TempDir
    if (-not $sourcePath) {
        throw "Extracted folder not found"
    }

    $sourceFolder = $null

    if ((Split-Path $sourcePath -Leaf) -match $VersionPattern) {
        $sourceFolder = Get-Item $sourcePath
        Write-Host "    Source path matches pattern: $($sourceFolder.Name)"
    } else {
        $sourceFolder = Get-ChildItem -Path $sourcePath -Directory | Where-Object { $_.Name -match $VersionPattern } | Select-Object -First 1
        if ($sourceFolder) {
            Write-Host "    Found folder matching pattern: $($sourceFolder.Name)"
        }
    }

    if (-not $sourceFolder) {
        throw "Source folder matching pattern not found: $VersionPattern"
    }

    if ($sourceFolder.Name -match $VersionPattern) {
        $versionPart = $matches[1]
        $targetFolderName = $TargetDirectory -replace '\{0\}', $versionPart
        $targetPath = Join-Path $BinDir $targetFolderName

        Write-Host "    Creating target directory: $targetFolderName"
        Copy-ExtractedFiles -SourceDir $sourceFolder.FullName -DestinationDir $targetPath | Out-Null
        Write-Host "    Installed to: $targetPath"
        return $targetPath
    }

    throw "Failed to extract version from folder name"
}

# TargetDirectory 戦略: 一時展開されたファイルを指定ターゲットディレクトリへ配置 (取り出すパスの指定、ファイル名での絞り込み、直下への配置、長いパス対応および事後ディレクトリ作成に対応)
function Invoke-TargetDirectoryExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [hashtable]$Config
    )

    Unblock-ArchiveFile $ArchiveFile
    Expand-ArchiveToTemp -ArchiveFile $ArchiveFile -TempDir $TempDir -IncludePaths $Config.ArchiveIncludePaths

    $targetFolderName = $Config.TargetDirectory
    $targetPath = Join-Path $BinDir $targetFolderName

    Write-Host "    Creating target directory: $targetFolderName"
    Write-Host "    Copying files from temp directory: $TempDir"
    Copy-ExtractedFiles -SourceDir $TempDir -DestinationDir $targetPath -FilePattern $Config.FilePattern -Flatten:([bool]$Config.Flatten) -UseLongPath:([bool]$Config.UseLongPathSupport) | Out-Null

    Write-Host "    Installed to: $targetPath"

    # 抽出後処理 (PostExtract): 追加ディレクトリの作成
    if ($Config.PostExtract -and $Config.PostExtract.CreateDirectories) {
        foreach ($dir in $Config.PostExtract.CreateDirectories) {
            $dirPath = Join-Path $targetPath $dir
            if (!(Test-Path $dirPath)) {
                New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
                Write-Host "    Created directory: $dir"
            }
        }
    }

    return $targetPath
}

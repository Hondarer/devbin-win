# SubdirectoryStrategy.ps1
# Subdirectory および SubdirectoryToTarget 戦略: アーカイブ内の特定サブディレクトリを抽出

# Subdirectory 戦略: 指定サブディレクトリ配下のファイルを bin ディレクトリ直下へ抽出 (リネームおよびパターン一致対応)
function Invoke-SubdirectoryExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [string]$ExtractPath,
        [string]$FilePattern = $null,
        [hashtable]$RenameFiles = $null
    )

    Unblock-ArchiveFile $ArchiveFile
    Expand-ArchiveToTemp -ArchiveFile $ArchiveFile -TempDir $TempDir

    $sourcePath = Get-ExtractedSourcePath $TempDir
    if (-not $sourcePath) {
        throw "Extracted folder not found"
    }

    # アーカイブ内の指定サブディレクトリを探索
    $subDirPath = $null
    $extractPathNormalized = $ExtractPath -replace '/', '\'

    if ($sourcePath -eq $TempDir) {
        $possiblePath = Join-Path $TempDir $extractPathNormalized
        if (Test-Path $possiblePath) {
            $subDirPath = $possiblePath
        }
    } else {
        $possiblePath = Join-Path $sourcePath $extractPathNormalized
        if (Test-Path $possiblePath) {
            $subDirPath = $possiblePath
        }
    }

    if (-not $subDirPath) {
        throw "Subdirectory not found: $ExtractPath"
    }

    # 絶対パスへ正規化
    $subDirPath = (Resolve-Path $subDirPath).Path

    Write-Host "    Extracting from subdirectory: $subDirPath"

    if ($FilePattern) {
        Write-Host "    Filtering files with pattern: $FilePattern"
    }
    Copy-ExtractedFiles -SourceDir $subDirPath -DestinationDir $BinDir -FilePattern $FilePattern -RenameFiles $RenameFiles | Out-Null

    return $true
}

# SubdirectoryToTarget 戦略: アーカイブ内の指定サブディレクトリを bin 配下のターゲットディレクトリへ展開
function Invoke-SubdirectoryToTargetExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [string]$ExtractPath,
        [string]$TargetDirectory
    )

    Unblock-ArchiveFile $ArchiveFile
    Expand-ArchiveToTemp -ArchiveFile $ArchiveFile -TempDir $TempDir

    $sourcePath = Get-ExtractedSourcePath $TempDir
    if (-not $sourcePath) {
        throw "Extracted folder not found"
    }

    # アーカイブ内の指定サブディレクトリを探索
    $subDirPath = $null
    $extractPathNormalized = $ExtractPath -replace '/', '\'

    if ($sourcePath -eq $TempDir) {
        $possiblePath = Join-Path $TempDir $extractPathNormalized
        if (Test-Path $possiblePath) {
            $subDirPath = $possiblePath
        }
    } else {
        $possiblePath = Join-Path $sourcePath $extractPathNormalized
        if (Test-Path $possiblePath) {
            $subDirPath = $possiblePath
        }
    }

    if (-not $subDirPath) {
        throw "Subdirectory not found: $ExtractPath"
    }

    # 絶対パスへ正規化
    $subDirPath = (Resolve-Path $subDirPath).Path

    $targetPath = Join-Path $BinDir $TargetDirectory
    Write-Host "    Creating target directory: $TargetDirectory"
    Write-Host "    Extracting from subdirectory: $subDirPath"
    Write-Host "    Target directory: $targetPath"

    Copy-ExtractedFiles -SourceDir $subDirPath -DestinationDir $targetPath | Out-Null

    Write-Host "    Installed to: $targetPath"
    return $true
}

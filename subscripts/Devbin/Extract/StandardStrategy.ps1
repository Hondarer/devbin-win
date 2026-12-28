# StandardStrategy.ps1
# Standard 戦略: アーカイブを展開し、内容を bin ディレクトリへフラットに配置

# Standard 抽出戦略の実行 (アーカイブを展開し、ディレクトリ構造を保持してファイルを配置)
function Invoke-StandardExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir
    )

    Unblock-ArchiveFile $ArchiveFile
    Expand-ArchiveToTemp -ArchiveFile $ArchiveFile -TempDir $TempDir

    $sourcePath = Get-ExtractedSourcePath $TempDir
    if (-not $sourcePath) {
        throw "Extracted folder not found"
    }

    Write-Host "    Extracted folder: $sourcePath"

    # node_modules/<name> は上書きコピーだと旧 npm の残骸が残る。アーカイブ側にあるパッケージディレクトリは先に置き換える。
    $sourceNodeModules = Join-Path $sourcePath "node_modules"
    $packageDirectories = @(if (Test-Path -LiteralPath $sourceNodeModules -PathType Container) {
        Get-ChildItem -LiteralPath $sourceNodeModules -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { Join-Path "node_modules" $_.Name }
    })

    Copy-ExtractedFiles -SourceDir $sourcePath -DestinationDir $BinDir -Flatten:($sourcePath -eq $TempDir) -ReplaceDirectories $packageDirectories | Out-Null

    return $true
}

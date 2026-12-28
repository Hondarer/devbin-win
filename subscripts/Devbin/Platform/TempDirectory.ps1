# TempDirectory.ps1
# 一時領域の作成とクリーンアップ処理
#
# 実行単位で独立した一時領域を割り当て、削除対象の絶対パスを検証した上で安全に削除します。
# 固定名の一時ディレクトリを使用すると、並行実行や作業ディレクトリの違いによって
# 意図しないディレクトリを誤って削除するリスクがあるため使用を避けます。

# 実行単位で独立した一時ディレクトリを作成
function New-DevbinTempDirectory {
    param([string]$Prefix = "devbin")

    for ($attempt = 1; $attempt -le 10; $attempt++) {
        $path = Join-Path ([System.IO.Path]::GetTempPath()) ("$Prefix-" + (New-TempDirectoryNumber))
        if (Test-Path -LiteralPath $path) { continue }
        try {
            # -Force を付けないため、確認の直後に同じ名前で作られていれば例外になります。
            New-Item -ItemType Directory -Path $path -ErrorAction Stop | Out-Null
            return $path
        } catch {
            if (-not (Test-Path -LiteralPath $path)) { throw }
        }
    }
    throw "Failed to create a temporary directory: $Prefix"
}

# 一時ディレクトリの名前に付ける番号 (8 桁の 16 進数)
# 配布物をこの下へ展開するため、短くします。長いと、ユーザー名と配布物の中のパスによっては、パスの上限 (259 文字) を超えます。
# see: https://learn.microsoft.com/en-us/windows/win32/fileio/maximum-file-path-limitation
function New-TempDirectoryNumber {
    return [Guid]::NewGuid().ToString("N").Substring(0, 8)
}

# 一時ディレクトリの削除
# 一時領域のルート外部を指している場合は安全のため削除を中止
function Remove-DevbinTempDirectory {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return
    }

    try {
        $fullPath = [System.IO.Path]::GetFullPath($Path)
        $tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\', '/')
    } catch {
        Write-Host "Warning: 一時ディレクトリのパスを解決できません: $Path" -ForegroundColor Yellow
        return
    }

    if ($fullPath.TrimEnd('\', '/') -eq $tempRoot -or
        -not $fullPath.StartsWith(($tempRoot + [System.IO.Path]::DirectorySeparatorChar), [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "Warning: 一時領域の外を指しているため削除しません: $fullPath" -ForegroundColor Yellow
        return
    }

    if (Test-Path $fullPath) {
        Remove-Item $fullPath -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# PackageHash.ps1
# 配布物の SHA-256 の計算と、packages.psd1 の定義 (Sha256) との照合

# 定義の Sha256 が、64 桁の 16 進数かを判定
function Test-Sha256Text {
    param([string]$Value)

    return ($Value -match '\A[0-9A-Fa-f]{64}\z')
}

# ファイルの SHA-256 を、小文字の 16 進数で返却
function Get-FileSha256 {
    param([string]$Path)

    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $algorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($fullPath)
        try {
            return ([BitConverter]::ToString($algorithm.ComputeHash($stream)) -replace '-', '').ToLowerInvariant()
        } finally {
            $stream.Dispose()
        }
    } finally {
        $algorithm.Dispose()
    }
}

# 配布物を用意できない理由を表すオブジェクトを生成
# ExpectedSha256 と ActualSha256 は、SHA-256 が一致しない場合だけ設定します。
function New-PackageSourceFailure {
    param(
        [string]$ShortName = "",
        [string]$Message,
        [string]$ExpectedSha256 = "",
        [string]$ActualSha256 = ""
    )

    return [PSCustomObject]@{
        ShortName      = $ShortName
        Message        = $Message
        ExpectedSha256 = $ExpectedSha256
        ActualSha256   = $ActualSha256
    }
}

# ファイルの SHA-256 を定義の値と照合
# 戻り値: 一致すれば $null。一致しなければ、定義の値と実際の値を含む New-PackageSourceFailure のオブジェクト
# Sha256 が空の場合は照合しません。定義に Sha256 がない配布物は、一覧の読み込みの検査 (Test-PackageCatalog) でエラーにします。
function Get-Sha256Mismatch {
    param(
        [string]$Path,
        [string]$Sha256,
        [string]$ShortName = ""
    )

    if ([string]::IsNullOrWhiteSpace($Sha256)) { return $null }

    $actual = Get-FileSha256 -Path $Path
    if ($actual -eq $Sha256) { return $null }

    $expected = $Sha256.ToLowerInvariant()
    return New-PackageSourceFailure -ShortName $ShortName -ExpectedSha256 $expected -ActualSha256 $actual `
        -Message "SHA-256 が一致しません (定義: $expected、実際: $actual)"
}

# 部品の配布物を、packages.psd1 の Sha256 と照合。戻り値は Get-Sha256Mismatch と同じ
function Get-PackageArchiveMismatch {
    param(
        [hashtable]$PackageConfig,
        [string]$ArchiveFile
    )

    if ([string]::IsNullOrWhiteSpace($ArchiveFile)) { return $null }
    return Get-Sha256Mismatch -Path $ArchiveFile -Sha256 ([string]$PackageConfig.Sha256) -ShortName ([string]$PackageConfig.ShortName)
}

# FileDownload.ps1
# ファイルダウンロード共通処理
#
# ダウンロード失敗時に既存ファイルを破損させないよう、一時ファイルへ受信完了した後に置換します。

# 配布元の一時的な失敗に備えて、取得を試す回数と、次に試すまでの秒数
$script:DownloadAttemptCount = 3
$script:DownloadRetryIntervalSeconds = 5

# SourceForge のリダイレクトおよびメタ更新タグから実際のダウンロード URL を解決
function Get-SourceForgeDownloadUrl {
    param([string]$Url)

    try {
        $ProgressPreference = 'SilentlyContinue'
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -ErrorAction Stop

        # meta refresh タグからリダイレクト先 URL を抽出
        if ($response.Content -match '<meta[^>]+http-equiv="refresh"[^>]+content="\d+;\s*url=([^"]+)"') {
            $downloadUrl = $matches[1]
            # HTML エンティティのデコード (&amp; -> &)
            $downloadUrl = $downloadUrl -replace '&amp;', '&'
            return $downloadUrl
        }

        # ダイレクトダウンロード URL の構築
        if ($Url -match 'sourceforge\.net/projects/([^/]+)/files/(.+)/download') {
            $project = $matches[1]
            $filePath = $matches[2]
            return "https://downloads.sourceforge.net/project/$project/$filePath"
        }

        return $Url
    } catch {
        return $Url
    }
}

# 指定 URL からファイルを 1 回だけ取得し、一時ファイルへ保存
function Invoke-FileDownload {
    param(
        [string]$Url,
        [string]$OutputPath,
        [hashtable]$Headers = @{}
    )

    $downloadUrl = $Url
    if ($Url -match 'sourceforge\.net/projects/.+/files/.+/download') {
        $downloadUrl = Get-SourceForgeDownloadUrl -Url $Url
        Write-Host "    Resolved to: $downloadUrl"
    }

    $requestArgs = @{
        Uri             = $downloadUrl
        OutFile         = $OutputPath
        UseBasicParsing = $true
        ErrorAction     = 'Stop'
    }
    if ($Headers -and $Headers.Count -gt 0) {
        $requestArgs.Headers = $Headers
    }

    Invoke-WebRequest @requestArgs
}

# 指定 URL からファイルをダウンロードして保存
# 既存ファイルは -Force 指定時のみ上書き。取得失敗時は既存ファイルを保持
# Sha256 を指定した場合は、取得したファイルを保存の前に照合します。既存ファイルも照合し、一致しなければ取得し直します。
# 取得に失敗した場合と、取得したファイルの SHA-256 が一致しない場合は、間隔を空けて試し直します。
# GitHub のリリースの URL では、試し直しても取得できなければ、最後に GitHub の API から 1 回だけ取得します。
# 保存先への配置の失敗は、取得し直しても直らないため試し直しません。
function Save-DownloadedFile {
    param(
        [string]$Url,
        [string]$OutputPath,
        [hashtable]$Headers = @{},
        [switch]$Force,
        [string]$Sha256 = "",
        # 呼び出し元へ、最後の失敗の理由を返します (New-PackageSourceFailure のオブジェクトを Failure に設定)。
        [hashtable]$Outcome = @{}
    )

    $fileName = Split-Path $OutputPath -Leaf

    if ((Test-Path $OutputPath) -and -not $Force) {
        $mismatch = Get-Sha256Mismatch -Path $OutputPath -Sha256 $Sha256
        if (-not $mismatch) {
            Write-Host "  $fileName already exists. Skipping."
            return $true
        }
        Write-Host "  ${fileName}: SHA-256 が一致しないため、取得し直します (定義: $($mismatch.ExpectedSha256)、実際: $($mismatch.ActualSha256))" -ForegroundColor Yellow
    }

    # ダウンロード途中の不完全ファイルによる既存破損を防ぐため、一時ファイルを経由して配置
    $temporaryPath = "$OutputPath.download"
    $originalProgressPreference = $ProgressPreference
    $failure = $null

    try {
        Write-Host "  Downloading $fileName..."

        # Invoke-WebRequest のプログレス表示に伴うスループット低下を回避するため非表示化
        $ProgressPreference = 'SilentlyContinue'

        $canUseGitHubApi = $null -ne (Get-GitHubReleaseUrlParts -Url $Url)
        $totalAttempts = $script:DownloadAttemptCount + $(if ($canUseGitHubApi) { 1 } else { 0 })
        for ($attempt = 1; $attempt -le $totalAttempts; $attempt++) {
            $failure = $null
            try {
                if (Test-Path $temporaryPath) {
                    Remove-Item $temporaryPath -Force -ErrorAction SilentlyContinue
                }

                if ($attempt -le $script:DownloadAttemptCount) {
                    Invoke-FileDownload -Url $Url -OutputPath $temporaryPath -Headers $Headers
                } else {
                    Write-Host "  GitHub の API から $fileName を取得します..."
                    Save-GitHubReleaseAsset -Url $Url -OutputPath $temporaryPath
                }

                if (-not (Test-Path $temporaryPath)) {
                    throw "Download failed"
                }

                $failure = Get-Sha256Mismatch -Path $temporaryPath -Sha256 $Sha256
                if ($failure) { throw $failure.Message }

                break
            } catch {
                if (-not $failure) { $failure = New-PackageSourceFailure -Message $_.Exception.Message }
                if ($attempt -ge $totalAttempts) {
                    throw
                }
                if ($attempt -lt $script:DownloadAttemptCount) {
                    Write-Host "  $fileName の取得に失敗しました ($attempt / $($script:DownloadAttemptCount) 回目)。$($script:DownloadRetryIntervalSeconds) 秒後に取得し直します: $($failure.Message)" -ForegroundColor Yellow
                    Start-Sleep -Seconds $script:DownloadRetryIntervalSeconds
                } else {
                    Write-Host "  $fileName の取得に失敗しました ($attempt / $($script:DownloadAttemptCount) 回目): $($failure.Message)" -ForegroundColor Yellow
                }
            }
        }

        Move-Item -LiteralPath $temporaryPath -Destination $OutputPath -Force -ErrorAction Stop

        $fileSizeMB = [math]::Round((Get-Item $OutputPath).Length / 1MB, 2)
        Write-Host "  $fileName download completed. (${fileSizeMB} MB)"
        return $true
    } catch {
        $Outcome.Failure = if ($failure) { $failure } else { New-PackageSourceFailure -Message $_.Exception.Message }
        Write-Host "  $fileName download failed: $($_.Exception.Message)" -ForegroundColor Red
        if (Test-Path $OutputPath) {
            Write-Host "  既存のファイルはそのまま残します: $fileName" -ForegroundColor Yellow
        }
        return $false
    } finally {
        if (Test-Path $temporaryPath) {
            Remove-Item $temporaryPath -Force -ErrorAction SilentlyContinue
        }
        $ProgressPreference = $originalProgressPreference
    }
}

# packages ディレクトリ配下の全ファイルからゾーン識別子 (Mark-of-the-Web) を解除
function Unblock-PackageFiles {
    param([string]$PackagesDir)

    try {
        $allFiles = Get-ChildItem -Path $PackagesDir -File -Recurse -ErrorAction SilentlyContinue
        if ($allFiles) {
            $allFiles | Unblock-File -ErrorAction SilentlyContinue
            Write-Host "Unblocked $($allFiles.Count) file(s)."
        }
    } catch {
        Write-Host "  Warning: Failed to unblock some files: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

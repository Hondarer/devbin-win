# PowerShell 7 事後セットアップ スクリプト
# pwsh.exe からアイコンリソースを抽出し pwsh.ico を生成
# パラメーター: $TargetPath - PowerShell 7 のインストール先ディレクトリ

param(
    [Parameter(Mandatory=$true)]
    [string]$TargetPath
)

Write-Host "Running PowerShell 7 post-setup..."

$exePath = Join-Path $TargetPath "pwsh.exe"
$icoPath = Join-Path $TargetPath "pwsh.ico"

if (-not (Test-Path $exePath)) {
    Write-Host "Error: pwsh.exe not found: $exePath" -ForegroundColor Red
    exit 1
}

Add-Type -AssemblyName System.Drawing

$icon = $null
$stream = $null
try {
    $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($exePath)
    $stream = [System.IO.File]::Create($icoPath)
    $icon.Save($stream)
    Write-Host "Icon extracted: $icoPath"
} catch {
    # アイコンがなくても PowerShell は使えるため、警告だけにします。
    Write-Host "Warning: Failed to extract icon: $($_.Exception.Message)" -ForegroundColor Yellow
} finally {
    if ($stream) { $stream.Dispose() }
    if ($icon) { $icon.Dispose() }
}

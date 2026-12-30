# Update-PackageSha256.ps1
# 配布物を取得して SHA-256 を計算し、packages.psd1 の Sha256 へ書くスクリプト
#
# 部品の版を更新したときに、devbin-win を保守する人が使います。
# 実処理は Devbin/Packages/PackageHashUpdate.ps1 が担当します。

param(
    # 対象の ShortName。複数の場合は、カンマで区切ります。
    [Parameter(Mandatory = $true)]
    [string[]]$PackageShortNames
)

try {
    Import-Module (Join-Path $PSScriptRoot "Devbin") -Force -ErrorAction Stop
} catch {
    Write-Host "Error importing Devbin: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
Reset-WindowsPowerShellModulePath | Out-Null

$context = New-DevbinContext -SubscriptsDir $PSScriptRoot
$result = Update-PackageSha256 -ConfigPath $context.ConfigPath -ShortNames $PackageShortNames
if ($result.Success) { exit 0 }

Write-Host ""
foreach ($message in $result.Errors) {
    Write-Host "Error: $message" -ForegroundColor Red
}
exit 1

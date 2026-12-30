# Install-CiTools.ps1
# GitHub Actions の Windows のランナーへ、指定した道具を画面を出さずに導入するスクリプト
#
# ルートの action.yml から呼び出します。開発者の PC では使いません。
# 実処理は Devbin/Install/CiInstall.ps1 が担当します。

param(
    # 道具の短い名前 (packages.psd1 の ShortName)。空白または改行で区切ります。
    [string]$Tools = ""
)

# ログは UTF-8 で読み取られます。Windows PowerShell 5.1 の既定の文字コードでは日本語が化けるため、明示します。
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$missingEnvNames = @("GITHUB_PATH", "GITHUB_ENV", "RUNNER_TEMP" | Where-Object { [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($_)) })
if ($env:GITHUB_ACTIONS -ne "true" -or $missingEnvNames.Count -gt 0) {
    Write-Host "Error: このスクリプトは GitHub Actions 専用です。道具の導入には Manage-Bin.cmd を使ってください。" -ForegroundColor Red
    exit 1
}

# GitHub Actions は、スクリプトの先頭で $ErrorActionPreference を 'stop' に変えます。
# 画面での導入と同じ条件で動かすため、既定値に戻します。モジュールの関数はグローバルの値を参照します。
# see: https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#exit-codes-and-error-action-preference
$global:ErrorActionPreference = "Continue"
$ErrorActionPreference = "Continue"

try {
    Import-Module (Join-Path $PSScriptRoot "Devbin") -Force -ErrorAction Stop
    Reset-WindowsPowerShellModulePath | Out-Null

    $installDir = Join-Path $env:RUNNER_TEMP "devbin-win\bin"
    $context = New-DevbinContext -InstallDir $installDir -SubscriptsDir $PSScriptRoot
    $result = Invoke-CiToolInstall -Tools $Tools -Context $context -PathFile $env:GITHUB_PATH -EnvFile $env:GITHUB_ENV
    $errorMessages = @($result.Errors)
    $succeeded = $result.Success
} catch {
    $errorMessages = @("道具を導入できません: $($_.Exception.Message)")
    $succeeded = $false
}

if ($succeeded) { exit 0 }

Write-Host ""
foreach ($message in $errorMessages) {
    # 「%」と改行は、ワークフロー コマンドの区切りとして解釈されないように置き換えます。
    # see: https://github.com/actions/toolkit/blob/main/packages/core/src/command.ts
    $escaped = $message.Replace("%", "%25").Replace("`r", "%0D").Replace("`n", "%0A")
    Write-Host "::error::$escaped"
}
exit 1

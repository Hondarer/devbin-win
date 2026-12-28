# ExternalCommand.ps1
# 外部のコマンドの実行

# 外部のコマンドを実行し、出力を画面へ送って、終了コードだけを返します。
# 出力が呼び出し元の関数の戻り値に混ざると、失敗しても成功と判定されるためです。
# 成否は終了コードだけで判定します。Windows PowerShell 5.1 では、標準エラーをリダイレクトした状態で ErrorActionPreference が Stop だと、
# 標準エラーへ警告を出しただけのコマンドも例外になるため、実行中は Continue にします。
# see: https://learn.microsoft.com/en-us/powershell/scripting/whats-new/differences-from-windows-powershell (Make $ErrorActionPreference not affect stderr output of native commands)
function Invoke-ExternalCommand {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @()
    )

    $ErrorActionPreference = "Continue"
    # 起動できなかった場合に、以前のコマンドの終了コードで判定しないようにします。
    $global:LASTEXITCODE = $null
    & $FilePath @ArgumentList | Out-Host
    if ($null -eq $LASTEXITCODE) {
        throw "Failed to start: $FilePath"
    }
    return $LASTEXITCODE
}

# 外部のコマンドを、何も表示せずに実行し、終了コードが 0 かを返します。起動できない場合は $false です。
function Test-ExternalCommandSucceeds {
    param(
        [string]$FilePath,
        [string[]]$ArgumentList = @()
    )

    $ErrorActionPreference = "Continue"
    try {
        & $FilePath @ArgumentList 2>$null | Out-Null
    } catch {
        return $false
    }
    return ($LASTEXITCODE -eq 0)
}

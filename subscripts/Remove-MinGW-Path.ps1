# MinGW PATH 動的削除スクリプト (PowerShell)
# Git MinGW バイナリを現在のセッションの PATH から削除します。
# git\bin は、通常はユーザー PATH に含まれているため残します。

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$baseDir = $scriptDir
$ucrtPath = Join-Path $baseDir "git\ucrt64\bin"
$mingwPath = Join-Path $baseDir "git\mingw64\bin"
$usrPath = Join-Path $baseDir "git\usr\bin"

# Git の版によって使うフォルダーが異なるため、両方を対象にします。
$pathsToRemove = @($ucrtPath, $mingwPath, $usrPath)
$currentPathEntries = $env:PATH -split ';'
$newPathEntries = @()
$pathChanged = $false

foreach ($entry in $currentPathEntries) {
    $shouldRemove = $false
    
    foreach ($pathToRemove in $pathsToRemove) {
        if ($entry -eq $pathToRemove) {
            #Write-Host "Removed: $entry"
            $shouldRemove = $true
            $pathChanged = $true
            break
        }
    }
    
    # 削除対象ではなく、かつ空文字でないエントリのみ保持
    if (-not $shouldRemove -and $entry.Trim() -ne "") {
        $newPathEntries += $entry
    }
}

if ($pathChanged) {
    # フィルタリング後の新しい PATH を環境変数に設定
    $env:PATH = $newPathEntries -join ';'
    Write-Host "MinGW PATH removal completed."
} else {
    Write-Host "MinGW PATH was not set."
}

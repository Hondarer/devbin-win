# MinGW PATH 動的追加スクリプト (PowerShell)
# Git 同梱のツール (awk、diff、grep など) を現在のセッションの PATH に追加します。
# Windows 標準の tar、find、sort、curl などを優先するため、PATH の末尾に追加します。
# bash、git、sh だけがある git\bin は先頭に置きます。先頭にないと、make が WSL の bash を使う場合があるためです。

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$baseDir = $scriptDir
$gitBinPath = Join-Path $baseDir "git\bin"
$usrPath = Join-Path $baseDir "git\usr\bin"

# git.exe は、Git の版によって ucrt64 と mingw64 のどちらかにあります。
# mingw64 フォルダーに git.exe がない版もあるため、フォルダーではなく git.exe の有無で判定します。
$mingwCandidates = @("git\ucrt64\bin", "git\mingw64\bin") | ForEach-Object { Join-Path $baseDir $_ }
$mingwPath = $mingwCandidates |
    Where-Object { Test-Path -LiteralPath (Join-Path $_ "git.exe") -PathType Leaf } |
    Select-Object -First 1

# MinGW パスの存在確認
if (-not $mingwPath) {
    Write-Host "Error: MinGW path not found: $($mingwCandidates -join ', ')"
    Write-Host "Please ensure Git is properly installed"
    exit 1
}

if (-not (Test-Path $usrPath)) {
    Write-Host "Error: usr/bin path not found: $usrPath"
    Write-Host "Please ensure Git is properly installed"
    exit 1
}

$gitBashPath = Join-Path $gitBinPath "bash.exe"
if (-not (Test-Path -LiteralPath $gitBashPath -PathType Leaf)) {
    Write-Host "Error: Git bash not found: $gitBashPath"
    Write-Host "Please ensure Git is properly installed"
    exit 1
}

$pathChanged = $false

# git\bin を PATH の先頭へ移動 (末尾の \ の有無は区別せず、重複は残しません)
$entries = @($env:PATH -split ';' | Where-Object { $_.Trim() -ne "" })
$otherEntries = @($entries | Where-Object { $_.TrimEnd('\') -ne $gitBinPath })
$gitBinIsFirst = $entries.Count -gt 0 -and $entries[0] -eq $gitBinPath
if (-not $gitBinIsFirst -or ($entries.Count - $otherEntries.Count) -ne 1) {
    $env:PATH = (@($gitBinPath) + $otherEntries) -join ';'
    $pathChanged = $true
}

$pathsToAdd = @($mingwPath, $usrPath)
foreach ($pathToAdd in $pathsToAdd) {
    # 既存の PATH にパスが含まれているか確認 (含まれている場合は位置を変えません)
    $pathExists = $env:PATH -split ';' | Where-Object { $_ -eq $pathToAdd }

    if (-not $pathExists) {
        # PATH の末尾に対象パスを追加
        $env:PATH = "$env:PATH;$pathToAdd"
        $pathChanged = $true
    }
}

if ($pathChanged) {
    Write-Host "MinGW PATH addition completed."
} else {
    Write-Host "MinGW PATH already set."
}

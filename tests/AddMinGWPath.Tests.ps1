# AddMinGWPath.Tests.ps1
# Add-MinGW-Path / Remove-MinGW-Path (.ps1 と .cmd) が PATH を組み替える処理の回帰テスト
# 一時ディレクトリのダミーの Git と、プロセス内の PATH だけを使い、ユーザー環境変数は変更しません。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")

# スクリプトの複製とダミーの Git を持つ導入先を作成します。
# GitExeIn は git.exe を置くフォルダー、EmptyDirs は git.exe のない状態で作成するフォルダーです。
function New-MinGWTestInstall {
    param(
        [string[]]$GitExeIn = @(),
        [string[]]$EmptyDirs = @(),
        [switch]$NoUsrBin,
        [switch]$NoGitBash
    )

    $root = New-TestDirectory
    foreach ($name in @("Add-MinGW-Path", "Remove-MinGW-Path")) {
        foreach ($extension in @("ps1", "cmd")) {
            Copy-Item -LiteralPath (Join-Path (Get-DevbinSubscriptsDir) "$name.$extension") -Destination $root
        }
    }
    foreach ($environment in @($GitExeIn) + @($EmptyDirs)) {
        New-Item -ItemType Directory -Path (Join-Path $root "git\$environment\bin") -Force | Out-Null
    }
    foreach ($environment in $GitExeIn) {
        New-Item -ItemType File -Path (Join-Path $root "git\$environment\bin\git.exe") -Force | Out-Null
    }
    if (-not $NoGitBash) {
        New-Item -ItemType File -Path (Join-Path $root "git\bin\bash.exe") -Force | Out-Null
    }
    if (-not $NoUsrBin) {
        New-Item -ItemType Directory -Path (Join-Path $root "git\usr\bin") -Force | Out-Null
    }
    return $root
}

# 指定した PATH でスクリプトを実行し、終了コードと実行後の PATH を返します。
function Invoke-MinGWPathScript {
    param(
        [string]$Root,
        [string]$Name,
        [string]$Extension,
        [string]$PathValue,
        [int]$CodePage = 0
    )

    $originalPath = $env:PATH
    try {
        if ($Extension -eq "ps1") {
            $global:LASTEXITCODE = 0
            $env:PATH = $PathValue
            & (Join-Path $Root "$Name.ps1") *> $null
            return @{ ExitCode = $global:LASTEXITCODE; Path = $env:PATH }
        }

        # .cmd は、呼び出し元のセッションへ PATH が反映されることも確認するため、別の .cmd から call します。
        $wrapper = Join-Path $Root "wrapper.cmd"
        $lines = @("@echo off")
        if ($CodePage) { $lines += "%SystemRoot%\System32\chcp.com $CodePage >nul" }
        $lines += @("call `"%~dp0$Name.cmd`" >nul 2>`"%~dp0stderr.txt`"", "echo EXIT=%ERRORLEVEL%", "set PATH")
        [System.IO.File]::WriteAllText($wrapper, (($lines -join "`r`n") + "`r`n"), [System.Text.Encoding]::ASCII)
        $env:PATH = $PathValue
        $output = @(& (Join-Path $env:SystemRoot "System32\cmd.exe") /d /c $wrapper)
        return @{
            ExitCode = [int](($output | Where-Object { $_ -like "EXIT=*" }) -replace '^EXIT=', '')
            Path = ($output | Where-Object { $_ -match '^PATH=' }) -replace '^PATH=', ''
            ErrorLength = (Get-Item -LiteralPath (Join-Path $Root "stderr.txt")).Length
        }
    } finally {
        $env:PATH = $originalPath
    }
}

$system32 = Join-Path $env:SystemRoot "System32"

foreach ($extension in @("ps1", "cmd")) {
    Describe "Add-MinGW-Path.$extension" {

        $layouts = @(
            @{ Label = "ucrt64 だけの構成"; GitExeIn = @("ucrt64"); EmptyDirs = @(); Expected = "ucrt64" },
            @{ Label = "mingw64 だけの構成"; GitExeIn = @("mingw64"); EmptyDirs = @(); Expected = "mingw64" },
            @{ Label = "両方あり git.exe が ucrt64 にある構成"; GitExeIn = @("ucrt64"); EmptyDirs = @("mingw64"); Expected = "ucrt64" },
            @{ Label = "両方あり git.exe が mingw64 にある構成"; GitExeIn = @("mingw64"); EmptyDirs = @("ucrt64"); Expected = "mingw64" },
            @{ Label = "両方に git.exe がある構成"; GitExeIn = @("ucrt64", "mingw64"); EmptyDirs = @(); Expected = "ucrt64" }
        )
        foreach ($layout in $layouts) {
            It "$($layout.Label) で、git\bin を先頭、git.exe のあるフォルダーと usr\bin を末尾に追加する" {
                $root = New-MinGWTestInstall -GitExeIn $layout.GitExeIn -EmptyDirs $layout.EmptyDirs
                try {
                    $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue "$system32;C:\External\Tool"

                    $result.ExitCode | Should Be 0
                    $result.Path | Should Be "$root\git\bin;$system32;C:\External\Tool;$root\git\$($layout.Expected)\bin;$root\git\usr\bin"
                } finally {
                    Remove-TestDirectory -Path $root
                }
            }
        }

        It "再実行しても重複させず、順序も変えない" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
            try {
                $first = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue $system32
                $second = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue $first.Path

                $second.ExitCode | Should Be 0
                $second.Path | Should Be $first.Path
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "既に先頭にある usr\bin は、大文字と小文字が違っても位置を変えない" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
            try {
                $existing = "$root\git\usr\bin".ToUpperInvariant()
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue "$existing;$system32"

                $result.Path | Should BeExactly "$root\git\bin;$existing;$system32;$root\git\ucrt64\bin"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "似たパスだけがある場合は、部分一致とみなさず追加する" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
            try {
                $similar = "$root\git\usr\bin2;$root\git\ucrt64\bin\sub"
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue "$system32;$similar"

                $result.Path | Should Be "$root\git\bin;$system32;$similar;$root\git\ucrt64\bin;$root\git\usr\bin"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "! や (x86) を含む要素をそのまま残す" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
            try {
                $special = "C:\Program Files (x86)\Sample Tool\bin;C:\Tools!Old!\bin;C:\R&D\bin"
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue "$special;$system32"

                $result.ExitCode | Should Be 0
                $result.Path | Should BeExactly "$root\git\bin;$special;$system32;$root\git\ucrt64\bin;$root\git\usr\bin"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "後ろにある git\bin は、表記の違いや重複があっても先頭の 1 つにまとめ、別の Git の bin は動かさない" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
            try {
                $upper = "$root\git\bin".ToUpperInvariant()
                $current = "C:\WSL\bin;$upper;C:\Program Files\Git\bin;$root\git\bin\;$system32"
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue $current

                $result.Path | Should BeExactly "$root\git\bin;C:\WSL\bin;C:\Program Files\Git\bin;$system32;$root\git\ucrt64\bin;$root\git\usr\bin"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "先頭と後ろの両方に git\bin がある場合は、後ろを取り除く" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
            try {
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue "$root\git\bin;$system32;$root\git\bin"

                $result.Path | Should BeExactly "$root\git\bin;$system32;$root\git\ucrt64\bin;$root\git\usr\bin"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "git\bin に bash.exe がない場合は、PATH を変えずに終了コード 1 で終わる" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64") -NoGitBash
            try {
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue $system32

                $result.ExitCode | Should Be 1
                $result.Path | Should BeExactly $system32
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "git.exe がどちらにもない場合は、PATH を変えずに終了コード 1 で終わる" {
            $root = New-MinGWTestInstall -EmptyDirs @("ucrt64", "mingw64")
            try {
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue $system32

                $result.ExitCode | Should Be 1
                $result.Path | Should BeExactly $system32
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "usr\bin がない場合は、PATH を変えずに終了コード 1 で終わる" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64") -NoUsrBin
            try {
                $result = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue $system32

                $result.ExitCode | Should Be 1
                $result.Path | Should BeExactly $system32
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    Describe "Remove-MinGW-Path.$extension" {

        It "ucrt64、mingw64、usr の 3 つを、フォルダーがなくても除去し、ほかの要素を残す" {
            $root = New-MinGWTestInstall -NoUsrBin
            try {
                $current = "$root\git\usr\bin;$root\git\mingw64\bin;$system32;$root\git\bin;C:\Program Files (x86)\Sample;C:\Tools!Old!\bin;C:\R&D\bin;$root\git\ucrt64\bin;$root\git\usr\bin2"
                $result = Invoke-MinGWPathScript -Root $root -Name "Remove-MinGW-Path" -Extension $extension -PathValue $current

                $result.ExitCode | Should Be 0
                $result.Path | Should BeExactly "$system32;$root\git\bin;C:\Program Files (x86)\Sample;C:\Tools!Old!\bin;C:\R&D\bin;$root\git\usr\bin2"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }

        It "Add-MinGW-Path で末尾に追加した分を取り除き、git\bin は残す" {
            $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
            try {
                $before = "$system32;C:\External\Tool"
                $added = Invoke-MinGWPathScript -Root $root -Name "Add-MinGW-Path" -Extension $extension -PathValue $before
                $removed = Invoke-MinGWPathScript -Root $root -Name "Remove-MinGW-Path" -Extension $extension -PathValue $added.Path

                $removed.Path | Should BeExactly "$root\git\bin;$before"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }
}

Describe "MinGW PATH の .cmd とコード ページ" {

    # 日本語のコメントがあると、65001 ではコメントの途中がコマンドとして実行されることがあります。
    foreach ($name in @("Add-MinGW-Path", "Remove-MinGW-Path")) {
        foreach ($codePage in @(932, 65001)) {
            It "$name.cmd はコード ページ $codePage でエラーを出さない" {
                $root = New-MinGWTestInstall -GitExeIn @("ucrt64")
                try {
                    $result = Invoke-MinGWPathScript -Root $root -Name $name -Extension "cmd" -PathValue $system32 -CodePage $codePage

                    $result.ExitCode | Should Be 0
                    $result.ErrorLength | Should Be 0
                } finally {
                    Remove-TestDirectory -Path $root
                }
            }
        }

        It "$name.cmd は ASCII 文字だけで書く" {
            $bytes = [System.IO.File]::ReadAllBytes((Join-Path (Get-DevbinSubscriptsDir) "$name.cmd"))
            @($bytes | Where-Object { $_ -gt 127 }).Count | Should Be 0
        }
    }
}

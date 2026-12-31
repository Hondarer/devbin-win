# Extract.Tests.ps1
# Extract モジュールの抽出戦略処理のテスト
# 一時ディレクトリ内に生成した ZIP アーカイブのみを対象とし、製品ディレクトリへのアクセスは行いません。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Get-ExtractedSourcePath" {

    It "フォルダが 1 つだけならそのフォルダを返す" {
        $tempDir = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $tempDir "tool-1.0.0") -Force | Out-Null

            (Get-ExtractedSourcePath $tempDir) | Should Be (Join-Path $tempDir "tool-1.0.0")
        } finally {
            Remove-TestDirectory -Path $tempDir
        }
    }

    It "ファイルだけなら展開先そのものを返す" {
        $tempDir = New-TestDirectory
        try {
            Set-Content -Path (Join-Path $tempDir "tool.exe") -Value "x" -Encoding ASCII

            (Get-ExtractedSourcePath $tempDir) | Should Be $tempDir
        } finally {
            Remove-TestDirectory -Path $tempDir
        }
    }

    It "フォルダが複数あれば展開先そのものを返す" {
        $tempDir = New-TestDirectory
        try {
            New-Item -ItemType Directory -Path (Join-Path $tempDir "a") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $tempDir "b") -Force | Out-Null

            (Get-ExtractedSourcePath $tempDir) | Should Be $tempDir
        } finally {
            Remove-TestDirectory -Path $tempDir
        }
    }

    It "空の展開先では何も返さない" {
        $tempDir = New-TestDirectory
        try {
            (Get-ExtractedSourcePath $tempDir) | Should BeNullOrEmpty
        } finally {
            Remove-TestDirectory -Path $tempDir
        }
    }
}

Describe "Resolve-PostExtractSourcePath" {

    It "絶対パスはそのまま返す" {
        (Resolve-PostExtractSourcePath -SourcePath "C:\dist\extra.txt" -ScriptDir "C:\repo\subscripts") | Should Be "C:\dist\extra.txt"
    }

    It "空のパスはそのまま返す" {
        (Resolve-PostExtractSourcePath -SourcePath "" -ScriptDir "C:\repo\subscripts") | Should BeNullOrEmpty
    }

    It "相対パスはリポジトリルート基準で解決する" {
        $repoRoot = New-TestDirectory
        try {
            $subscriptsDir = Join-Path $repoRoot "subscripts"
            New-Item -ItemType Directory -Path $subscriptsDir -Force | Out-Null
            Set-Content -Path (Join-Path $repoRoot "extra.txt") -Value "x" -Encoding ASCII

            (Resolve-PostExtractSourcePath -SourcePath "extra.txt" -ScriptDir $subscriptsDir) |
                Should Be (Join-Path $repoRoot "extra.txt")
        } finally {
            Remove-TestDirectory -Path $repoRoot
        }
    }

    It "見つからなければ最初の候補を返す" {
        $result = Resolve-PostExtractSourcePath -SourcePath "missing.txt" -ScriptDir "C:\repo\subscripts"

        $result | Should Be (Join-Path "C:\repo" "missing.txt")
    }
}

Describe "Get-WindowsPowerShellModulePath" {

    It "PowerShell 7 用のモジュール検索パスだけを取り除く" {
        $value = @(
            'D:\Users\u\Documents\PowerShell\Modules',
            'C:\Program Files\PowerShell\Modules',
            'C:\Program Files\PowerShell\7\Modules',
            'c:\program files\windowsapps\microsoft.powershell_7.7.0.0_x64__8wekyb3d8bbwe\Modules',
            'D:\Users\u\Documents\WindowsPowerShell\Modules',
            'C:\Program Files\WindowsPowerShell\Modules',
            'C:\WINDOWS\system32\WindowsPowerShell\v1.0\Modules'
        ) -join ';'

        $expected = @(
            'D:\Users\u\Documents\WindowsPowerShell\Modules',
            'C:\Program Files\WindowsPowerShell\Modules',
            'C:\WINDOWS\system32\WindowsPowerShell\v1.0\Modules'
        ) -join ';'

        (Get-WindowsPowerShellModulePath -ModulePath $value) | Should Be $expected
    }

    It "Windows PowerShell 用のパスだけなら変更しない" {
        $value = 'C:\Program Files\WindowsPowerShell\Modules;C:\WINDOWS\system32\WindowsPowerShell\v1.0\Modules'

        (Get-WindowsPowerShellModulePath -ModulePath $value) | Should Be $value
    }

    It "空の値は空文字列を返す" {
        (Get-WindowsPowerShellModulePath -ModulePath "") | Should Be ""
    }
}

Describe "Expand-ArchiveToTemp" {

    It "ZIP を展開先に取り出す" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\bin\tool.exe")
            $tempDir = Join-Path $workDir "extract"

            Expand-ArchiveToTemp -ArchiveFile $archive -TempDir $tempDir

            (Test-Path (Join-Path $tempDir "tool-1.0.0\bin\tool.exe")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "Expand-Archive に依存せずに ZIP を展開する" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\bin\tool.exe")
            $tempDir = Join-Path $workDir "extract"
            Mock Expand-Archive { throw "Expand-Archive must not be used" } -ModuleName Devbin

            Expand-ArchiveToTemp -ArchiveFile $archive -TempDir $tempDir

            (Test-Path (Join-Path $tempDir "tool-1.0.0\bin\tool.exe")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "NativeInstaller は複製した実行ファイルを HOME 指定で InstallArguments 付きで実行する" {
        $workDir = New-TestDirectory
        $homeDir = New-TestDirectory
        $originalHome = $env:HOME
        try {
            $global:DevbinTestHomeDir = $homeDir
            Mock Get-DevbinHomeDirectory -ModuleName Devbin { $global:DevbinTestHomeDir }
            $logFile = Join-Path $workDir "log.txt"
            $installer = Join-Path $workDir "tool-1.0.0.cmd"
            Set-Content -LiteralPath $installer -Encoding ASCII -Value @(
                "@echo off",
                "echo %~nx0^|%*^|%HOME%>""$logFile"""
            )
            $global:DevbinNativeInstallerParams = @{
                ArchiveFile = $installer
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ Name = "Tool"; Version = "1.0.0"; TargetName = "tool.cmd"; InstallArguments = @("install", "<Version>") }
            }

            InModuleScope Devbin {
                Invoke-NativeInstallerExtract @global:DevbinNativeInstallerParams | Out-Null
            }

            (Get-Content -LiteralPath $logFile -Raw).Trim() | Should Be "tool.cmd|install 1.0.0|$homeDir"
            $env:HOME | Should Be $originalHome
        } finally {
            $env:HOME = $originalHome
            Remove-Variable -Name DevbinNativeInstallerParams -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $workDir
            Remove-TestDirectory -Path $homeDir
        }
    }

    It "NativeInstaller は終了コードが 0 以外なら失敗にする" {
        $workDir = New-TestDirectory
        try {
            $global:DevbinTestHomeDir = $workDir
            Mock Get-DevbinHomeDirectory -ModuleName Devbin { $global:DevbinTestHomeDir }
            $installer = Join-Path $workDir "tool.cmd"
            Set-Content -LiteralPath $installer -Encoding ASCII -Value @("@echo off", "exit /b 3")
            $global:DevbinNativeInstallerParams = @{
                ArchiveFile = $installer
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ Name = "Tool"; Version = "1.0.0"; InstallArguments = @("install") }
            }

            InModuleScope Devbin {
                { Invoke-NativeInstallerExtract @global:DevbinNativeInstallerParams } | Should Throw "exit code: 3"
            }
        } finally {
            Remove-Variable -Name DevbinNativeInstallerParams -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $workDir
        }
    }

    It "相対パスの ZIP も PowerShell の現在位置を基準に展開する" {
        $workDir = New-TestDirectory
        $originalLocation = Get-Location
        try {
            New-TestArchive -Path (Join-Path $workDir "tool.zip") -Entries @("tool.exe")
            Set-Location $workDir

            Expand-ArchiveToTemp -ArchiveFile ".\tool.zip" -TempDir ".\extract"

            (Test-Path (Join-Path $workDir "extract\tool.exe")) | Should Be $true
        } finally {
            Set-Location $originalLocation
            Remove-TestDirectory -Path $workDir
        }
    }

    It "扱えない拡張子は失敗として返す" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.rar"
            Set-Content -Path $archive -Value "dummy" -Encoding ASCII

            { Expand-ArchiveToTemp -ArchiveFile $archive -TempDir (Join-Path $workDir "extract") } | Should Throw
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }
}

Describe "ArchiveIncludePaths" {

    $entries = @("perl\bin\perl.exe", "perl\lib\sub\Config.pm", "perl\library\other.pm", "perl\vendor\vendor.pm", "c\bin\gcc.exe", "README.txt", "README.txt.bak")

    # tool を展開し、導入先のファイルの一覧を返します。失敗した場合は "failed" で始まります。
    function Invoke-TestIncludeExtract {
        param([string[]]$IncludePaths = $null, [string[]]$Entries)

        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool-1.0.0.zip"
            New-TestArchive -Path $archive -Entries $Entries
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool" }
            if ($null -ne $IncludePaths) { $pkg.ArchiveIncludePaths = $IncludePaths }
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null

            $result = Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir $binDir -ScriptDir $workDir
            $files = Get-ChildItem -Path $binDir -Recurse -File |
                ForEach-Object { $_.FullName.Substring($binDir.Length + 1) -replace '/', '\' } | Join-SortedText
            return $(if ($result) { $files } else { "failed:$files" })
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "指定したパスのファイルだけを展開する" {
        $expected = "tool\README.txt,tool\perl\bin\perl.exe,tool\perl\lib\sub\Config.pm"
        Invoke-TestIncludeExtract -Entries $entries -IncludePaths @("perl/bin", "perl/lib", "README.txt") | Should Be $expected
        Invoke-TestIncludeExtract -Entries $entries -IncludePaths @("PERL\bin\", "/perl/lib/", "readme.txt") | Should Be $expected
    }

    It "配布物にないパスがあれば、何も配置せずに失敗する" {
        Invoke-TestIncludeExtract -Entries $entries -IncludePaths @("perl/bin", "perl/missing") | Should Be "failed:"
        Invoke-TestIncludeExtract -Entries $entries -IncludePaths @("perl/bi") | Should Be "failed:"
    }

    It "項目がない道具は、すべて展開する" {
        Invoke-TestIncludeExtract -Entries $entries |
            Should Be "tool\README.txt,tool\README.txt.bak,tool\c\bin\gcc.exe,tool\perl\bin\perl.exe,tool\perl\lib\sub\Config.pm,tool\perl\library\other.pm,tool\perl\vendor\vendor.pm"
    }

    It "展開先の外を指すファイルを取り出さない" {
        $workDir = New-TestDirectory
        try {
            Add-Type -AssemblyName System.IO.Compression
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $archive = Join-Path $workDir "tool.zip"
            $zip = [System.IO.Compression.ZipFile]::Open($archive, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                $writer = New-Object System.IO.StreamWriter($zip.CreateEntry("perl/../../outside.txt").Open())
                $writer.Write("outside")
                $writer.Dispose()
            } finally {
                $zip.Dispose()
            }

            { Expand-ArchiveToTemp -ArchiveFile $archive -TempDir (Join-Path $workDir "extract") -IncludePaths @("perl") } | Should Throw "outside"
            (Test-Path (Join-Path $workDir "outside.txt")) | Should Be $false
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "ZIP 以外では失敗にする" {
        { Expand-ArchiveToTemp -ArchiveFile "tool.7z" -TempDir (Join-Path $TestDrive "extract-7z") -IncludePaths @("perl") } | Should Throw "ArchiveIncludePaths"
    }
}

Describe "展開の直前の SHA-256 の照合" {

    It "一致しない配布物は展開せず、定義の値と実際の値を返す" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool.exe")
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
            $actual = Get-FileSha256 -Path $archive

            $outcome = @{}
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ Sha256 = ("0" * 64) }
            Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir $binDir -ScriptDir $workDir -Outcome $outcome | Should Be $false
            (Test-Path (Join-Path $binDir "tool.exe")) | Should Be $false
            $outcome.SourceFailure.ExpectedSha256 | Should Be ("0" * 64)
            $outcome.SourceFailure.ActualSha256 | Should Be $actual
            $outcome.FailureMessage | Should Match "$("0" * 64).*$actual"

            # 大文字で書いた値も一致とみなします。
            $pkg.Sha256 = $actual.ToUpperInvariant()
            Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir $binDir -ScriptDir $workDir | Should Be $true
            (Test-Path (Join-Path $binDir "tool.exe")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }
}

Describe "Invoke-ExtractStrategy" {

    It "Standard 戦略は展開した中身を配置先へ移す" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\tool.exe", "tool-1.0.0\lib\tool.dll")
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
            $pkg = New-TestPackage -ShortName "tool"

            $result = Invoke-ExtractStrategy `
                -PackageConfig $pkg `
                -ArchiveFile $archive `
                -BinDir $binDir `
                -ScriptDir "C:\nonexistent"

            $result | Should Be $true
            (Test-Path (Join-Path $binDir "tool.exe")) | Should Be $true
            (Test-Path (Join-Path $binDir "lib\tool.dll")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "Standard 戦略は node_modules 配下のパッケージディレクトリを置き換える" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "node.zip"
            New-TestArchive -Path $archive -Entries @("node-v1\node.exe", "node-v1\node_modules\npm\npm-cli.js")
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path (Join-Path $binDir "node_modules\npm") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $binDir "node_modules\npm\old.js") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $binDir "node_modules\pnpm") -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $binDir "node_modules\pnpm\keep.js") -Force | Out-Null
            $pkg = New-TestPackage -ShortName "nodejs"

            $result = Invoke-ExtractStrategy `
                -PackageConfig $pkg `
                -ArchiveFile $archive `
                -BinDir $binDir `
                -ScriptDir "C:\nonexistent"

            $result | Should Be $true
            (Test-Path (Join-Path $binDir "node.exe")) | Should Be $true
            (Test-Path (Join-Path $binDir "node_modules\npm\npm-cli.js")) | Should Be $true
            (Test-Path (Join-Path $binDir "node_modules\npm\old.js")) | Should Be $false
            (Test-Path (Join-Path $binDir "node_modules\pnpm\keep.js")) | Should Be $true
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "SubdirectoryToTarget 戦略は ExtractPath が空ならアーカイブの全体を TargetDirectory へ置く" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\bin\tool.exe", "tool-1.0.0\share\tool\module.txt")
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ExtractStrategy = "SubdirectoryToTarget"; ExtractPath = ""; TargetDirectory = "tool" }

            Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir $binDir -ScriptDir "C:\nonexistent" | Should Be $true
            Test-Path (Join-Path $binDir "tool\bin\tool.exe") | Should Be $true
            Test-Path (Join-Path $binDir "tool\share\tool\module.txt") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "配布物の構成をそのまま写す場合は、入れ子を含む空のフォルダーも作り、一部のファイルだけを選ぶ場合は作らない" {
        $entries = @("tool-1\sub\tool.exe", "tool-1\sub\Empty\", "tool-1\Plugins\Exporter\", "tool-1\Plugins\Other\Deep\")
        $allDirectories = @("Plugins", "Plugins\Exporter", "Plugins\Other", "Plugins\Other\Deep", "sub", "sub\Empty")
        # 1 番目のフォルダーは、配布物の中身を写す先です。
        $cases = @(
            @{ Title = "Standard"; Root = "."; Extra = @{}; Expected = $allDirectories },
            @{ Title = "Subdirectory"; Root = "."; Extra = @{ ExtractStrategy = "Subdirectory"; ExtractPath = "Plugins" }; Entries = @("tool-1\Plugins\a.txt"); Expected = @("Exporter", "Other", "Other\Deep") },
            @{ Title = "SubdirectoryToTarget"; Root = "tool"; Extra = @{ ExtractStrategy = "SubdirectoryToTarget"; ExtractPath = ""; TargetDirectory = "tool" }; Expected = $allDirectories },
            @{ Title = "VersionNormalized"; Root = "tool-1"; Extra = @{ ExtractStrategy = "VersionNormalized"; VersionPattern = "^tool-(\d+)$"; TargetDirectory = "tool-{0}" }; Expected = $allDirectories },
            @{ Title = "TargetDirectory"; Root = "tool\tool-1"; Extra = @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool" }; Expected = $allDirectories },
            @{ Title = "FilePattern"; Root = "."; Extra = @{ ExtractStrategy = "Subdirectory"; ExtractPath = ""; FilePattern = "\.exe$" }; Expected = @("sub") },
            @{ Title = "Flatten"; Root = "tool"; Extra = @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool"; Flatten = $true }; Expected = @() }
        )
        if ($env:OS -eq "Windows_NT") {
            $cases += @{ Title = "UseLongPathSupport"; Root = "tool\tool-1"; Extra = @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool"; UseLongPathSupport = $true }; Expected = $allDirectories }
        }
        foreach ($case in $cases) {
            $workDir = New-TestDirectory
            try {
                $archive = Join-Path $workDir "tool.zip"
                New-TestArchive -Path $archive -Entries @($entries + @($case.Entries | Where-Object { $_ }))
                $binDir = Join-Path $workDir "bin"
                Invoke-ExtractStrategy -PackageConfig (New-TestPackage -ShortName "tool" -Extra $case.Extra) -ArchiveFile $archive -BinDir $binDir `
                    -ScriptDir "C:\nonexistent" -TempDir (Join-Path $workDir "temp") | Should Be $true

                $rootPath = (Get-Item -LiteralPath (Join-Path $binDir $case.Root)).FullName.TrimEnd('\', '/')
                $directories = @(Get-ChildItem -LiteralPath $rootPath -Recurse -Directory | ForEach-Object { $_.FullName.Substring($rootPath.Length + 1) -replace '/', '\' } | Join-SortedText)
                "$($case.Title): $directories" | Should Be "$($case.Title): $($case.Expected | Join-SortedText)"
            } finally {
                Remove-TestDirectory -Path $workDir
            }
        }
    }

    It "使用中のファイルへコピーできなければ、どの展開の方法でも失敗として返す" {
        $workDir = New-TestDirectory
        $lockedFile = $null
        try {
            $archive = Join-Path $workDir "tool-1.0.0.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\bin\tool.exe", "tool-1.0.0\bin\tool[1].txt")
            $jar = Join-Path $workDir "tool.jar"
            Set-Content -Path $jar -Value "jar" -Encoding ASCII
            $binDir = Join-Path $workDir "bin"
            $wrapper = @{ JarName = "tool.jar"; WrapperName = "tool.cmd"; WrapperContent = "@echo off" }
            foreach ($case in @(
                @{ Strategy = "Standard"; Destination = "bin\tool.exe" },
                @{ Strategy = "Subdirectory"; Destination = "tool.exe" },
                @{ Strategy = "SubdirectoryToTarget"; Destination = "tool\tool.exe" },
                @{ Strategy = "TargetDirectory"; Destination = "tool\tool-1.0.0\bin\tool.exe" },
                @{ Strategy = "VersionNormalized"; Destination = "tool-1\bin\tool.exe"; Extra = @{ VersionPattern = "^tool-(\d+)"; TargetDirectory = "tool-{0}" } },
                @{ Strategy = "JarWithWrapper"; Archive = $jar; Destination = "tool.jar"; Extra = $wrapper },
                @{ Strategy = "JarWithWrapper"; Archive = $jar; Destination = "tool.cmd"; Extra = $wrapper },
                @{ Strategy = "SingleExecutable"; Archive = $jar; Destination = "single.exe"; Extra = @{ TargetName = "single.exe" } }
            )) {
                $destination = Join-Path $binDir $case.Destination
                New-Item -ItemType File -Path $destination -Force | Out-Null
                $extra = @{ ExtractStrategy = $case.Strategy; ExtractPath = "bin"; TargetDirectory = "tool" }
                if ($case.Extra) { foreach ($key in $case.Extra.Keys) { $extra[$key] = $case.Extra[$key] } }
                $pkg = New-TestPackage -ShortName "tool" -Extra $extra
                $arguments = @{ PackageConfig = $pkg; ArchiveFile = $(if ($case.Archive) { $case.Archive } else { $archive }); BinDir = $binDir; ScriptDir = "C:\nonexistent" }

                $lockedFile = [IO.File]::Open($destination, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
                "$($case.Strategy) $($case.Destination) $(Invoke-ExtractStrategy @arguments)" | Should Be "$($case.Strategy) $($case.Destination) False"
                $lockedFile.Dispose()
                $lockedFile = $null
                Invoke-ExtractStrategy @arguments | Should Be $true
                (Get-Item -LiteralPath $destination).Length | Should BeGreaterThan 0
                # 名前に角かっこを含むファイルも配置します。
                if (-not $case.Archive) { Test-Path -LiteralPath (Join-Path (Split-Path $destination -Parent) "tool[1].txt") | Should Be $true }
            }
        } finally {
            if ($lockedFile) { $lockedFile.Dispose() }
            Remove-TestDirectory -Path $workDir
        }
    }

    It "フォルダーが複数ある Standard は bin の直下へ、RenameFiles は元のフォルダーのまま名前だけを変えて配置する" {
        $workDir = New-TestDirectory
        try {
            $binDir = Join-Path $workDir "bin"
            $archive = Join-Path $workDir "tool-1.0.0.zip"
            New-TestArchive -Path $archive -Entries @("first\one.exe", "second\sub\two.exe")
            $pkg = New-TestPackage -ShortName "tool"
            Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir $binDir -ScriptDir "C:\nonexistent" | Should Be $true
            foreach ($name in @("one.exe", "two.exe")) { Test-Path (Join-Path $binDir $name) | Should Be $true }
            Test-Path (Join-Path $binDir "first") | Should Be $false

            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ExtractStrategy = "Subdirectory"; ExtractPath = "second"; FilePattern = "\.exe$"; RenameFiles = @{ "two.exe" = "renamed.exe" } }
            Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir $binDir -ScriptDir "C:\nonexistent" | Should Be $true
            Test-Path (Join-Path $binDir "sub\renamed.exe") | Should Be $true
            Test-Path (Join-Path $binDir "sub\two.exe") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "配置するファイルが 1 つもなければ、どの展開の方法でも失敗として返す" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool-1.0.0.zip"
            New-Item -ItemType Directory -Path (Join-Path $workDir "source\tool-1.0.0\bin") -Force | Out-Null
            Set-Content -Path (Join-Path $workDir "source\tool-1.0.0\readme.txt") -Value "readme" -Encoding ASCII
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [System.IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $workDir "source"), $archive)
            $emptyArchive = Join-Path $workDir "empty-1.0.0.zip"
            Remove-Item -LiteralPath (Join-Path $workDir "source\tool-1.0.0\readme.txt")
            [System.IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $workDir "source"), $emptyArchive)

            foreach ($case in @(
                @{ Archive = $archive; Extra = @{ ExtractStrategy = "Subdirectory"; ExtractPath = ""; FilePattern = "\.exe$" } },
                @{ Archive = $archive; Extra = @{ ExtractStrategy = "Subdirectory"; ExtractPath = "bin" } },
                @{ Archive = $archive; Extra = @{ ExtractStrategy = "SubdirectoryToTarget"; ExtractPath = "bin"; TargetDirectory = "tool" } },
                @{ Archive = $emptyArchive; Extra = @{ ExtractStrategy = "Standard" } },
                @{ Archive = $emptyArchive; Extra = @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "tool" } },
                @{ Archive = $emptyArchive; Extra = @{ ExtractStrategy = "VersionNormalized"; VersionPattern = "^tool-(\d+)"; TargetDirectory = "tool-{0}" } }
            )) {
                $pkg = New-TestPackage -ShortName "tool" -Extra $case.Extra
                $result = Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $case.Archive -BinDir (Join-Path $workDir "bin") -ScriptDir "C:\nonexistent"
                "$($case.Extra.ExtractStrategy) $result" | Should Be "$($case.Extra.ExtractStrategy) False"
            }
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "SelfExtractingArchive は、追加のファイルをコピーできなければ失敗として返す" {
        $workDir = New-TestDirectory
        $lockedFile = $null
        try {
            Mock Start-Process -ModuleName Devbin { return [PSCustomObject]@{ ExitCode = 0 } }
            $archive = Join-Path $workDir "tool.7z.exe"
            $source = Join-Path $workDir "extra.cmd"
            $destination = Join-Path $workDir "bin\extra.cmd"
            New-Item -ItemType File -Path $archive, $destination -Force | Out-Null
            $pkg = New-TestPackage -ShortName "tool" -Extra @{
                ExtractStrategy = "SelfExtractingArchive"; TargetDirectory = "tool"; ExtractArgs = @("-y")
                PostExtract = @{ CopyFiles = @(@{ Source = $source; Destination = "extra.cmd" }) }
            }
            $arguments = @{ PackageConfig = $pkg; ArchiveFile = $archive; BinDir = (Join-Path $workDir "bin"); ScriptDir = "C:\nonexistent" }

            Invoke-ExtractStrategy @arguments | Should Be $false
            Set-Content -Path $source -Value "extra" -Encoding ASCII
            $lockedFile = [IO.File]::Open($destination, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
            Invoke-ExtractStrategy @arguments | Should Be $false
            $lockedFile.Dispose()
            $lockedFile = $null
            Invoke-ExtractStrategy @arguments | Should Be $true
        } finally {
            if ($lockedFile) { $lockedFile.Dispose() }
            Remove-TestDirectory -Path $workDir
        }
    }

    It "InnoSetup は、導入先に残っているファイルを消さずに重ね、置けないファイルがあれば失敗として返す" {
        $isWindowsHost = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
        $workDir = New-TestDirectory
        $lock = $null
        try {
            $binDir = Join-Path $workDir "bin"
            $userFile = Join-Path $binDir "tool\user\note.txt"
            $lockedFile = Join-Path $binDir "tool\sub\tool.exe"
            New-Item -ItemType File -Path (Join-Path $binDir "innoextract.exe"), $userFile, $lockedFile -Force | Out-Null
            $global:DevbinTestNewFile = Join-Path $workDir "temp\app\sub\tool.exe"
            Mock Start-Process -ModuleName Devbin {
                New-Item -ItemType File -Path $global:DevbinTestNewFile -Value "new" -Force | Out-Null
                New-Item -ItemType Directory -Path (Join-Path (Split-Path (Split-Path $global:DevbinTestNewFile)) "Plugins\Exporter") -Force | Out-Null
                return [PSCustomObject]@{ ExitCode = 0 }
            }
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ ExtractStrategy = "InnoSetup"; ExtractPath = "app"; TargetDirectory = "tool" }
            $arguments = @{ PackageConfig = $pkg; ArchiveFile = (Join-Path $workDir "setup.exe"); BinDir = $binDir; ScriptDir = "C:\nonexistent"; TempDir = (Join-Path $workDir "temp") }

            if ($isWindowsHost) { $lock = [IO.File]::Open($lockedFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None) } else { Remove-Item -LiteralPath $lockedFile; & chmod a-w (Split-Path $lockedFile) }
            $result = Invoke-ExtractStrategy @arguments
            if ($isWindowsHost) { $lock.Dispose() } else { & chmod u+w (Split-Path $lockedFile) }
            $result | Should Be $false

            Invoke-ExtractStrategy @arguments | Should Be $true
            Get-Content -LiteralPath $lockedFile | Should Be "new"
            Test-Path -LiteralPath $userFile | Should Be $true
            # OpenCppCoverage は、配布物にある空のフォルダー Plugins\Exporter がないと起動できません。
            Test-Path -LiteralPath (Join-Path $binDir "tool\Plugins\Exporter") -PathType Container | Should Be $true
        } finally {
            if ($lock) { $lock.Dispose() }
            Remove-Variable -Name DevbinTestNewFile -Scope Global -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $workDir
        }
    }

    It "Standard 戦略は、置き換えるパッケージのディレクトリがリンクの場合に、リンクの先のファイルを残す" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "node.zip"
            $binDir = Join-Path $workDir "bin"
            New-TestArchive -Path $archive -Entries @("node-v1\node.exe", "node-v1\node_modules\npm\npm-cli.js")
            $userFile = Join-Path $workDir "project\user.js"
            New-Item -ItemType File -Path $userFile -Force | Out-Null
            New-TestDirectoryLink -Path (Join-Path $binDir "node_modules\npm") -Target (Join-Path $workDir "project")

            Invoke-ExtractStrategy -PackageConfig (New-TestPackage -ShortName "nodejs") -ArchiveFile $archive -BinDir $binDir `
                -ScriptDir "C:\nonexistent" -TempDir (Join-Path $workDir "temp") | Should Be $true
            Test-Path (Join-Path $binDir "node_modules\npm\npm-cli.js") | Should Be $true
            (@(Get-ChildItem -LiteralPath (Split-Path $userFile) | ForEach-Object { $_.Name }) -join ",") | Should Be "user.js"
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "知らない戦略名は失敗として返す" {
        $pkg = New-TestPackage -ShortName "tool" -Extra @{ ExtractStrategy = "NoSuchStrategy" }

        $result = Invoke-ExtractStrategy -PackageConfig $pkg -BinDir "C:\nonexistent" -ScriptDir "C:\nonexistent"

        $result | Should Be $false
    }

    It "PostSetupScript の失敗を、どの展開の方法でも、出力があっても失敗として返す" {
        $usesSubstitute = Enable-TestPowerShellCommand
        $workDir = New-TestDirectory
        try {
            $templatesDir = Join-Path $workDir "subscripts\config\templates"
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $templatesDir, $binDir -Force | Out-Null
            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\bin\tool.exe", "tool-1.0.0\readme.txt")

            foreach ($strategy in @("Standard", "Subdirectory", "SubdirectoryToTarget", "TargetDirectory")) {
                $pkg = New-TestPackage -ShortName "tool" -Extra @{ ExtractStrategy = $strategy; ExtractPath = "bin"; TargetDirectory = "tool"; PostSetupScript = "setup.ps1" }
                foreach ($exitCode in @(3, 0)) {
                    # 標準エラーへの出力だけでは失敗とみなしません。実行中の PowerShell と別のプロセスで動くことも確かめます。
                    Set-Content -Path (Join-Path $templatesDir "setup.ps1") -Encoding ASCII -Value "param([string]`$TargetPath)`nWrite-Output 'line'`n[Console]::Error.WriteLine('warning')`n[IO.File]::WriteAllText('$workDir/pid.txt', `$PID)`nexit $exitCode"
                    $outcome = @{}
                    $global:LASTEXITCODE = 5
                    $result = @(Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir $binDir -ScriptDir (Join-Path $workDir "subscripts") -Outcome $outcome)

                    "$strategy $($result.Count) $($result[0])" | Should Be "$strategy 1 $($exitCode -eq 0)"
                    $outcome.ContainsKey("FailureMessage") | Should Be ($exitCode -ne 0)
                    if ($exitCode -ne 0) { $outcome.FailureMessage | Should Match "setup\.ps1.*終了コード 3" }
                    [IO.File]::ReadAllText((Join-Path $workDir "pid.txt")) | Should Not Be ([string]$PID)
                }
            }
        } finally {
            if ($usesSubstitute) { Disable-TestPowerShellCommand }
            Remove-TestDirectory -Path $workDir
        }
    }

    It "PostSetupScript を起動しない場合は、以前のコマンドの終了コードで失敗にしない" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\tool.exe")
            foreach ($extra in @(@{}, @{ PostSetupScript = "missing.ps1" })) {
                $global:LASTEXITCODE = 5
                $pkg = New-TestPackage -ShortName "tool" -Extra $extra
                $result = @(Invoke-ExtractStrategy -PackageConfig $pkg -ArchiveFile $archive -BinDir (Join-Path $workDir "bin") -ScriptDir (Join-Path $workDir "subscripts"))
                ($result -join ",") | Should Be "True"
            }
        } finally {
            $global:LASTEXITCODE = 0
            Remove-TestDirectory -Path $workDir
        }
    }

    It "pip install の成否を終了コードだけで判定し、出力を戻り値に混ぜない" {
        $workDir = New-TestDirectory
        $savedExitCode = $env:DEVBIN_TEST_EXIT_CODE
        try {
            $env:DEVBIN_TEST_CREATE_FILE = Join-Path $workDir "bin\python\Lib\site-packages\demo-1.0.0.dist-info\RECORD"
            New-Item -ItemType Directory -Path (Join-Path $workDir "bin\python"), (Join-Path $workDir "packages\pip-packages") -Force | Out-Null
            New-TestConsoleCommand -Path (Join-Path $workDir "bin\python\python.exe")
            New-Item -ItemType File -Path (Join-Path $workDir "packages\pip-packages\demo-1.0.0-py3-none-any.whl") | Out-Null
            $pkg = New-TestPackage -ShortName "demo" -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "demo" }

            foreach ($exitCode in @(2, 0)) {
                $env:DEVBIN_TEST_EXIT_CODE = [string]$exitCode
                $outcome = @{}
                $global:LASTEXITCODE = 5
                $result = @(Invoke-ExtractStrategy -PackageConfig $pkg -BinDir (Join-Path $workDir "bin") -ScriptDir $workDir -PackagesDir (Join-Path $workDir "packages") -Outcome $outcome)
                ($result -join ",") | Should Be ([string]($exitCode -eq 0))
                if ($exitCode -ne 0) { $outcome.FailureMessage | Should Match "pip install.*終了コード 2" }
            }
        } finally {
            Remove-Item Env:\DEVBIN_TEST_CREATE_FILE -ErrorAction SilentlyContinue
            $env:DEVBIN_TEST_EXIT_CODE = $savedExitCode
            Remove-TestDirectory -Path $workDir
        }
    }

    It "npm が成功で終わっても、検出用のファイルがなければ失敗とし、理由を返す" {
        $workDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $workDir "npm.cmd"), (Join-Path $workDir "ready.cmd") | Out-Null
            Mock Invoke-NpmInstallFromCache -ModuleName Devbin { return $true }
            foreach ($name in @("missing.cmd", "ready.cmd")) {
                $outcome = @{}
                $pkg = New-TestPackage -ShortName "demo" -DetectFiles @($name) -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "demo" }
                Invoke-ExtractStrategy -PackageConfig $pkg -BinDir $workDir -ScriptDir $workDir -PackagesDir $workDir -Outcome $outcome | Should Be ($name -eq "ready.cmd")
                [string]$outcome.FailureMessage | Should Match $(if ($name -eq "ready.cmd") { "^$" } else { "missing\.cmd" })
            }
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }

    It "定義にある PostSetupScript がすべて存在する" {
        $context = New-DevbinContext -SubscriptsDir (Get-DevbinSubscriptsDir)
        foreach ($package in @((Import-PackageCatalog -Path $context.ConfigPath).Packages | Where-Object { $_.PostSetupScript })) {
            Test-Path (Join-Path (Get-DevbinSubscriptsDir) "config\templates\$($package.PostSetupScript)") | Should Be $true
        }
    }

    It "PostSetupScript の Import-Module -Force で実行中の未公開関数を失わない" {
        $workDir = New-TestDirectory
        try {
            $scriptDir = Join-Path $workDir "subscripts"
            $templatesDir = Join-Path $scriptDir "config\templates"
            New-Item -ItemType Directory -Path $templatesDir -Force | Out-Null

            $devbinPath = Join-Path (Get-DevbinSubscriptsDir) "Devbin"
            $reloadScript = Join-Path $templatesDir "reload-devbin.ps1"
            $reloadBody = @"
param([string]`$TargetPath)
Import-Module '$devbinPath' -Force -ErrorAction Stop
Set-Content -Path (Join-Path `$TargetPath 'post-setup.txt') -Value 'ok'
"@
            $utf8Bom = New-Object System.Text.UTF8Encoding $true
            [System.IO.File]::WriteAllText($reloadScript, $reloadBody, $utf8Bom)

            $archive = Join-Path $workDir "tool.zip"
            New-TestArchive -Path $archive -Entries @("tool-1.0.0\tool.exe")
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
            $pkg = New-TestPackage -ShortName "tool" -Extra @{ PostSetupScript = "reload-devbin.ps1" }
            $global:DevbinReloadExtractParams = @{
                PackageConfig = $pkg
                ArchiveFile   = $archive
                BinDir        = $binDir
                ScriptDir     = $scriptDir
            }

            InModuleScope Devbin {
                $threw = $false
                $extractResult = $false
                $changeStatus = ""
                try {
                    $extractResult = Invoke-ExtractStrategy @global:DevbinReloadExtractParams
                    $changeStatus = (New-ComponentChangeResult -Status "Installed" -ShortName "tool").Status
                } catch {
                    $threw = $true
                }

                $threw | Should Be $false
                $extractResult | Should Be $true
                $changeStatus | Should Be "Installed"
            }

            (Test-Path (Join-Path $binDir "post-setup.txt")) | Should Be $true
        } finally {
            Remove-Variable -Name DevbinReloadExtractParams -Scope Global -ErrorAction SilentlyContinue
            # 読み込み直しで外れた、ユーザーの環境変数の保護を戻します。
            Import-DevbinModules
            Remove-TestDirectory -Path $workDir
        }
    }

    It "戦略の失敗を握りつぶさずに false を返す" {
        $workDir = New-TestDirectory
        try {
            $archive = Join-Path $workDir "tool.rar"
            Set-Content -Path $archive -Value "dummy" -Encoding ASCII
            $pkg = New-TestPackage -ShortName "tool"

            $result = Invoke-ExtractStrategy `
                -PackageConfig $pkg `
                -ArchiveFile $archive `
                -BinDir $workDir `
                -ScriptDir "C:\nonexistent"

            $result | Should Be $false
        } finally {
            Remove-TestDirectory -Path $workDir
        }
    }
}

Describe "パッケージ管理戦略の既定キャッシュ" {
    It "npm と pip はリポジトリ直下の packages を使う" {
        InModuleScope Devbin {
            Mock Test-Path { return $true }
            Mock Invoke-NpmInstallFromCache {
                return ($PackagesDir -eq (Join-Path $script:DevbinRepositoryRoot "packages"))
            }
            (Invoke-NpmInstallStrategy -BinDir "C:\test" -Config @{}) | Should Be $true
            Mock Test-PipWheelPackages { return @("missing") }
            (Invoke-PipInstallStrategy -BinDir "C:\test" -Config @{ Name = "app"; PipPackage = "app" }) | Should Be $false
            Assert-MockCalled Test-PipWheelPackages -Times 1 -Exactly -ParameterFilter {
                $DirectoryPath -eq (Join-Path $script:DevbinRepositoryRoot "packages\pip-packages")
            }
        }
    }
}

Describe "抽出戦略の分割" {

    $subscriptsDir = Get-DevbinSubscriptsDir

    It "Setup-Strategies.psm1 が残っていない" {
        (Test-Path (Join-Path $subscriptsDir "Setup-Strategies.psm1")) | Should Be $false
    }

    It "Extract が戦略の系統ごとに分かれている" {
        $extractDir = Join-Path $subscriptsDir "Devbin\Extract"
        $files = Get-ChildItem $extractDir -Filter "*.ps1" | ForEach-Object { $_.Name } | Join-SortedText

        $files | Should Be "ArchiveExtraction.ps1,ExecutableStrategy.ps1,ExtractStrategy.ps1,InstallerStrategy.ps1,PackageManagerStrategy.ps1,StandardStrategy.ps1,SubdirectoryStrategy.ps1,TargetDirectoryStrategy.ps1"
    }

    It "戦略の呼び分けは 1 箇所にまとまっている" {
        $extractDir = Join-Path $subscriptsDir "Devbin\Extract"
        $hits = @()
        foreach ($file in (Get-ChildItem $extractDir -Filter "*.ps1")) {
            if ($file.Name -eq "ExtractStrategy.ps1") { continue }
            if (Select-String -Path $file.FullName -Pattern 'PackageConfig\.ExtractStrategy' -Quiet) {
                $hits += $file.Name
            }
        }
        ($hits -join ", ") | Should Be ""
    }

    It "packages.psd1 の戦略名がすべて呼び分けに現れる" {
        $catalog = Import-PackageCatalog -Path (Join-Path $subscriptsDir "config\packages.psd1")
        $catalog.Success | Should Be $true

        $dispatcher = Get-Content (Join-Path $subscriptsDir "Devbin\Extract\ExtractStrategy.ps1") -Raw
        $missing = @()
        foreach ($strategy in (@($catalog.Packages | ForEach-Object { $_.ExtractStrategy }) | Where-Object { $_ } | Sort-Object -Unique)) {
            if ($strategy -eq "CopyToPackages") { continue }
            if ($dispatcher -notmatch ('"' + [regex]::Escape($strategy) + '"')) {
                $missing += $strategy
            }
        }
        ($missing -join ", ") | Should Be ""
    }
}

Describe "MsiExtract 戦略" {

    # msiexec /a の代わりに、TARGETDIR 配下へ MSI の管理者展開イメージ相当のファイルを作成します。
    function Register-MsiExtractMock {
        param([int]$ExitCode = 0, [string[]]$ImageFiles = @("LocalApp\Kiro-Cli\kiro-cli.exe", "tool.msi"))

        $global:DevbinMsiMockExitCode = $ExitCode
        $global:DevbinMsiMockFiles = $ImageFiles
        $global:DevbinMsiMockArguments = $null
        Mock Start-Process -ModuleName Devbin {
            $global:DevbinMsiMockArguments = "$FilePath $ArgumentList"
            $argumentText = "$ArgumentList"
            $targetMatch = [regex]::Match($argumentText, 'TARGETDIR="([^"]+)"')
            if ($targetMatch.Success) {
                $target = $targetMatch.Groups[1].Value
                foreach ($relative in $global:DevbinMsiMockFiles) {
                    $path = Join-Path $target $relative
                    New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null
                    Set-Content -LiteralPath $path -Value $relative -Encoding ASCII
                }
            }
            return [PSCustomObject]@{ ExitCode = $global:DevbinMsiMockExitCode }
        }
    }

    function Clear-MsiExtractMock {
        Remove-Variable -Name DevbinMsiMockExitCode, DevbinMsiMockFiles, DevbinMsiMockArguments, DevbinMsiParams -Scope Global -ErrorAction SilentlyContinue
    }

    It "msiexec /a で展開し、FilePattern に一致するファイルだけを bin へ配置する" {
        $workDir = New-TestDirectory
        try {
            $msi = Join-Path $workDir "tool-1.0.0.msi"
            Set-Content -LiteralPath $msi -Value "msi" -Encoding ASCII
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
            Register-MsiExtractMock
            $global:DevbinMsiParams = @{
                ArchiveFile = $msi
                BinDir      = $binDir
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ ExtractPath = "LocalApp\Kiro-Cli"; FilePattern = '^kiro-cli\.exe$' }
            }

            InModuleScope Devbin {
                Invoke-MsiExtractExtract @global:DevbinMsiParams | Out-Null
            }

            (Test-Path (Join-Path $binDir "kiro-cli.exe")) | Should Be $true
            (Test-Path (Join-Path $binDir "tool.msi")) | Should Be $false
            @(Get-ChildItem $binDir -Recurse -File).Count | Should Be 1
            $global:DevbinMsiMockArguments | Should Match '^msiexec\.exe /a "'
            $global:DevbinMsiMockArguments | Should Match '/qn'
            $global:DevbinMsiMockArguments | Should Match ([regex]::Escape($msi))
        } finally {
            Clear-MsiExtractMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It "msiexec の終了コードが 0 以外なら失敗にする" {
        $workDir = New-TestDirectory
        try {
            $msi = Join-Path $workDir "tool.msi"
            Set-Content -LiteralPath $msi -Value "msi" -Encoding ASCII
            Register-MsiExtractMock -ExitCode 1603
            $global:DevbinMsiParams = @{
                ArchiveFile = $msi
                BinDir      = (Join-Path $workDir "bin")
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ ExtractPath = "LocalApp\Kiro-Cli"; FilePattern = '^kiro-cli\.exe$' }
            }

            InModuleScope Devbin {
                { Invoke-MsiExtractExtract @global:DevbinMsiParams } | Should Throw "exit code: 1603"
            }
        } finally {
            Clear-MsiExtractMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It "ExtractPath が展開イメージに無ければ失敗にする" {
        $workDir = New-TestDirectory
        try {
            $msi = Join-Path $workDir "tool.msi"
            Set-Content -LiteralPath $msi -Value "msi" -Encoding ASCII
            Register-MsiExtractMock
            $global:DevbinMsiParams = @{
                ArchiveFile = $msi
                BinDir      = (Join-Path $workDir "bin")
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ ExtractPath = "ProgramFiles\Missing"; FilePattern = '^kiro-cli\.exe$' }
            }

            InModuleScope Devbin {
                { Invoke-MsiExtractExtract @global:DevbinMsiParams } | Should Throw "Directory not found in MSI image"
            }
        } finally {
            Clear-MsiExtractMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It "FilePattern に一致するファイルが無ければ失敗にする" {
        $workDir = New-TestDirectory
        try {
            $msi = Join-Path $workDir "tool.msi"
            Set-Content -LiteralPath $msi -Value "msi" -Encoding ASCII
            $binDir = Join-Path $workDir "bin"
            Register-MsiExtractMock
            $global:DevbinMsiParams = @{
                ArchiveFile = $msi
                BinDir      = $binDir
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ ExtractPath = "LocalApp\Kiro-Cli"; FilePattern = '^other\.exe$' }
            }

            InModuleScope Devbin {
                { Invoke-MsiExtractExtract @global:DevbinMsiParams } | Should Throw "No file to install was found"
            }
            (Test-Path $binDir) | Should Be $false
        } finally {
            Clear-MsiExtractMock
            Remove-TestDirectory -Path $workDir
        }
    }
}

Describe "BurnMsiExtract 戦略" {

    # Windows 標準の makecab.exe で、指定の名前のファイルを含む CAB を作成します。
    function New-TestCabinet {
        param(
            [string]$Path,
            [hashtable]$Entries
        )

        $workDir = Split-Path $Path -Parent
        $stagingDir = Join-Path $workDir ("cab-" + [Guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null
        $lines = @(
            ".Set CabinetNameTemplate=$(Split-Path $Path -Leaf)",
            ".Set DiskDirectoryTemplate=$workDir",
            ".Set InfFileName=NUL",
            ".Set RptFileName=NUL",
            ".Set Cabinet=on",
            ".Set Compress=on"
        )
        $index = 0
        foreach ($name in $Entries.Keys) {
            $source = Join-Path $stagingDir "f$index"
            [System.IO.File]::WriteAllText($source, [string]$Entries[$name])
            $lines += "`"$source`" `"$name`""
            $index++
        }
        $ddf = Join-Path $stagingDir "cab.ddf"
        Set-Content -LiteralPath $ddf -Value $lines -Encoding ASCII
        & (Join-Path ([Environment]::SystemDirectory) "makecab.exe") /F $ddf | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "makecab failed: $LASTEXITCODE" }
    }

    # .wixburn セクションだけを持つ最小の PE ファイルに、UX コンテナーと添付コンテナーを連結します。
    # 2 つのコンテナーの間には、署名済みの exe 本体と同じように別のデータ (元の署名に相当) を挟みます。
    function New-TestBurnBundle {
        param(
            [string]$Path,
            [string]$UxCab,
            [string]$AttachedCab
        )

        $ux = [System.IO.File]::ReadAllBytes($UxCab)
        $attached = [System.IO.File]::ReadAllBytes($AttachedCab)
        $stubSize = 0x200
        $stub = New-Object byte[] $stubSize
        $stub[0] = 0x4D; $stub[1] = 0x5A
        [BitConverter]::GetBytes([int32]0x40).CopyTo($stub, 0x3C)
        [BitConverter]::GetBytes([uint32]0x00004550).CopyTo($stub, 0x40)
        [BitConverter]::GetBytes([uint16]1).CopyTo($stub, 0x46)
        [BitConverter]::GetBytes([uint16]0).CopyTo($stub, 0x54)
        [System.Text.Encoding]::ASCII.GetBytes(".wixburn").CopyTo($stub, 0x58)
        [BitConverter]::GetBytes([uint32]0x100).CopyTo($stub, 0x58 + 20)
        [BitConverter]::GetBytes([uint32]0x00F14300).CopyTo($stub, 0x100)
        [BitConverter]::GetBytes([uint32]2).CopyTo($stub, 0x104)
        [BitConverter]::GetBytes([uint32]$stubSize).CopyTo($stub, 0x100 + 24)
        [BitConverter]::GetBytes([uint32]1).CopyTo($stub, 0x100 + 40)
        [BitConverter]::GetBytes([uint32]2).CopyTo($stub, 0x100 + 44)
        [BitConverter]::GetBytes([uint32]$ux.Length).CopyTo($stub, 0x100 + 48)
        [BitConverter]::GetBytes([uint32]$attached.Length).CopyTo($stub, 0x100 + 52)
        $gap = New-Object byte[] 24
        for ($i = 0; $i -lt $gap.Length; $i++) { $gap[$i] = 0x30 }

        $stream = [System.IO.File]::Create($Path)
        try {
            foreach ($part in @($stub, $ux, $gap, $attached)) { $stream.Write($part, 0, $part.Length) }
        } finally {
            $stream.Close()
        }
    }

    function New-TestBurnManifest {
        param([string]$MsiHash)

        return @"
<?xml version="1.0" encoding="utf-8"?>
<BurnManifest xmlns="http://schemas.microsoft.com/wix/2008/Burn">
  <Container Id="WixAttachedContainer" FileSize="1" FilePath="bundle.exe" AttachedIndex="1" Attached="yes" Primary="yes" />
  <Payload Id="rt" FilePath="packages\rt\rt.msi" FileSize="3" Hash="$MsiHash" Packaging="embedded" SourcePath="a0" Container="WixAttachedContainer" />
  <MsiPackage Id="rt_x64" Version="1.0.0"><PayloadRef Id="rt" /></MsiPackage>
</BurnManifest>
"@
    }

    function New-TestBurnFixture {
        param(
            [string]$WorkDir,
            [string]$MsiHash = ""
        )

        $msiContent = "msi"
        if (-not $MsiHash) {
            $sha1 = [System.Security.Cryptography.SHA1]::Create()
            $MsiHash = ([BitConverter]::ToString($sha1.ComputeHash([System.Text.Encoding]::ASCII.GetBytes($msiContent))) -replace '-', '')
        }
        $uxCab = Join-Path $WorkDir "ux.cab"
        $attachedCab = Join-Path $WorkDir "attached.cab"
        New-TestCabinet -Path $uxCab -Entries @{ "0" = (New-TestBurnManifest -MsiHash $MsiHash); "u0" = "ux" }
        New-TestCabinet -Path $attachedCab -Entries @{ "a0" = $msiContent }
        $bundle = Join-Path $WorkDir "bundle-1.0.0.exe"
        New-TestBurnBundle -Path $bundle -UxCab $uxCab -AttachedCab $attachedCab
        return $bundle
    }

    # msiexec /a の代わりに、TARGETDIR 配下へ展開イメージ相当のファイルを作成します (extrac32 は実際に実行します)。
    function Register-BurnMsiMock {
        $global:DevbinBurnMsiArguments = @()
        Mock Start-Process -ModuleName Devbin -ParameterFilter { $FilePath -eq "msiexec.exe" } {
            $global:DevbinBurnMsiArguments += "$ArgumentList"
            $targetMatch = [regex]::Match("$ArgumentList", 'TARGETDIR="([^"]+)"')
            foreach ($relative in @("System64\rt140.dll", "System64\rt140_1.dll", "rt.msi")) {
                $path = Join-Path $targetMatch.Groups[1].Value $relative
                New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null
                Set-Content -LiteralPath $path -Value $relative -Encoding ASCII
            }
            return [PSCustomObject]@{ ExitCode = 0 }
        }
    }

    function Clear-BurnMsiMock {
        Remove-Variable -Name DevbinBurnMsiArguments, DevbinBurnParams -Scope Global -ErrorAction SilentlyContinue
    }

    It "添付コンテナーから MSI を取り出して msiexec /a で展開し、FilePattern に一致するファイルだけを bin へ配置する" {
        $workDir = New-TestDirectory
        try {
            $bundle = New-TestBurnFixture -WorkDir $workDir
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
            Register-BurnMsiMock
            $global:DevbinBurnParams = @{
                ArchiveFile = $bundle
                BinDir      = $binDir
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ BurnPackages = @("rt_x64"); ExtractPath = "System64"; FilePattern = '\.dll$' }
            }

            InModuleScope Devbin {
                Invoke-BurnMsiExtractExtract @global:DevbinBurnParams | Out-Null
            }

            (Get-ChildItem $binDir -File | ForEach-Object Name | Join-SortedText) | Should Be "rt140.dll,rt140_1.dll"
            @($global:DevbinBurnMsiArguments).Count | Should Be 1
            # MSI は定義ファイルの FilePath どおりの相対位置に置かれてから展開されます。
            $global:DevbinBurnMsiArguments[0] | Should Match ([regex]::Escape("payload\rt_x64\packages\rt\rt.msi"))
            (Get-Content -LiteralPath (Join-Path $workDir "temp\payload\rt_x64\packages\rt\rt.msi") -Raw) | Should Be "msi"
        } finally {
            Clear-BurnMsiMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It "ペイロードのハッシュが定義ファイルと一致しなければ失敗にする" {
        $workDir = New-TestDirectory
        try {
            $bundle = New-TestBurnFixture -WorkDir $workDir -MsiHash ("0" * 40)
            Register-BurnMsiMock
            $global:DevbinBurnParams = @{
                ArchiveFile = $bundle
                BinDir      = (Join-Path $workDir "bin")
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ BurnPackages = @("rt_x64"); ExtractPath = "System64"; FilePattern = '\.dll$' }
            }

            InModuleScope Devbin {
                { Invoke-BurnMsiExtractExtract @global:DevbinBurnParams } | Should Throw "Payload hash mismatch"
            }
            @($global:DevbinBurnMsiArguments).Count | Should Be 0
        } finally {
            Clear-BurnMsiMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It "定義ファイルに無いパッケージ ID を指定したら失敗にする" {
        $workDir = New-TestDirectory
        try {
            $bundle = New-TestBurnFixture -WorkDir $workDir
            Register-BurnMsiMock
            $global:DevbinBurnParams = @{
                ArchiveFile = $bundle
                BinDir      = (Join-Path $workDir "bin")
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ BurnPackages = @("missing_x64"); ExtractPath = "System64"; FilePattern = '\.dll$' }
            }

            InModuleScope Devbin {
                { Invoke-BurnMsiExtractExtract @global:DevbinBurnParams } | Should Throw "MsiPackage not found in Burn manifest: missing_x64"
            }
        } finally {
            Clear-BurnMsiMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It ".wixburn セクションの無いファイルは Burn 形式ではないとして失敗にする" {
        $workDir = New-TestDirectory
        try {
            $notBundle = Join-Path $workDir "plain.exe"
            [System.IO.File]::WriteAllBytes($notBundle, (New-Object byte[] 512))
            $global:DevbinBurnParams = @{ BundlePath = $notBundle }

            InModuleScope Devbin {
                { Get-BurnContainerLayout @global:DevbinBurnParams } | Should Throw "Not a Burn bundle"
            }
        } finally {
            Clear-BurnMsiMock
            Remove-TestDirectory -Path $workDir
        }
    }
}

Describe "MsiInstall 戦略" {

    function Register-MsiexecMock {
        param([int]$ExitCode = 0)

        $global:DevbinMsiexecCalls = @()
        $global:DevbinMsiexecExitCode = $ExitCode
        Mock Start-Process -ModuleName Devbin -ParameterFilter { $FilePath -eq "msiexec.exe" } {
            $global:DevbinMsiexecCalls += "$ArgumentList"
            return [PSCustomObject]@{ ExitCode = $global:DevbinMsiexecExitCode }
        }
    }

    function Clear-MsiexecMock {
        Remove-Variable -Name DevbinMsiexecCalls, DevbinMsiexecExitCode, DevbinMsiInstallParams -Scope Global -ErrorAction SilentlyContinue
    }

    It "公式インストーラーと同じく msiexec /i /quiet /norestart で導入し、bin には何も置かない" {
        $workDir = New-TestDirectory
        try {
            $msi = Join-Path $workDir "tool-1.0.0.msi"
            Set-Content -LiteralPath $msi -Value "msi" -Encoding ASCII
            $binDir = Join-Path $workDir "bin"
            New-Item -ItemType Directory -Path $binDir -Force | Out-Null
            Register-MsiexecMock
            $global:DevbinMsiInstallParams = @{
                PackageConfig = @{ Name = "Tool"; ExtractStrategy = "MsiInstall"; InstallRoot = "LocalAppData" }
                ArchiveFile   = $msi
                BinDir        = $binDir
                ScriptDir     = $workDir
            }

            $result = InModuleScope Devbin { Invoke-ExtractStrategy @global:DevbinMsiInstallParams }

            $result | Should Be $true
            @($global:DevbinMsiexecCalls).Count | Should Be 1
            $global:DevbinMsiexecCalls[0] | Should Match ('^/i "' + [regex]::Escape($msi) + '" /quiet /norestart /l\*v ')
            @(Get-ChildItem $binDir -Force).Count | Should Be 0
        } finally {
            Clear-MsiexecMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It "再起動が必要 (3010) は成功とし、それ以外の終了コードは失敗にする" {
        $workDir = New-TestDirectory
        try {
            $msi = Join-Path $workDir "tool.msi"
            Set-Content -LiteralPath $msi -Value "msi" -Encoding ASCII
            $global:DevbinMsiInstallParams = @{
                ArchiveFile = $msi
                TempDir     = (Join-Path $workDir "temp")
                Config      = @{ Name = "Tool" }
            }

            Register-MsiexecMock -ExitCode 3010
            InModuleScope Devbin { { Invoke-MsiInstallExtract @global:DevbinMsiInstallParams } | Should Not Throw }

            Register-MsiexecMock -ExitCode 1603
            InModuleScope Devbin { { Invoke-MsiInstallExtract @global:DevbinMsiInstallParams } | Should Throw "exit code: 1603" }
        } finally {
            Clear-MsiexecMock
            Remove-TestDirectory -Path $workDir
        }
    }

    It "アンインストールは UpgradeCode と製品名の両方が一致する製品だけを msiexec /x で削除する" {
        try {
            Register-MsiexecMock
            Mock Get-MsiRelatedProduct -ModuleName Devbin {
                @(
                    [PSCustomObject]@{ ProductCode = "{11111111-1111-1111-1111-111111111111}"; ProductName = "Tool"; Version = "1.1.0" },
                    [PSCustomObject]@{ ProductCode = "{22222222-2222-2222-2222-222222222222}"; ProductName = "Other Product"; Version = "9.0" }
                )
            }

            $result = InModuleScope Devbin {
                Invoke-MsiProductUninstall -Config @{ MsiUpgradeCode = "{A1B2C3D4-E5F6-7890-ABCD-EF1234567890}"; MsiProductName = "Tool" }
            }

            $result | Should Be $true
            @($global:DevbinMsiexecCalls).Count | Should Be 1
            $global:DevbinMsiexecCalls[0] | Should Match '^/x \{11111111-1111-1111-1111-111111111111\} /quiet /norestart '
        } finally {
            Clear-MsiexecMock
        }
    }

    It "製品が既に無い (1605) 場合は成功とし、削除の失敗は警告にとどめる" {
        try {
            Mock Get-MsiRelatedProduct -ModuleName Devbin {
                @([PSCustomObject]@{ ProductCode = "{11111111-1111-1111-1111-111111111111}"; ProductName = "Tool"; Version = "1.0" })
            }
            $global:DevbinMsiInstallParams = @{ Config = @{ MsiUpgradeCode = "{A1B2C3D4-E5F6-7890-ABCD-EF1234567890}"; MsiProductName = "Tool" } }

            Register-MsiexecMock -ExitCode 1605
            (InModuleScope Devbin { Invoke-MsiProductUninstall @global:DevbinMsiInstallParams }) | Should Be $true

            Register-MsiexecMock -ExitCode 1603
            (InModuleScope Devbin { Invoke-MsiProductUninstall @global:DevbinMsiInstallParams }) | Should Be $false
        } finally {
            Clear-MsiexecMock
        }
    }

    It "公式の導入先へ MsiInstall で導入したコンポーネントの削除は msiexec /x を呼ぶ" {
        $workDir = New-TestDirectory
        try {
            Register-MsiexecMock
            Mock Get-MsiRelatedProduct -ModuleName Devbin {
                @([PSCustomObject]@{ ProductCode = "{11111111-1111-1111-1111-111111111111}"; ProductName = "Tool"; Version = "1.0" })
            }
            $global:DevbinMsiInstallParams = @{
                ShortName     = "tool"
                PackageConfig = @{ ShortName = "tool"; ExtractStrategy = "MsiInstall"; InstallRoot = "LocalAppData"; MsiUpgradeCode = "{A1B2C3D4-E5F6-7890-ABCD-EF1234567890}"; MsiProductName = "Tool"; DetectFiles = @("Devbin-Test-Missing-$([Guid]::NewGuid().ToString('N'))\tool.exe") }
                InstallDir    = $workDir
                Manifest      = @{ version = 1; components = @{} }
            }

            InModuleScope Devbin { Remove-ComponentInstalledFiles @global:DevbinMsiInstallParams }

            @($global:DevbinMsiexecCalls).Count | Should Be 1
            $global:DevbinMsiexecCalls[0] | Should Match '^/x \{11111111-1111-1111-1111-111111111111\}'
        } finally {
            Clear-MsiexecMock
            Remove-TestDirectory -Path $workDir
        }
    }
}

Describe "Invoke-ExternalCommand" {

    It "標準エラーへの出力があっても例外にせず、終了コードだけを返す" {
        $workDir = New-TestDirectory
        $savedExitCode = $env:DEVBIN_TEST_EXIT_CODE
        $savedPreference = $global:ErrorActionPreference
        try {
            $commandPath = Join-Path $workDir "command.exe"
            New-TestConsoleCommand -Path $commandPath
            # Windows PowerShell 5.1 で標準エラーが例外になる条件 (Stop とリダイレクトの組み合わせ) です。
            $global:ErrorActionPreference = "Stop"
            foreach ($exitCode in @(0, 3)) {
                $env:DEVBIN_TEST_EXIT_CODE = [string]$exitCode
                $result = @(& (Get-Module Devbin) { param($Path) Invoke-ExternalCommand -FilePath $Path -ArgumentList @("a") } $commandPath 2>$null)
                ($result -join ",") | Should Be ([string]$exitCode)
            }
        } finally {
            $global:ErrorActionPreference = $savedPreference
            $env:DEVBIN_TEST_EXIT_CODE = $savedExitCode
            Remove-TestDirectory -Path $workDir
        }
    }

    It "起動できなければ、以前の終了コードが 0 でも例外にする" {
        $global:LASTEXITCODE = 0
        InModuleScope Devbin { { Invoke-ExternalCommand -FilePath "devbin-no-such-command.exe" } | Should Throw "devbin-no-such-command.exe" }

        # try の中でない場合も、以前の終了コードを返して続けません。
        $command = "Import-Module '$(Join-Path (Get-DevbinSubscriptsDir) "Devbin")'; `$global:LASTEXITCODE = 0; `$code = & (Get-Module Devbin) { Invoke-ExternalCommand -FilePath 'devbin-no-such-command.exe' }; 'code=' + `$code"
        # Windows PowerShell 5.1 は、ErrorActionPreference が Stop の間にリダイレクトした標準エラーを、例外にします。
        $savedPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = "Continue"
            $output = & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -Command $command 2>$null
        } finally {
            $ErrorActionPreference = $savedPreference
        }
        ($output -join "") | Should Not Match "code="
    }
}

Describe "導入後の設定のスクリプトの終了コード" {

    function Invoke-TestSetupScript {
        param([string]$Name, [string]$TargetPath)
        $scriptPath = Join-Path (Get-DevbinSubscriptsDir) "config\templates\$Name"
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $scriptPath -TargetPath $TargetPath | Out-Null
        return $LASTEXITCODE
    }

    # 必要なファイルがそろった場合。フォントは、成功するとレジストリへ登録するため、足りない場合だけを確かめます。
    $cases = @(
        @{ Script = "winflexbison-setup.ps1"; Files = @("win_flex.exe", "win_bison.exe"); Created = "bison.exe" },
        @{ Script = "clang-format-setup.ps1"; Files = @("git-clang-format.bat"); Created = "git-clang-format.bat" },
        @{ Script = "pwsh-setup.ps1"; Files = @("pwsh.exe"); Created = "pwsh.exe" },
        @{ Script = "strawberry-perl-setup.ps1"; Files = @("perl\bin\perl.exe"); Created = "perl\bin\strawberry-perl.exe" },
        @{ Script = "font-setup.ps1"; Files = @("a\UDEVGothicHSRFJPDOCEM-Bold.ttf", "readme.txt"); Created = "" }
    )

    foreach ($case in $cases) {
        It "$($case.Script) は、必要なファイルがなければ 0 以外を返す" {
            $workDir = New-TestDirectory
            try {
                foreach ($file in $case.Files) { New-Item -ItemType File -Path (Join-Path $workDir $file) -Value "@py -3 %*" -Force | Out-Null }
                if ($case.Created) {
                    # pwsh.exe は中身が仮のファイルです。アイコンを作れなくても成功とします。
                    Invoke-TestSetupScript -Name $case.Script -TargetPath $workDir | Should Be 0
                    Test-Path (Join-Path $workDir $case.Created) | Should Be $true
                    foreach ($file in @(Get-ChildItem -LiteralPath $workDir -Recurse -File)) { Remove-Item -LiteralPath $file.FullName -Force }
                }
                Invoke-TestSetupScript -Name $case.Script -TargetPath $workDir | Should Not Be 0
            } finally {
                Remove-TestDirectory -Path $workDir
            }
        }
    }

    foreach ($lockedPath in @("c\bin\gcc.exe", "portable.perl")) {
        It "strawberry-perl-setup.ps1 は、$lockedPath を削除できなければ 0 以外を返し、もう一度動かすと残りを削除する" {
            $workDir = New-TestDirectory
            $lockedFile = Join-Path $workDir $lockedPath
            $lock = $null
            try {
                foreach ($file in @("perl\bin\perl.exe", "perl\vendor\lib\a.pm", "c\bin\gcc.exe", "portable.perl", "portableshell.bat")) {
                    New-Item -ItemType File -Path (Join-Path $workDir $file) -Force | Out-Null
                }
                if ($env:OS -eq "Windows_NT") { $lock = [IO.File]::Open($lockedFile, "Open", "Read", "None") } else { & chmod 555 (Split-Path $lockedFile) }
                Invoke-TestSetupScript -Name "strawberry-perl-setup.ps1" -TargetPath $workDir | Should Not Be 0
                Test-Path -LiteralPath $lockedFile | Should Be $true

                if ($lock) { $lock.Dispose() } else { & chmod 755 (Split-Path $lockedFile) }
                Invoke-TestSetupScript -Name "strawberry-perl-setup.ps1" -TargetPath $workDir | Should Be 0
                foreach ($path in @("c", "perl\vendor", "portable.perl", "portableshell.bat")) { Test-Path -LiteralPath (Join-Path $workDir $path) | Should Be $false }
            } finally {
                if ($lock) { $lock.Dispose() } elseif ($env:OS -ne "Windows_NT") { & chmod 755 (Split-Path $lockedFile) }
                Remove-TestDirectory -Path $workDir
            }
        }
    }

    Context "フォントの導入先に利用者のファイルがある場合" {
        Mock New-Item -ParameterFilter { $Path -like "HKCU:*" } { }
        Mock Set-ItemProperty { $global:DevbinTestFonts += $Name }

        It "必要なフォントだけを置いて登録し、利用者のファイルを消さない" {
            $global:DevbinTestFonts = @()
            $root = New-TestDirectory
            try {
                $package = (Import-DevbinDataFile -Path (Join-Path (Get-DevbinSubscriptsDir) "config\packages.psd1")).Packages | Where-Object { $_.PostSetupScript -eq "font-setup.ps1" }
                $installDir = Join-Path $root "bin"
                $targetPath = Join-Path $installDir $package.TargetDirectory
                foreach ($file in @("my-notes.txt", "sub\mine.ttf")) { New-Item -ItemType File -Path (Join-Path $targetPath $file) -Force | Out-Null }
                $archive = Join-Path $root "font.zip"
                New-TestArchive -Path $archive -Entries @("LICENSE.txt", "ttf\UDEVGothicHSRFEM-Regular.ttf", "ttf\UDEVGothicHSRFJPDOCEM-Regular.ttf",
                    "ttf\UDEVGothicHSRFJPDOCEM-Bold.ttf", "ttf\UDEVGothicHSRFJPDOCEM-Italic.ttf", "UDEVGothicHSRFJPDOCEM-BoldItalic.ttf")
                & (Get-Module Devbin) { param($Archive, $InstallDir, $TempDir, $Package) Invoke-TargetDirectoryExtract -ArchiveFile $Archive -BinDir $InstallDir -TempDir $TempDir -Config $Package } `
                    $archive $installDir (Join-Path $root "temp") $package | Out-Null
                # フォントが足りないと、スクリプトは exit 1 で終わります。動かす前に、展開の結果を確かめます。
                $getFiles = { Get-ChildItem -LiteralPath $targetPath -Recurse -File | ForEach-Object { $_.Name } | Join-SortedText }
                $expectedFiles = "UDEVGothicHSRFJPDOCEM-Bold.ttf,UDEVGothicHSRFJPDOCEM-BoldItalic.ttf,UDEVGothicHSRFJPDOCEM-Italic.ttf,UDEVGothicHSRFJPDOCEM-Regular.ttf,mine.ttf,my-notes.txt"
                (& $getFiles) | Should Be $expectedFiles

                # 模擬が効いていないと、利用者のフォントの登録を変えてしまいます。同じ動かし方のスクリプトから、模擬 (Function) が呼ばれることを先に確かめます。
                $probe = Join-Path $root "probe.ps1"
                Set-Content -LiteralPath $probe -Encoding ASCII -Value '"$((Get-Command Set-ItemProperty).CommandType) $((Get-Command New-Item).CommandType)"'
                (& $probe) | Should Be "Function Function"

                & (Join-Path (Get-DevbinSubscriptsDir) "config\templates\font-setup.ps1") -TargetPath $targetPath

                (& $getFiles) | Should Be $expectedFiles
                $global:DevbinTestFonts.Count | Should Be 4
            } finally {
                Remove-Variable -Name DevbinTestFonts -Scope Global -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $root
            }
        }
    }

    It "vscode-setup.ps1 は、保存先を決められなければ 0 以外を返す" {
        $savedProgramData = $env:ProgramData
        try {
            $env:ProgramData = ""
            Invoke-TestSetupScript -Name "vscode-setup.ps1" -TargetPath ([IO.Path]::GetTempPath()) | Should Not Be 0
        } finally {
            $env:ProgramData = $savedProgramData
        }
    }

    It "Setup-VSBT.ps1 は、MSI の展開の失敗で中断する" {
        $source = Get-Content (Join-Path (Get-DevbinSubscriptsDir) "Setup-VSBT.ps1") -Raw
        $source | Should Match 'throw "Failed to extract MSI'
    }
}

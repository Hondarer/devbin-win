# PackageSha256.Tests.ps1
# packages.psd1 の Sha256 を書く補助のコマンド (Update-PackageSha256.ps1) のテスト
# 外部と通信しないよう、取得の処理をモックにします。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

$oldSha256 = "0" * 64
$newSha256 = "ab" * 32

# {NL} は改行、{SHA} は Sha256 の行です。コメントや、入れ子のハッシュテーブルの DownloadUrl は変わらないことを確かめます。
$catalogTemplate = @(
    "@{"
    "    Packages = @("
    "        # tool の説明"
    "        @{"
    "            Name = `"Tool`""
    "            ShortName = `"tool`""
    "            Version = `"1.0.0`""
    "            DownloadUrl = `"https://example.invalid/tool-1.0.0.zip`"  # 取得元"
    "{SHA}"
    "            Nested = @{ DownloadUrl = `"https://example.invalid/nested.zip`" }"
    "            DependsOn = @()"
    "        },"
    "        @{"
    "            Name = `"Other`""
    "            ShortName = `"other`""
    "            Version = `"1.0.0`""
    "            DownloadUrl = `"https://github.com/owner/other/releases/download/v1/other-1.0.0.zip`""
    "            Sha256 = `"$oldSha256`""
    "        },"
    "        @{"
    "            Name = `"Exempt`""
    "            ShortName = `"exempt`""
    "            Version = `"1.0.0`""
    "            DownloadUrl = `"https://example.invalid/exempt-1.0.0.zip`""
    "            Sha256Exempt = `"理由`""
    "        }"
    "    )"
    "}"
    ""
)

function Get-TestCatalogText {
    param([string]$Sha256Line, [string]$NewLine = "`n")
    $lines = @($catalogTemplate | ForEach-Object { if ($_ -ne "{SHA}") { $_ } elseif ($Sha256Line) { $Sha256Line } })
    return ($lines -join $NewLine)
}

function New-TestCatalogPath {
    param([string]$Directory, [string]$Text, [bool]$Bom = $true)
    $path = Join-Path $Directory "packages.psd1"
    [System.IO.File]::WriteAllText($path, $Text, (New-Object System.Text.UTF8Encoding($Bom)))
    return $path
}

Describe "Set-PackageSha256" {

    foreach ($case in @(
        @{ Name = "BOM 付きの LF"; Bom = $true; NewLine = "`n" },
        @{ Name = "BOM なしの CRLF"; Bom = $false; NewLine = "`r`n" }
    )) {
        foreach ($before in @("", "            Sha256 = `"$oldSha256`"", "            Sha256 = '$oldSha256'")) {
            It "$($case.Name) のファイルで、Sha256 の行だけを$(if ($before) { "書き換える" } else { "DownloadUrl の次に加える" }) ($($before.Trim()))" {
                $dir = New-TestDirectory
                try {
                    $path = New-TestCatalogPath -Directory $dir -Bom $case.Bom -Text (Get-TestCatalogText -Sha256Line $before -NewLine $case.NewLine)
                    Set-PackageSha256 -Path $path -ShortName "tool" -Sha256 $newSha256

                    $encoding = New-Object System.Text.UTF8Encoding($case.Bom)
                    $expected = @($encoding.GetPreamble()) + @($encoding.GetBytes((Get-TestCatalogText -Sha256Line "            Sha256 = `"$newSha256`"" -NewLine $case.NewLine)))
                    $actual = [System.IO.File]::ReadAllBytes($path)
                    [BitConverter]::ToString($actual) | Should Be ([BitConverter]::ToString([byte[]]$expected))
                } finally {
                    Remove-TestDirectory -Path $dir
                }
            }
        }
    }

    It "照合の対象外の部品と、定義がない部品は書き換えない" {
        $dir = New-TestDirectory
        try {
            $text = Get-TestCatalogText
            $path = New-TestCatalogPath -Directory $dir -Text $text
            { Set-PackageSha256 -Path $path -ShortName "exempt" -Sha256 $newSha256 } | Should Throw "Sha256Exempt"
            { Set-PackageSha256 -Path $path -ShortName "missing" -Sha256 $newSha256 } | Should Throw "missing"
            [System.IO.File]::ReadAllText($path) | Should Be $text
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }
}

Describe "Update-PackageSha256" {

    # 取得したファイルの中身は "downloaded" です。
    $global:DevbinTestSha256 = @{ Published = ""; Downloads = 0; DownloadFails = $false; ReceivedSha256 = "" }
    Mock Invoke-WebRequest -ModuleName Devbin {
        $global:DevbinTestSha256.Downloads++
        if ($global:DevbinTestSha256.DownloadFails) { throw "(404) Not Found" }
        [System.IO.File]::WriteAllText($OutFile, "downloaded")
    }
    Mock Start-Sleep -ModuleName Devbin { }
    Mock Get-GitHubReleaseAsset -ModuleName Devbin {
        [PSCustomObject]@{ Url = "https://api.github.com/repos/owner/other/releases/assets/1"; Sha256 = $global:DevbinTestSha256.Published }
    }
    $dataDir = New-TestDirectory
    $dataPath = Join-Path $dataDir "data"
    [System.IO.File]::WriteAllText($dataPath, "downloaded")
    $downloadedSha256 = Get-FileSha256 -Path $dataPath
    Remove-TestDirectory -Path $dataDir

    # 戻り値: Result / Text (画面の表示) / Packages (書き換えた後の定義)
    function Invoke-TestUpdate {
        param([string]$Path, [string[]]$ShortNames)
        $output = @(Update-PackageSha256 -ConfigPath $Path -ShortNames $ShortNames 6>&1)
        return @{
            Result   = $output[-1]
            Text     = (@($output | Select-Object -First ($output.Count - 1)) | ForEach-Object { "$_" }) -join "`n"
            Packages = (Import-PackageCatalog -Path $Path -SkipValidation).Packages
        }
    }

    It "取得したファイルの値を書き、配布元の値と比べたかを表示する" {
        $dir = New-TestDirectory
        try {
            $path = New-TestCatalogPath -Directory $dir -Text (Get-TestCatalogText)
            foreach ($case in @(
                @{ ShortName = "tool"; Published = ""; Text = "配布元の値: なし。取得したファイルから計算" },
                @{ ShortName = "other"; Published = ""; Text = "配布元の値: なし。取得したファイルから計算" },
                @{ ShortName = "other"; Published = $downloadedSha256; Text = "配布元の値: 一致" }
            )) {
                $global:DevbinTestSha256.Published = $case.Published
                # いまの Sha256 と違っていても、取得したファイルの値を書きます。
                $global:DevbinTestSha256.Downloads = 0
                $update = Invoke-TestUpdate -Path $path -ShortNames @($case.ShortName)
                ($update.Result.Errors -join "|") | Should Be ""
                $update.Result.Success | Should Be $true
                $global:DevbinTestSha256.Downloads | Should Be 1
                $update.Text.Contains("$($case.ShortName): $downloadedSha256 を書き込みました ($($case.Text))") | Should Be $true
                (Get-PackageByShortName -ShortName $case.ShortName -Packages $update.Packages).Sha256 | Should Be $downloadedSha256
            }
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "配布元の値と異なる場合と、取得できない場合は、定義を変えない" {
        $dir = New-TestDirectory
        try {
            $text = Get-TestCatalogText
            $path = New-TestCatalogPath -Directory $dir -Text $text
            $global:DevbinTestSha256.Published = $newSha256
            $update = Invoke-TestUpdate -Path $path -ShortNames @("other")
            $update.Result.Success | Should Be $false
            ($update.Result.Errors -join "|") | Should Match "other: .*$newSha256.*$downloadedSha256"
            [System.IO.File]::ReadAllText($path) | Should Be $text

            $global:DevbinTestSha256.DownloadFails = $true
            $update = Invoke-TestUpdate -Path $path -ShortNames @("tool")
            $update.Result.Success | Should Be $false
            ($update.Result.Errors -join "|") | Should Match "tool: .*404"
            [System.IO.File]::ReadAllText($path) | Should Be $text
        } finally {
            $global:DevbinTestSha256.DownloadFails = $false
            Remove-TestDirectory -Path $dir
        }
    }

    It "1 つに失敗しても、ほかの部品の値を書く" {
        $dir = New-TestDirectory
        try {
            $path = New-TestCatalogPath -Directory $dir -Text (Get-TestCatalogText)
            $update = Invoke-TestUpdate -Path $path -ShortNames @("exempt,tool")
            $update.Result.Success | Should Be $false
            @($update.Result.Errors).Count | Should Be 1
            ($update.Result.Errors -join "|") | Should Match "^exempt: "
            (Get-PackageByShortName -ShortName "tool" -Packages $update.Packages).Sha256 | Should Be $downloadedSha256
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    It "知らない名前と空の指定では、何も取得しない" {
        $dir = New-TestDirectory
        try {
            $path = New-TestCatalogPath -Directory $dir -Text (Get-TestCatalogText)
            $global:DevbinTestSha256.Downloads = 0
            (Invoke-TestUpdate -Path $path -ShortNames @("tool", "missing")).Result.Success | Should Be $false
            (Invoke-TestUpdate -Path $path -ShortNames @("")).Result.Success | Should Be $false
            $global:DevbinTestSha256.Downloads | Should Be 0
        } finally {
            Remove-TestDirectory -Path $dir
        }
    }

    Remove-Variable -Name DevbinTestSha256 -Scope Global -ErrorAction SilentlyContinue
}

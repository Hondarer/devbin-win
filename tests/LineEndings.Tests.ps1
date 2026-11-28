# LineEndings.Tests.ps1
# リポジトリ内ファイルの文字コード・改行コード規約 (AGENTS.md) の回帰テスト
# .cmd は LF のみだと cmd.exe がラベルや括弧ブロックを正しく処理できないため CRLF を必須とします。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")

function Get-RepoFiles {
    param([string]$Filter)

    $root = Get-DevbinRepoRoot
    Get-ChildItem -Path $root -Filter $Filter -Recurse -File |
        Where-Object { $_.FullName -notmatch '[\\/](\.git|bin|data|log|work)[\\/]' }
}

Describe "Batch file line endings" {

    It ".cmd は BOM なし・CRLF のみで、末尾が改行で終わる" {
        $files = @(Get-RepoFiles -Filter "*.cmd")
        $files.Count | Should BeGreaterThan 0

        foreach ($file in $files) {
            $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
            $name = $file.FullName

            $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
            if ($hasBom) { throw "BOM found: $name" }

            $lf = 0; $crlf = 0; $loneCr = 0
            for ($i = 0; $i -lt $bytes.Length; $i++) {
                if ($bytes[$i] -eq 0x0A) {
                    if ($i -gt 0 -and $bytes[$i - 1] -eq 0x0D) { $crlf++ } else { $lf++ }
                } elseif ($bytes[$i] -eq 0x0D -and ($i + 1 -ge $bytes.Length -or $bytes[$i + 1] -ne 0x0A)) {
                    $loneCr++
                }
            }
            if ($lf -gt 0) { throw "LF-only line ending ($lf) found: $name" }
            if ($loneCr -gt 0) { throw "Lone CR ($loneCr) found: $name" }
            if ($crlf -eq 0) { throw "No CRLF found: $name" }
            if ($bytes[$bytes.Length - 1] -ne 0x0A) { throw "Missing final newline: $name" }
        }
    }

    It ".gitattributes は .cmd を eol=crlf に固定している" {
        $attributes = Get-Content (Join-Path (Get-DevbinRepoRoot) ".gitattributes") -Raw
        $attributes | Should Match '(?m)^\*\.cmd\s+text\s+eol=crlf\s*$'
    }
}

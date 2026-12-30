# PackageHashUpdate.ps1
# packages.psd1 の Sha256 の更新 (Update-PackageSha256.ps1 の実処理)

# パッケージ定義の文字列の中で、指定した部品の Sha256 を書き換え
# Sha256 がなければ、DownloadUrl の次の行に加えます。ほかの行と改行コードは変えません。
# 戻り値: 書き換えた後の文字列。書き換えられない場合は例外を送出
function Set-PackageSha256Text {
    param(
        [string]$Text,
        [string]$ShortName,
        [string]$Sha256
    )

    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Failed to parse the package definitions: $($parseErrors[0].Message)"
    }

    $entries = $null
    foreach ($table in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $true)) {
        $candidate = @{}
        foreach ($pair in $table.KeyValuePairs) { $candidate[$pair.Item1.Extent.Text.Trim('"', "'")] = $pair }
        if (-not $candidate.ContainsKey("ShortName") -or -not $candidate.ContainsKey("Name")) { continue }
        if ($candidate["ShortName"].Item2.Extent.Text.Trim('"', "'") -eq $ShortName) {
            $entries = $candidate
            break
        }
    }
    if (-not $entries) { throw "Package not found: $ShortName" }
    if ($entries.ContainsKey("Sha256Exempt")) {
        throw "$ShortName は、Sha256Exempt により照合の対象外です: $($entries["Sha256Exempt"].Item2.Extent.Text)"
    }

    if ($entries.ContainsKey("Sha256")) {
        $extent = $entries["Sha256"].Item2.Extent
        return $Text.Substring(0, $extent.StartOffset) + "`"$Sha256`"" + $Text.Substring($extent.EndOffset)
    }

    if (-not $entries.ContainsKey("DownloadUrl")) { throw "$ShortName に DownloadUrl がありません" }
    $lineStart = $Text.LastIndexOf("`n", $entries["DownloadUrl"].Item1.Extent.StartOffset) + 1
    $indent = $Text.Substring($lineStart, $entries["DownloadUrl"].Item1.Extent.StartOffset - $lineStart)
    $lineEnd = $Text.IndexOf("`n", $entries["DownloadUrl"].Item2.Extent.EndOffset)
    if ($lineEnd -lt 0 -or $indent.Trim()) { throw "$ShortName の DownloadUrl が 1 行に書かれていないため、Sha256 を加えられません" }
    $newLine = if ($lineEnd -gt 0 -and $Text[$lineEnd - 1] -eq "`r") { "`r`n" } else { "`n" }
    return $Text.Substring(0, $lineEnd + 1) + "${indent}Sha256 = `"$Sha256`"$newLine" + $Text.Substring($lineEnd + 1)
}

# パッケージ定義のファイルの、指定した部品の Sha256 を書き換え。BOM の有無は変えません。
function Set-PackageSha256 {
    param(
        [string]$Path,
        [string]$ShortName,
        [string]$Sha256
    )

    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $offset = if ($hasBom) { 3 } else { 0 }
    $text = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes, $offset, $bytes.Length - $offset)
    $newText = Set-PackageSha256Text -Text $text -ShortName $ShortName -Sha256 $Sha256
    [System.IO.File]::WriteAllText($Path, $newText, (New-Object System.Text.UTF8Encoding($hasBom)))
}

# 配布物を取得して SHA-256 を計算し、パッケージ定義の Sha256 を書き換え
# 取得したファイルは、いまの Sha256 とは照合しません。GitHub のリリースに値 (digest) があれば比べ、異なる場合は書き換えません。
# 1 つの部品に失敗しても、ほかの部品は続けます。
# 戻り値: Success / Errors
function Update-PackageSha256 {
    param(
        [string]$ConfigPath,
        [string[]]$ShortNames
    )

    # Sha256 がない定義にも値を書けるよう、整合性の検査は行いません。
    $catalog = Import-PackageCatalog -Path $ConfigPath -SkipValidation
    if (-not $catalog.Success) {
        return [PSCustomObject]@{ Success = $false; Errors = @($catalog.Errors) }
    }
    if (@($ShortNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count -eq 0) {
        return [PSCustomObject]@{ Success = $false; Errors = @("ShortName が指定されていません") }
    }
    try {
        $targetPackages = @(Select-TargetPackages -Packages $catalog.Packages -ShortNames $ShortNames)
    } catch {
        return [PSCustomObject]@{ Success = $false; Errors = @($_.Exception.Message) }
    }

    $errors = @()
    foreach ($package in $targetPackages) {
        $shortName = [string]$package.ShortName
        $tempDir = $null
        try {
            if ($package.ContainsKey("Sha256Exempt")) { throw "Sha256Exempt により照合の対象外です: $($package.Sha256Exempt)" }
            $target = Get-ArchiveDownloadTargets -Packages @($package) | Select-Object -First 1
            if (-not $target) { throw "DownloadUrl がありません" }

            $tempDir = New-DevbinTempDirectory -Prefix "devbin-sha256"
            $filePath = Join-Path $tempDir $target.FileName
            $outcome = @{}
            if (-not (Save-DownloadedFile -Url $target.Url -OutputPath $filePath -Headers $target.Headers -Outcome $outcome)) {
                throw "配布物を取得できません: $($outcome.Failure.Message)"
            }
            $sha256 = Get-FileSha256 -Path $filePath

            $publishedSha256 = if (Get-GitHubReleaseUrlParts -Url $target.Url) { (Get-GitHubReleaseAsset -Url $target.Url).Sha256 } else { "" }
            if ($publishedSha256 -and $publishedSha256 -ne $sha256) {
                throw "取得したファイルの SHA-256 が、配布元の値と一致しません (配布元: $publishedSha256、実際: $sha256)。定義は変えません"
            }

            Set-PackageSha256 -Path $ConfigPath -ShortName $shortName -Sha256 $sha256
            $verification = if ($publishedSha256) { "一致" } else { "なし。取得したファイルから計算" }
            Write-Host "${shortName}: $sha256 を書き込みました (配布元の値: $verification)" -ForegroundColor Green
        } catch {
            $errors += "${shortName}: $($_.Exception.Message)"
            Write-Host "${shortName}: $($_.Exception.Message)" -ForegroundColor Red
        } finally {
            if ($tempDir) { Remove-DevbinTempDirectory -Path $tempDir }
        }
    }
    return [PSCustomObject]@{ Success = ($errors.Count -eq 0); Errors = $errors }
}

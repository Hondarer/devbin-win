# ComponentStatus.ps1
# バージョン比較ロジックおよびコンポーネントの総合状態判定

# バージョン文字列を比較用トークン配列へ分割
function Get-VersionTokens {
    param([string]$Version)

    if ([string]::IsNullOrWhiteSpace($Version)) {
        return $null
    }

    $tokens = [regex]::Split($Version.Trim(), '[.-]') | Where-Object { $_ -ne "" }
    if (-not $tokens -or $tokens.Count -eq 0) {
        return $null
    }

    return @($tokens)
}

# 2 つのバージョン文字列をセマンティックに比較
# 戻り値: 1 (左辺が新しい)、0 (等しい)、-1 (右辺が新しい)、$null (比較不能)
function Compare-PackageVersion {
    param(
        [string]$LeftVersion,
        [string]$RightVersion
    )

    $leftTokens = Get-VersionTokens -Version $LeftVersion
    $rightTokens = Get-VersionTokens -Version $RightVersion

    if (-not $leftTokens -or -not $rightTokens) {
        return $null
    }

    $maxCount = [Math]::Max($leftTokens.Count, $rightTokens.Count)
    for ($i = 0; $i -lt $maxCount; $i++) {
        $leftExists = $i -lt $leftTokens.Count
        $rightExists = $i -lt $rightTokens.Count

        if (-not $leftExists -and -not $rightExists) {
            continue
        }

        if (-not $leftExists) {
            $rightToken = $rightTokens[$i]
            if ($rightToken -match '^\d+$') {
                if ([int64]$rightToken -eq 0) {
                    continue
                }
                return -1
            }
            return $null
        }

        if (-not $rightExists) {
            $leftToken = $leftTokens[$i]
            if ($leftToken -match '^\d+$') {
                if ([int64]$leftToken -eq 0) {
                    continue
                }
                return 1
            }
            return $null
        }

        $leftToken = $leftTokens[$i]
        $rightToken = $rightTokens[$i]
        $leftIsNumeric = $leftToken -match '^\d+$'
        $rightIsNumeric = $rightToken -match '^\d+$'

        # r777 と r1000 のように英字の後に数字が続く区切りは、英字が同じなら数字の大小で比較します。
        # 桁数の上限は、int64 で扱える範囲です。
        $leftMatch = [regex]::Match($leftToken, '^([A-Za-z]+)(\d{1,18})$')
        $rightMatch = [regex]::Match($rightToken, '^([A-Za-z]+)(\d{1,18})$')
        if ($leftMatch.Success -and $rightMatch.Success -and $leftMatch.Groups[1].Value -eq $rightMatch.Groups[1].Value) {
            $leftToken = $leftMatch.Groups[2].Value
            $rightToken = $rightMatch.Groups[2].Value
            $leftIsNumeric = $true
            $rightIsNumeric = $true
        }

        # 25a と 27 のように数字の後に英字が続く区切りは、数字の大小で比較し、数字が同じなら英字で比較します。
        # 英字の付いた版は、同じ数字の版の後に出された修正版のため、英字のない版より新しいとします (0.3.27 < 0.3.27a < 0.3.27b)。
        $leftMatch = [regex]::Match($leftToken, '^(\d{1,18})([A-Za-z]*)$')
        $rightMatch = [regex]::Match($rightToken, '^(\d{1,18})([A-Za-z]*)$')
        if ($leftMatch.Success -and $rightMatch.Success -and -not ($leftIsNumeric -and $rightIsNumeric)) {
            $leftNumber = [int64]$leftMatch.Groups[1].Value
            $rightNumber = [int64]$rightMatch.Groups[1].Value
            if ($leftNumber -gt $rightNumber) { return 1 }
            if ($leftNumber -lt $rightNumber) { return -1 }
            $leftToken = $leftMatch.Groups[2].Value
            $rightToken = $rightMatch.Groups[2].Value
            $leftIsNumeric = $false
            $rightIsNumeric = $false
        }

        if ($leftIsNumeric -and $rightIsNumeric) {
            $leftNumber = [int64]$leftToken
            $rightNumber = [int64]$rightToken
            if ($leftNumber -gt $rightNumber) { return 1 }
            if ($leftNumber -lt $rightNumber) { return -1 }
            continue
        }

        if ($leftIsNumeric -ne $rightIsNumeric) {
            return $null
        }

        $cmp = [string]::Compare($leftToken, $rightToken, $true)
        if ($cmp -gt 0) { return 1 }
        if ($cmp -lt 0) { return -1 }
    }

    return 0
}

# パッケージ定義が、インストール済みの部品より新しいかを、版と改訂番号で判定
# 改訂番号は、版が同じ場合だけ比べます。導入の記録に番号がない場合は 0 とみなします。
function Test-PackageDefinitionNewer {
    param(
        [hashtable]$PackageConfig,
        [string]$PackageVersion,
        [string]$InstalledVersion,
        # 導入の記録 (記録がない場合は $null)
        [hashtable]$ComponentData
    )

    $comparison = Compare-PackageVersion -LeftVersion $PackageVersion -RightVersion $InstalledVersion
    if ($comparison -ne 0) {
        return $comparison -eq 1
    }

    $installedRevision = if ($ComponentData -and $ComponentData.ContainsKey("revision")) { [int]$ComponentData.revision } else { 0 }
    return (Get-PackageRevision -PackageConfig $PackageConfig) -gt $installedRevision
}

# パッケージ定義の版または改訂番号が、インストール済みの部品より新しいかを判定
function Test-ComponentUpdateable {
    param(
        [hashtable]$Manifest,
        [hashtable]$PackageConfig,
        [string]$PackagesDir = ""
    )

    $shortName = $PackageConfig.ShortName
    if (-not $Manifest.components.ContainsKey($shortName)) {
        return $false
    }

    # 自己更新するコンポーネントは、マニフェストの記録版と実物が一致しないため更新判定の対象外とします。
    # 定義の版で入れ直す場合は、利用者が明示的に再インストールを選択します。
    if ($PackageConfig.ContainsKey("SelfUpdating") -and [bool]$PackageConfig.SelfUpdating) {
        return $false
    }

    $installedComponent = $Manifest.components[$shortName]
    $installedVersion = if ($installedComponent.ContainsKey("version")) { [string]$installedComponent.version } else { "" }
    $packageVersion = Resolve-PackageVersion -PackageConfig $PackageConfig -PackagesDir $PackagesDir

    return (Test-PackageDefinitionNewer `
        -PackageConfig $PackageConfig `
        -PackageVersion $packageVersion `
        -InstalledVersion $installedVersion `
        -ComponentData $installedComponent)
}

# 文字列から版を抜き出します (戻り値: 版の文字列。見つからない場合は "")。
# Pattern にキャプチャ グループがある場合は、値のあるグループを "." で連結します。
function Get-VersionFromText {
    param(
        [string]$Text,
        [string]$Pattern = ""
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    if ([string]::IsNullOrWhiteSpace($Pattern)) { $Pattern = '\d+(?:\.\d+)+' }

    $match = [regex]::Match($Text, $Pattern)
    if (-not $match.Success) { return "" }
    if ($match.Groups.Count -le 1) { return $match.Value }

    $parts = @()
    for ($i = 1; $i -lt $match.Groups.Count; $i++) {
        if ($match.Groups[$i].Success -and $match.Groups[$i].Value) { $parts += $match.Groups[$i].Value }
    }
    return ($parts -join ".")
}

# フォント ファイルの name テーブルから版の文字列 (nameID 5) を読み取ります (戻り値: 版の文字列。読み取れない場合は "")。
# エクスプローラーのプロパティに表示される「バージョン」と同じ値です。
function Get-FontFileVersionText {
    param([string]$Path)

    $stream = $null
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        $reader = New-Object System.IO.BinaryReader($stream)
        $readUInt16 = { $b = $reader.ReadBytes(2); [int]$b[0] * 256 + $b[1] }
        $readUInt32 = { $b = $reader.ReadBytes(4); (([long]$b[0] * 256 + $b[1]) * 256 + $b[2]) * 256 + $b[3] }

        # フォント コレクション (.ttc) は、先頭のフォントを読みます。
        $fontOffset = 0
        if ([System.Text.Encoding]::ASCII.GetString($reader.ReadBytes(4)) -eq "ttcf") {
            $stream.Position = 12
            $fontOffset = & $readUInt32
        }

        $stream.Position = $fontOffset + 4
        $tableCount = & $readUInt16
        $stream.Position = $fontOffset + 12
        $nameOffset = -1
        for ($i = 0; $i -lt $tableCount; $i++) {
            $tag = [System.Text.Encoding]::ASCII.GetString($reader.ReadBytes(4))
            $null = & $readUInt32
            $offset = & $readUInt32
            $null = & $readUInt32
            if ($tag -eq "name") { $nameOffset = $offset; break }
        }
        if ($nameOffset -lt 0) { return "" }

        $stream.Position = $nameOffset + 2
        $recordCount = & $readUInt16
        $stringOffset = & $readUInt16
        $fallback = ""
        for ($i = 0; $i -lt $recordCount; $i++) {
            $platformId = & $readUInt16
            $null = & $readUInt16
            $languageId = & $readUInt16
            $nameId = & $readUInt16
            $length = & $readUInt16
            $offset = & $readUInt16
            if ($nameId -ne 5) { continue }

            $recordEnd = $stream.Position
            $stream.Position = $nameOffset + $stringOffset + $offset
            $bytes = $reader.ReadBytes($length)
            $stream.Position = $recordEnd
            # Windows (3) と Unicode (0) は UTF-16 BE、Macintosh (1) は 1 バイト文字で格納されています。
            $encoding = if ($platformId -eq 1) { [System.Text.Encoding]::ASCII } else { [System.Text.Encoding]::BigEndianUnicode }
            $text = $encoding.GetString($bytes)
            if ($platformId -eq 3 -and $languageId -eq 0x409) { return $text }
            if (-not $fallback) { $fallback = $text }
        }
        return $fallback
    } catch {
        return ""
    } finally {
        if ($stream) { $stream.Dispose() }
    }
}

# 実行ファイルまたはフォント ファイルから版の読み取りを開始します。
# ファイル内の版情報で読み取れた場合は Version に結果を格納し、プロセスを起動した場合は Process に格納します。
# 複数の読み取りを並列に進めるため、プロセスの終了は Wait-VersionProbe で待ちます。
function Start-VersionProbe {
    param(
        [string]$Path,
        [string[]]$Arguments = @(),
        [string]$Pattern = ""
    )

    $probe = @{ Version = ""; Process = $null; Pattern = $Pattern; StdoutTask = $null; StderrTask = $null }
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $probe
    }

    if ([System.IO.Path]::GetExtension($Path) -in @(".ttf", ".otf", ".ttc")) {
        $probe.Version = Get-VersionFromText -Text (Get-FontFileVersionText -Path $Path) -Pattern $Pattern
        return $probe
    }

    $info = (Get-Item -LiteralPath $Path).VersionInfo
    foreach ($candidate in @($info.ProductVersion, $info.FileVersion)) {
        $version = Get-VersionFromText -Text ([string]$candidate) -Pattern $Pattern
        if ($version) {
            $probe.Version = $version
            return $probe
        }
    }

    if (-not $Arguments -or $Arguments.Count -eq 0) {
        return $probe
    }

    try {
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $Path
        $startInfo.Arguments = ($Arguments -join " ")
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $process = [System.Diagnostics.Process]::Start($startInfo)
        # 標準入力からプロンプトを読むツールが入力待ちにならないよう、すぐに閉じます。
        $process.StandardInput.Close()
        $probe.StdoutTask = $process.StandardOutput.ReadToEndAsync()
        $probe.StderrTask = $process.StandardError.ReadToEndAsync()
        $probe.Process = $process
    } catch {
        # 実行できない場合は版不明として扱います。
    }
    return $probe
}

# Start-VersionProbe で起動したプロセスの終了を待ち、出力から版を抜き出します (戻り値: 版の文字列。読み取れない場合は "")。
# 期限 (UTC) を過ぎても終了しないプロセスは強制終了します。
function Wait-VersionProbe {
    param(
        [hashtable]$Probe,
        [datetime]$DeadlineUtc
    )

    if ($null -eq $Probe) { return "" }
    $process = $Probe.Process
    if ($null -eq $process) { return [string]$Probe.Version }

    try {
        $remaining = [int][Math]::Max(0, ($DeadlineUtc - [datetime]::UtcNow).TotalMilliseconds)
        if (-not $process.WaitForExit($remaining)) {
            try { $process.Kill(); $null = $process.WaitForExit(1000) } catch { }
            return ""
        }
        $output = $Probe.StdoutTask.Result + "`n" + $Probe.StderrTask.Result
        return (Get-VersionFromText -Text $output -Pattern $Probe.Pattern)
    } catch {
        return ""
    } finally {
        $process.Dispose()
        $Probe.Process = $null
    }
}

# 実行ファイルまたはフォント ファイルから版を読み取ります (戻り値: 版の文字列。読み取れない場合は "")。
# ファイル内の版情報を優先し、無い場合だけ Arguments を付けて実行し、出力から版を抜き出します。
function Get-ExecutableVersion {
    param(
        [string]$Path,
        [string[]]$Arguments = @(),
        [string]$Pattern = "",
        [int]$TimeoutMilliseconds = 3000
    )

    $probe = Start-VersionProbe -Path $Path -Arguments $Arguments -Pattern $Pattern
    return (Wait-VersionProbe -Probe $probe -DeadlineUtc ([datetime]::UtcNow.AddMilliseconds($TimeoutMilliseconds)))
}

# パッケージ定義の VersionArgs と VersionOutputPattern に従って、版の読み取りを開始します。
function Start-PackageVersionProbe {
    param(
        [hashtable]$PackageConfig,
        [string]$Path
    )

    $versionArgs = if ($PackageConfig.ContainsKey("VersionArgs")) { @($PackageConfig.VersionArgs) } else { @() }
    $versionPattern = if ($PackageConfig.ContainsKey("VersionOutputPattern")) { [string]$PackageConfig.VersionOutputPattern } else { "" }
    return (Start-VersionProbe -Path $Path -Arguments $versionArgs -Pattern $versionPattern)
}

# 自己更新するコンポーネントについて、版を読み取る導入済みファイルのパスを返します (対象外の場合は "")。
function Get-SelfUpdatingVersionPath {
    param(
        [string]$InstallDir,
        [hashtable]$PackageConfig
    )

    if (-not ($PackageConfig.ContainsKey("SelfUpdating") -and [bool]$PackageConfig.SelfUpdating) -or
        [string]::IsNullOrWhiteSpace($InstallDir)) {
        return ""
    }

    $rootDir = Get-ComponentRootDirectory -InstallDir $InstallDir -PackageConfig $PackageConfig
    $detectFiles = if ($PackageConfig.ContainsKey("DetectFiles")) { @($PackageConfig.DetectFiles) } else { @() }
    foreach ($file in $detectFiles) {
        $path = Join-Path $rootDir $file
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            return $path
        }
    }
    return ""
}

# インストール済みの版を取得します (戻り値: 版の文字列。不明な場合は "")。
# ExecutableVersion には、自己更新するコンポーネントの実行ファイルから読み取った版を渡します。
# 渡された版が空の場合は、マニフェストの記録値を返します。
function Get-ComponentInstalledVersion {
    param(
        [hashtable]$Manifest,
        [string]$InstallDir,
        [hashtable]$PackageConfig,
        [string]$ExecutableVersion = ""
    )

    $shortName = $PackageConfig.ShortName

    if ([string]$PackageConfig.ExtractStrategy -eq "NpmInstall" -and $PackageConfig.ContainsKey("NpmPackage") -and
        -not [string]::IsNullOrWhiteSpace($InstallDir)) {
        return (Get-NpmGlobalPackageVersion -BinDir $InstallDir -PackageName ([string]$PackageConfig.NpmPackage))
    }

    if ($ExecutableVersion) {
        return $ExecutableVersion
    }

    if ($null -ne $Manifest -and $Manifest.components.ContainsKey($shortName)) {
        $component = $Manifest.components[$shortName]
        if ($component.ContainsKey("version")) {
            return [string]$component.version
        }
    }
    return ""
}

# 導入済みのファイルが、廃止した部品の削除によってなくなるかを判定します。
# 廃止した部品のディレクトリの配下にあるか、廃止した部品だけが記録しているファイルが該当します。
function Test-ComponentFileRetired {
    param(
        [string]$Path,
        [hashtable]$RetiredPaths,
        [hashtable]$OwnPaths = @{}
    )

    if (Test-ComponentPathCovered -Path $Path -PathSet $RetiredPaths -InsideOnly) {
        return $true
    }
    return ((Test-ComponentPathCovered -Path $Path -PathSet $RetiredPaths) -and
        -not (Test-ComponentPathCovered -Path $Path -PathSet $OwnPaths))
}

# 導入の後に、定義の配置が変わったかを判定します (検出用のファイルがない場合に呼び出します)。
# 記録したファイルが残っていて、検出用のファイルが記録に含まれない場合が該当します。
# 利用者が検出用のファイルを消した場合は、そのファイルが記録に含まれるため該当しません。
function Test-ComponentLayoutChanged {
    param(
        [hashtable]$Manifest,
        [string]$InstallDir,
        [hashtable]$PackageConfig
    )

    # 公式の導入先へ導入する部品は、ファイルの一覧を記録しません。
    if (Test-ComponentOfficialRooted -PackageConfig $PackageConfig) {
        return $false
    }

    $files = @($Manifest.components[$PackageConfig.ShortName].files | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $recordedPaths = ConvertTo-ComponentPathSet -Paths $files
    foreach ($file in @($PackageConfig.DetectFiles)) {
        if (Test-ComponentPathCovered -Path $file -PathSet $recordedPaths) {
            return $false
        }
    }

    foreach ($file in $files) {
        if (Test-Path -LiteralPath (Join-Path $InstallDir $file)) {
            return $true
        }
    }
    return $false
}

# コンポーネントの総合状態を判定 (戻り値: Installed / Updateable / NotInstalled / Broken / Legacy)
# RetiredPaths には Get-RetiredComponentPaths の戻り値を渡します。廃止した部品のファイルは、ないものとして判定します。
function Get-ComponentStatus {
    param(
        [hashtable]$Manifest,
        [string]$InstallDir,
        [hashtable]$PackageConfig,
        [string]$PackagesDir = "",
        [hashtable]$RetiredPaths = @{}
    )

    $shortName = $PackageConfig.ShortName
    # 途中で止まった部品は、どのファイルまで処理したかが分からないため、ファイルの有無では判定しません。
    if (Test-ComponentInProgress -Manifest $Manifest -ShortName $shortName) {
        return "Broken"
    }

    $ownPaths = @{}
    if ($RetiredPaths.Count -gt 0 -and $Manifest.components.ContainsKey($shortName)) {
        $ownPaths = ConvertTo-ComponentPathSet -Paths @($Manifest.components[$shortName].files)
    }

    # NpmInstall は、devbin が最後に操作した結果 (マニフェスト) ではなく、npm のグローバル ツリーの実物で判定します。
    # 利用者が npm -g で追加、削除、更新した結果を、マニフェストを変更せずに表示へ反映するためです。
    if ([string]$PackageConfig.ExtractStrategy -eq "NpmInstall" -and $PackageConfig.ContainsKey("NpmPackage") -and
        -not [string]::IsNullOrWhiteSpace($InstallDir)) {
        $installedVersion = Get-NpmGlobalPackageVersion -BinDir $InstallDir -PackageName ([string]$PackageConfig.NpmPackage)
        if ([string]::IsNullOrWhiteSpace($installedVersion)) {
            return "NotInstalled"
        }
        if (Test-ComponentFileRetired -Path "node_modules\$($PackageConfig.NpmPackage)" -RetiredPaths $RetiredPaths -OwnPaths $ownPaths) {
            return "NotInstalled"
        }
        $packageVersion = Resolve-PackageVersion -PackageConfig $PackageConfig -PackagesDir $PackagesDir
        # 版は実物と比べます。改訂番号は実物から分からないため、導入の記録と比べます。
        if (Test-PackageDefinitionNewer -PackageConfig $PackageConfig -PackageVersion $packageVersion `
                -InstalledVersion $installedVersion -ComponentData $Manifest.components[$shortName]) {
            return "Updateable"
        }
        return "Installed"
    }

    $inManifest = Test-ComponentInstalled -Manifest $Manifest -ShortName $shortName

    # DetectFiles が未指定の場合はマニフェストの登録情報のみで判定
    $detectFiles = if ($PackageConfig.ContainsKey("DetectFiles")) { @($PackageConfig.DetectFiles) } else { @() }
    $hasDetectFiles = $detectFiles.Count -gt 0
    $rootDir = Get-ComponentRootDirectory -InstallDir $InstallDir -PackageConfig $PackageConfig
    if ($RetiredPaths.Count -gt 0 -and -not (Test-ComponentOfficialRooted -PackageConfig $PackageConfig)) {
        $detectFiles = @($detectFiles | Where-Object { -not (Test-ComponentFileRetired -Path $_ -RetiredPaths $RetiredPaths -OwnPaths $ownPaths) })
    }

    if ($inManifest) {
        if (-not $hasDetectFiles) {
            if (Test-ComponentUpdateable -Manifest $Manifest -PackageConfig $PackageConfig -PackagesDir $PackagesDir) {
                return "Updateable"
            }
            return "Installed"
        }
        $filesExist = Test-ComponentFiles -InstallDir $rootDir -DetectFiles $detectFiles
        if ($filesExist) {
            if (Test-ComponentUpdateable -Manifest $Manifest -PackageConfig $PackageConfig -PackagesDir $PackagesDir) {
                return "Updateable"
            }
            return "Installed"
        } else {
            if (Test-ComponentLayoutChanged -Manifest $Manifest -InstallDir $InstallDir -PackageConfig $PackageConfig) {
                return "Updateable"
            }
            return "Broken"
        }
    } else {
        # マニフェスト未登録かつファイルが存在する場合はレガシー導入状態と判定
        # レガシー導入は devbin-win の配下 (bin) にだけ適用します。公式の導入先 (HOME 配下や %LOCALAPPDATA%) にあるものは
        # 公式インストーラーなど devbin-win 外部で導入されたものとして NotInstalled を返し、メニューで External として扱います。
        if ($detectFiles.Count -gt 0 -and -not (Test-ComponentOfficialRooted -PackageConfig $PackageConfig)) {
            $filesExist = Test-ComponentFiles -InstallDir $rootDir -DetectFiles $detectFiles
            if ($filesExist) {
                return "Legacy"
            }
        }
        return "NotInstalled"
    }
}

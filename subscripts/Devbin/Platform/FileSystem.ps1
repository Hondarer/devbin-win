# FileSystem.ps1
# 長いパス (MAX_PATH 超過) に対応したファイル操作およびディレクトリツリーの削除

# 長いパスを拡張長パス形式 (\\?\) に変換
function Convert-ToLongPath {
    param([string]$Path)

    if ($Path.StartsWith("\\?\")) {
        return $Path
    }

    if (-not [System.IO.Path]::IsPathRooted($Path)) {
        $Path = (Resolve-Path $Path -ErrorAction SilentlyContinue).Path
        if (-not $Path) {
            return $null
        }
    }

    # UNC パス (\\server\share) は \\?\UNC\server\share の形式に変換
    if ($Path.StartsWith("\\")) {
        return "\\?\UNC\" + $Path.Substring(2)
    }

    return "\\?\$Path"
}

# 長いパスに対応したディレクトリ作成
function New-LongPathDirectory {
    param([string]$Path)

    $longPath = Convert-ToLongPath $Path
    if ($longPath -and !(Test-Path $longPath)) {
        try {
            New-Item -ItemType Directory -Path $longPath -Force | Out-Null
            return $true
        } catch {
            Write-Host "  Warning: Failed to create directory: $Path"
            Write-Host "  Error: $($_.Exception.Message)"
            return $false
        }
    }
    return $true
}

# ファイルの操作を行い、共有違反になった場合は、少し待って繰り返します。
# 登録を外した直後のフォントなどは、使っていたプロセスが手放すまで、短い間だけ共有違反になるためです。
function Invoke-FileOperationWithRetry {
    param([scriptblock]$Operation)

    for ($attempt = 1; $true; $attempt++) {
        try {
            & $Operation
            return
        } catch {
            if ($attempt -ge 5 -or -not (Test-SharingViolation -Exception $_.Exception)) { throw }
            Start-Sleep -Milliseconds 50
        }
    }
}

# ファイルを 1 つ写します。写す先に同じ名前のファイルがあれば、上書きします。
function Copy-FileWithRetry {
    param(
        [string]$SourcePath,
        [string]$DestinationPath
    )

    Invoke-FileOperationWithRetry -Operation { Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force -ErrorAction Stop }
}

# 長いパスに対応したファイルコピー
function Copy-LongPathFile {
    param(
        [string]$SourcePath,
        [string]$DestinationPath
    )

    $longSourcePath = Convert-ToLongPath $SourcePath
    $longDestinationPath = Convert-ToLongPath $DestinationPath

    if ($longSourcePath -and $longDestinationPath) {
        try {
            Copy-FileWithRetry -SourcePath $longSourcePath -DestinationPath $longDestinationPath
            return $true
        } catch {
            Write-Host "  Warning: Failed to copy file: $(Split-Path $SourcePath -Leaf)"
            Write-Host "  Error: $($_.Exception.Message)"
            return $false
        }
    }
    return $false
}

# 例外が共有違反によるものかを調べます。-IncludeAccessDenied を指定すると、アクセス拒否も含めます。
# 例外の文は表示の言語によって変わるため、例外の種類と HRESULT で判定します。PowerShell は .NET のメソッドの例外を包むため、内側の例外までたどります。
# Directory.Delete は、アクセス拒否を UnauthorizedAccessException ではなく、理由を区別できない HRESULT (COR_E_IO) の IOException で返すため、これもアクセス拒否とします。
# see: https://learn.microsoft.com/en-us/windows/win32/debug/system-error-codes--0-499-
# see: https://github.com/microsoft/referencesource/blob/main/mscorlib/system/io/directory.cs (DeleteHelper)
function Test-SharingViolation {
    param(
        [System.Exception]$Exception,
        [switch]$IncludeAccessDenied
    )

    while ($Exception) {
        $isIOException = $Exception -is [System.IO.IOException]
        if ($isIOException -and ($Exception.HResult -band 0xFFFF) -eq 32) { return $true }
        if ($IncludeAccessDenied -and
            ($Exception -is [System.UnauthorizedAccessException] -or ($isIOException -and $Exception.HResult -eq 0x80131620))) {
            return $true
        }
        $Exception = $Exception.InnerException
    }
    return $false
}

# 拡張長パス形式 (\\?\) を、画面に表示する形に戻します。戻すと MAX_PATH を超えるパスは、そのまま返します。
function ConvertFrom-LongPath {
    param([string]$Path)

    $displayPath = if ($Path.StartsWith("\\?\UNC\")) { "\\" + $Path.Substring(8) } elseif ($Path.StartsWith("\\?\")) { $Path.Substring(4) } else { $Path }
    if ($displayPath.Length -ge 248) { return $Path }
    return $displayPath
}

# ディレクトリと、その配下にあるすべてのファイル、ディレクトリ、リンクを返します。ディレクトリは必ず、その中身より前に並びます。
# シンボリック リンクとジャンクションは、リンクだけを返し、先には入りません。$Path 自体がリンクの場合も同じです。
# 列挙できないディレクトリがあれば、その場所を示す例外を発生させます。元の例外は、内側の例外に入ります。
# MAX_PATH を超えるパスを扱えるよう、拡張長パス形式と .NET の API で処理します。
function Get-DirectoryTreeEntries {
    param([string]$Path)

    # 末尾に区切り文字があると、リンクではなく、リンクの先の属性が返ります。
    $rootPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path).TrimEnd('\', '/')
    $longPath = Convert-ToLongPath $rootPath
    if ([System.IO.Directory]::Exists($longPath)) { $rootPath = $longPath }

    $entries = New-Object 'System.Collections.Generic.List[System.IO.FileSystemInfo]'
    $entries.Add((New-Object System.IO.DirectoryInfo($rootPath)))
    for ($i = 0; $i -lt $entries.Count; $i++) {
        $entry = $entries[$i]
        if ($entry -isnot [System.IO.DirectoryInfo] -or ($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        try {
            foreach ($child in $entry.GetFileSystemInfos()) { $entries.Add($child) }
        } catch {
            $cause = $_.Exception.GetBaseException()
            throw (New-Object System.InvalidOperationException("$(ConvertFrom-LongPath $entry.FullName) ($($cause.Message))", $cause))
        }
    }
    return , $entries
}

# ディレクトリの配下にあるファイルの絶対パスを返します (拡張長パス形式にはしません)。MAX_PATH を超えるパスも含みます。
# 配下の外にあるファイルを対象にしないよう、シンボリック リンクとジャンクションの先はたどりません。
# 列挙できないディレクトリがあれば、その場所を示す例外を発生させます。
function Get-DirectoryFilePaths {
    param([string]$Path)

    $rootPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path).TrimEnd('\', '/')
    $entries = Get-DirectoryTreeEntries -Path $rootPath
    $prefixLength = $entries[0].FullName.Length
    foreach ($entry in $entries) {
        if ($entry -isnot [System.IO.DirectoryInfo]) { $rootPath + $entry.FullName.Substring($prefixLength) }
    }
}

# 存在するファイルまたはディレクトリのパスを、.NET の API で扱える形で返します。なければ $null を返します。
# MAX_PATH (ディレクトリは 248 文字) を超えていて、そのままでは見つからないものは、拡張長パス形式で返します。
function Resolve-ExistingPath {
    param([string]$Path)

    # 多数のファイルを調べるため、時間のかかる Test-Path より先に .NET の API で確かめます。Test-Path は、先のないリンクなどのために使います。
    if ([System.IO.Path]::IsPathRooted($Path) -and [System.IO.File]::Exists($Path)) { return $Path }
    if (Test-Path -LiteralPath $Path) { return $Path }
    if ($Path.Length -lt 248) { return $null }
    $longPath = Convert-ToLongPath $Path
    if ($longPath -and ([System.IO.File]::Exists($longPath) -or [System.IO.Directory]::Exists($longPath))) { return $longPath }
    return $null
}

# シンボリック リンクまたはジャンクションかを調べます。リンクの先がなくても調べられます。
# クラウドの同期などが使う、リンクではない再解析ポイントは含めません。種類を調べられないものは、リンクとします。
function Test-FileSystemLink {
    param([string]$Path)

    $literalPath = if ($Path.Length -ge 248) { Convert-ToLongPath $Path } else { $Path }
    $attributes = ([System.IO.FileInfo]$literalPath).Attributes
    if ([int]$attributes -eq -1 -or ($attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) { return $false }
    $item = Get-Item -LiteralPath $literalPath -Force -ErrorAction SilentlyContinue
    return (-not $item -or @("Junction", "SymbolicLink") -contains [string]$item.LinkType)
}

# $RootPath より下で、$Paths のどれかの途中にあるリンクの絶対パスを、重複なく返します。1 つのパスの途中に複数ある場合は、最も上のものを返します。
# $RootPath 自体とその上、および $RootPath の外のパスは調べません。-IncludeSelf を指定すると、$Paths 自体がリンクの場合も含めます。
# 続けて呼び出す場合に同じ $Cache を渡すと、調べ終えたディレクトリを調べ直しません。
function Get-PathLinks {
    param(
        [string]$RootPath,
        [string[]]$Paths,
        [switch]$IncludeSelf,
        [hashtable]$Cache = @{}
    )

    $separators = [char[]]@('\', '/')
    $prefix = $RootPath.TrimEnd($separators)
    $links = @{}
    $pending = New-Object 'System.Collections.Generic.List[string]'
    foreach ($path in $Paths) {
        $current = $path.TrimEnd($separators)
        if ($current.Length -le $prefix.Length -or $separators -notcontains $current[$prefix.Length] -or
            -not $current.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        if (-not $IncludeSelf) { $current = $current.Substring(0, $current.LastIndexOfAny($separators)) }

        # 調べ終えたディレクトリまで上へたどり、上から順に調べます。存在しないディレクトリ ($Cache の値は $null) より下は調べません。
        $link = ""
        $pending.Clear()
        while ($current.Length -gt $prefix.Length) {
            if ($Cache.ContainsKey($current)) {
                $link = $Cache[$current]
                break
            }
            $pending.Add($current)
            $current = $current.Substring(0, $current.LastIndexOfAny($separators))
        }
        for ($i = $pending.Count - 1; $i -ge 0; $i--) {
            if ($link -eq "") {
                $literalPath = if ($pending[$i].Length -ge 248) { Convert-ToLongPath $pending[$i] } else { $pending[$i] }
                $attributes = ([System.IO.FileInfo]$literalPath).Attributes
                if ([int]$attributes -eq -1) {
                    $link = $null
                } elseif (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0 -and (Test-FileSystemLink -Path $pending[$i])) {
                    $link = $pending[$i]
                }
            }
            $Cache[$pending[$i]] = $link
        }
        if ($link -and -not $links.ContainsKey($link)) {
            $links[$link] = $true
            $link
        }
    }
}

# ディレクトリの配下にあるすべてのリンクの絶対パスを返します。リンクの先には入りません。$Path 自体がリンクの場合は、その中を調べます。
# 中を調べられないディレクトリは飛ばします。
function Get-DirectoryLinks {
    param([string]$Path)

    $longPath = Convert-ToLongPath $Path
    $directories = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $directories.Push([System.IO.DirectoryInfo]$(if ([System.IO.Directory]::Exists($longPath)) { $longPath } else { $Path }))
    while ($directories.Count -gt 0) {
        try { $children = $directories.Pop().GetFileSystemInfos() } catch { continue }
        foreach ($child in $children) {
            if (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                $childPath = ConvertFrom-LongPath $child.FullName
                if (Test-FileSystemLink -Path $childPath) {
                    $childPath
                    continue
                }
            }
            if ($child -is [System.IO.DirectoryInfo]) { $directories.Push($child) }
        }
    }
}

# 画面に示す、リンクの場所 ($RootPath からの相対パス) と先を返します。戻り値: Item / Target
function Get-LinkDescription {
    param(
        [string]$RootPath,
        [string]$Path
    )

    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    $target = if ($item) { [string]@($item.Target)[0] } else { "" }
    return [PSCustomObject]@{
        Item   = $Path.Substring($RootPath.TrimEnd('\', '/').Length).TrimStart('\', '/')
        Target = $(if ($target) { $target } else { "不明" })
    }
}

# ファイルを 1 つ削除します。読み取り専用の属性は、呼び出し元で外しておきます。
function Remove-FileWithRetry {
    param([string]$Path)

    Invoke-FileOperationWithRetry -Operation { [System.IO.File]::Delete($Path) }
}

# ディレクトリツリーを削除します。戻り値: Success / ErrorMessage / InUseOrAccessDenied (使用中またはアクセス拒否による失敗か)
# シンボリック リンクとジャンクションは、リンクだけを取り除き、先の中身を残します。$Path 自体がリンクの場合も同じです。
# 配下をすべて列挙してから (Get-DirectoryTreeEntries)、下から 1 つずつ、再帰なしで削除します。
# 列挙できないディレクトリがあれば何も削除しません。削除できないものがあれば、その時点で止めます。
# -OnlyIfEmpty を指定すると、ファイルまたはリンクが 1 つでも残っている場合に、何も削除せずに失敗を返します。
# robocopy /MIR は、/XJ を付けてもリンクの先のファイルを削除するため、使いません。
# see: https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-removedirectoryw (リンクの場合はリンクだけを取り除く)
function Remove-DirectoryTree {
    param(
        [string]$Path,
        [switch]$OnlyIfEmpty
    )

    $readOnly = [System.IO.FileAttributes]::ReadOnly
    $reparsePoint = [System.IO.FileAttributes]::ReparsePoint

    try {
        $entries = Get-DirectoryTreeEntries -Path $Path
        if ($OnlyIfEmpty) {
            foreach ($entry in $entries) {
                if ($entry -isnot [System.IO.DirectoryInfo] -or ($entry.Attributes -band $reparsePoint) -ne 0) {
                    return [PSCustomObject]@{ Success = $false; ErrorMessage = "ファイルまたはリンクが残っています: $(ConvertFrom-LongPath $entry.FullName)"; InUseOrAccessDenied = $false }
                }
            }
        }

        for ($i = $entries.Count - 1; $i -ge 0; $i--) {
            $entry = $entries[$i]
            # 読み取り専用のものは、属性を外さないと削除できません。リンクの属性は、先のものを変えないよう、変更しません。
            if (($entry.Attributes -band $readOnly) -ne 0 -and ($entry.Attributes -band $reparsePoint) -eq 0) {
                $entry.Attributes = [System.IO.FileAttributes]::Normal
            }
            if ($entry -isnot [System.IO.DirectoryInfo]) {
                Remove-FileWithRetry -Path $entry.FullName
                continue
            }

            # ウイルス対策ソフトなどが開いている間は、削除したファイルが一時的に残り、ディレクトリを削除できないことがあるため、少し待って繰り返します。
            for ($attempt = 1; $true; $attempt++) {
                try {
                    [System.IO.Directory]::Delete($entry.FullName)
                    break
                } catch {
                    if ($attempt -ge 5) { throw }
                    Start-Sleep -Milliseconds 100
                }
            }
        }
        return [PSCustomObject]@{ Success = $true; ErrorMessage = $null; InUseOrAccessDenied = $false }
    } catch {
        return [PSCustomObject]@{
            Success = $false
            ErrorMessage = $_.Exception.GetBaseException().Message
            InUseOrAccessDenied = (Test-SharingViolation -Exception $_.Exception -IncludeAccessDenied)
        }
    }
}

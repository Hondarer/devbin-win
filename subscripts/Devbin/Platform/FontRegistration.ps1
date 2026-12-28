# FontRegistration.ps1
# ユーザーに登録したフォント (HKCU) の一覧と、登録の解除

$script:UserFontRegistryPath = "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"

# フォントのファイルのパスを、比べられる形 (絶対パス) にそろえます。解釈できないパスは、そのまま返します。
function ConvertTo-FullFontPath {
    param([string]$Path)

    $fullPath = [Environment]::ExpandEnvironmentVariables($Path).Trim().Trim('"')
    try {
        if ([System.IO.Path]::IsPathRooted($fullPath)) { $fullPath = [System.IO.Path]::GetFullPath($fullPath) }
    } catch {
        Write-Verbose "Failed to normalize the font path '$fullPath': $($_.Exception.Message)"
    }
    return $fullPath
}

# ユーザーに登録されているフォントの、登録名とファイルのパス (Name / Path) を返します。
function Get-UserFontRegistrations {
    $key = Get-Item -LiteralPath $script:UserFontRegistryPath -ErrorAction SilentlyContinue
    if (-not $key) { return }

    foreach ($name in $key.GetValueNames()) {
        [PSCustomObject]@{ Name = $name; Path = (ConvertTo-FullFontPath -Path ([string]$key.GetValue($name))) }
    }
}

# 指定したファイル、または指定したディレクトリの配下のファイルを指す、フォントの登録を解除します。
# 登録されているフォントのファイルは OS が開いたままにし、登録を解除すると放します。
# 存在しないファイルの登録を残さず、新しいファイルを置けるよう、ファイルを削除または上書きする前に呼び出します。
function Remove-FontRegistrationsPointingToPath {
    param([string[]]$Path)

    $pathSet = ConvertTo-ComponentPathSet -Paths @($Path | Where-Object { $_ } | ForEach-Object { ConvertTo-FullFontPath -Path $_ })
    foreach ($registration in @(Get-UserFontRegistrations)) {
        if (-not (Test-ComponentPathCovered -Path $registration.Path -PathSet $pathSet)) { continue }
        try {
            Remove-ItemProperty -LiteralPath $script:UserFontRegistryPath -Name $registration.Name -ErrorAction Stop
            Write-Host "    Removed font registration: $($registration.Name)"
        } catch {
            Write-Host "    Warning: Failed to remove font registration '$($registration.Name)': $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

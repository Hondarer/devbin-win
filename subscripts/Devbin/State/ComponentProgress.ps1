# ComponentProgress.ps1
# 導入の記録に付ける「作業中」の印 (途中で止まった部品の見分けと、途中のファイルの記録)
#
# 部品のファイル、フォントの登録、環境変数を変える前に、記録へ印 (inProgress) を付けて保存します。
# 導入または削除がすべて終わると、印のない記録へ置き換えるか、記録を消して保存します。
# エラーで中止した場合、ウィンドウを閉じた場合、電源が切れた場合は、印が残ります。
# 印のある部品は、ファイルの有無によらず「壊れている」(Broken) とし、記録にあるファイルを消してから入れ直します。

# 導入の途中の部品 (導入中だけ値があり、ファイルを置く処理が Register-ComponentPlacement で使います)
$script:ComponentPlacement = $null

# 置くファイルの一覧だけを求めている間の、一覧の受け取り先 (Get-ArchivePlacementPaths だけが使います)
$script:ComponentPlacementPreview = $null

# 「作業中」の印がある部品かを調べます。
function Test-ComponentInProgress {
    param(
        [hashtable]$Manifest,
        [string]$ShortName
    )

    return ($Manifest.components.ContainsKey($ShortName) -and [bool]$Manifest.components[$ShortName].inProgress)
}

# 「作業中」の印を付け、導入の記録を保存します。記録がなければ作ります。
# Files には、この部品のものとして消してよいパスを指定します。途中で止まっても、続きから消せるようにするためです。
# 戻り値: 保存できたか。保存できない場合は、$Manifest を呼び出す前の状態に戻します。部品を変えずに中止してください。
function Start-ComponentChange {
    param(
        [string]$ShortName,
        [string]$InstallDir,
        [hashtable]$Manifest,
        [string[]]$Files = @(),
        [string]$ArchiveFile = ""
    )

    $previousData = if ($Manifest.components.ContainsKey($ShortName)) { $Manifest.components[$ShortName].Clone() } else { $null }
    if (-not $previousData) {
        Add-ComponentToManifest -Manifest $Manifest -ShortName $ShortName -ArchiveFile "(in progress)" -Files @() -PathDirs @()
    }
    if ($ArchiveFile) { $Manifest.components[$ShortName].archiveFile = $ArchiveFile }
    $Manifest.components[$ShortName].files = @($Files)
    $Manifest.components[$ShortName].inProgress = $true
    if (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest) { return $true }

    # 変えていない部品を「作業中」としないよう、戻します。
    if ($previousData) { $Manifest.components[$ShortName] = $previousData } else { $Manifest.components.Remove($ShortName) }
    return $false
}

# ファイルを置く前に呼び出し、置く場所を記録します。
# Directory は、部品のファイルを置くディレクトリです。-OwnsDirectory を指定し、ディレクトリがないか空なら、ディレクトリごと、この部品のものとします。
# それ以外で、置くファイルが前もって分からない処理 (pip、インストーラーなど) が置く場合は、-ListExisting を指定します。
# 前からあるファイルを記録し、増えたファイルを、この部品のものとします (Get-ComponentPlacedFiles)。
# 戻り値: 記録を保存できたか。保存できない場合は、ファイルを置かずに中止してください。
function Start-ComponentPlacement {
    param(
        [string]$ShortName,
        [string]$InstallDir,
        [hashtable]$Manifest,
        [string]$Directory = "",
        [switch]$OwnsDirectory,
        [switch]$ListExisting,
        # 呼び出し元へ、画面に示す失敗の理由を返します (FailureMessage)。
        [hashtable]$Outcome = @{}
    )

    $script:ComponentPlacement = @{ ShortName = $ShortName; InstallDir = $InstallDir; Manifest = $Manifest; Outcome = $Outcome }
    if ($Directory) { Assert-ComponentPlacementPaths -Paths @(Join-Path $InstallDir $Directory) }

    $files = @()
    $existingFiles = $null
    if ($Directory) {
        $directoryPath = Join-Path $InstallDir $Directory
        $isEmpty = -not (Test-Path -LiteralPath $directoryPath) -or
            @(Get-ChildItem -LiteralPath $directoryPath -Force -ErrorAction Stop | Select-Object -First 1).Count -eq 0
        if ($OwnsDirectory -and $isEmpty) {
            $files = @($Directory)
        } elseif ($ListExisting) {
            # ほかの部品の記録にあるファイルは、記録から分かるため、ここには加えません。
            $otherFiles = Get-OtherComponentFiles -Manifest $Manifest -ShortName $ShortName
            $existingFiles = @((Get-DirectorySnapshot -InstallDir $directoryPath).Keys | ForEach-Object { Join-Path $Directory $_ } |
                Where-Object { -not $otherFiles.ContainsKey($_) })
        }
    }

    $componentData = $Manifest.components[$ShortName]
    $componentData.files = $files
    # 利用者のファイルなどが入っていて、前の導入の分を取り除けなかったディレクトリは、次の削除で取り除けるよう残します。
    $componentData.emptyDirectories = @($componentData.emptyDirectories | Where-Object { $_ -and (Resolve-ExistingPath -Path (Join-Path $InstallDir $_)) })
    if ($null -ne $existingFiles) {
        $componentData.placementDirectory = $Directory
        $componentData.existingFiles = $existingFiles
    }
    return (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest)
}

# 導入の途中の部品がこれから置くファイル (絶対パス) が、導入先の中のリンクの先にならないことを確かめます。
# リンクの先になる場合は、利用者のファイルを書き換えないよう、何も置かないうちに例外を発生させます。
# 変更を始める前の確認 (Get-ChangePlanLinkedPaths) で、置くファイルをすべて求められるとは限らないため、置く直前にも確かめます。
function Assert-ComponentPlacementPaths {
    param([string[]]$Paths)

    if ($script:ComponentPlacementPreview) {
        $script:ComponentPlacementPreview.Paths = @($Paths)
        throw "Stopped before placing files"
    }

    $placement = $script:ComponentPlacement
    if (-not $placement) { return }
    $link = Get-PathLinks -RootPath $placement.InstallDir -Paths $Paths -IncludeSelf | Select-Object -First 1
    if (-not $link) { return }
    $description = Get-LinkDescription -RootPath $placement.InstallDir -Path $link
    $placement.Outcome.FailureMessage = "ファイルを置く場所がリンクの先になります: $($description.Item) (リンクの先: $($description.Target))。リンクを外してから、もう一度適用してください"
    throw $placement.Outcome.FailureMessage
}

# 導入の途中の部品がこれから置くファイル (絶対パス) を、記録へ加えて保存します。導入先の外のファイルと、すでにあるファイルは加えません。
# EmptyDirectories には、空のまま作るディレクトリを指定します。files のディレクトリは中身ごと削除するため、分けて emptyDirectories へ加えます。
# リンクの先に置くことになる場合は、例外を発生させます (Assert-ComponentPlacementPaths)。
function Register-ComponentPlacement {
    param(
        [string[]]$Paths,
        [string[]]$EmptyDirectories = @()
    )

    Assert-ComponentPlacementPaths -Paths (@($Paths) + @($EmptyDirectories))

    $placement = $script:ComponentPlacement
    if (-not $placement) { return }

    $componentData = $placement.Manifest.components[$placement.ShortName]
    $recorded = ConvertTo-ComponentPathSet -Paths @($componentData.files)
    $prefix = ($placement.InstallDir -replace '/', '\').TrimEnd('\') + '\'
    $getNewPaths = {
        param([string[]]$Candidates)
        foreach ($path in $Candidates) {
            if (-not ($path -replace '/', '\').StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
            $relativePath = $path.Substring($prefix.Length).TrimStart('\', '/')
            if ($relativePath -and -not (Resolve-ExistingPath -Path $path)) { $relativePath }
        }
    }
    $newFiles = @(& $getNewPaths $Paths | Where-Object { -not (Test-ComponentPathCovered -Path $_ -PathSet $recorded) })
    $newDirectories = @(& $getNewPaths $EmptyDirectories)
    if ($newFiles.Count -eq 0 -and $newDirectories.Count -eq 0) { return }

    $componentData.files = @(@($componentData.files) + $newFiles)
    $componentData.emptyDirectories = @(@($componentData.emptyDirectories | Where-Object { $_ }) + $newDirectories)
    if (-not (Write-Manifest -InstallDir $placement.InstallDir -Manifest $placement.Manifest)) {
        throw "Failed to save the installation record before placing files: $($placement.ShortName)"
    }
}

# ファイルを置く処理の終わりに呼び出します。
function Stop-ComponentPlacement {
    $script:ComponentPlacement = $null
}

# 導入の途中の部品が置いたファイルとディレクトリのうち、存在するものを返します。導入の成功の記録、失敗の後片付け、途中で止まった部品の続きのどれも、この範囲を使います。
# 対象は、置く場所の記録 (files) と、placementDirectory の中で増えたファイルだけです。
# 導入の間に、利用者やほかのプログラムがほかの場所へ置いたファイルを、この部品のものとしないためです。
# 調べられないディレクトリがあれば、その場所を示す例外を発生させます。
function Get-ComponentPlacedFiles {
    param(
        [string]$ShortName,
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    $componentData = $Manifest.components[$ShortName]
    $files = @($componentData.files | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $addedFiles = @()
    if ($componentData.placementDirectory) {
        $directory = $componentData.placementDirectory
        $directoryKey = ConvertTo-ComponentPathKey -Path $directory
        $knownSet = ConvertTo-ComponentPathSet -Paths (@($componentData.existingFiles) + $files +
            @((Get-OtherComponentFiles -Manifest $Manifest -ShortName $ShortName).Keys | Where-Object { (ConvertTo-ComponentPathKey -Path $_) -ne $directoryKey }))
        $addedFiles = @((Get-DirectorySnapshot -InstallDir (Join-Path $InstallDir $directory)).Keys | ForEach-Object { Join-Path $directory $_ } |
            Where-Object { -not (Test-ComponentPathCovered -Path $_ -PathSet $knownSet) })
    }
    return @($files | Where-Object { Resolve-ExistingPath -Path (Join-Path $InstallDir $_) }) + $addedFiles
}

# 前もって分からないファイルを置く途中で止まった部品について、途中のファイルの範囲を確定し、記録を保存します。
# 後から置かれたほかのファイルを、この部品のものとしないよう、導入の記録を読み込んだ直後に 1 度だけ求めます。
# 確定できない場合は、理由を画面に示し、記録をそのまま残します。Get-ChangePlanFilesInUse が、その部品の変更を始めないようにします。
# 戻り値: 確定できたか。対象の部品がなければ、何も保存せずに $true を返します。
function Resolve-InterruptedComponentFiles {
    param(
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    $previousData = @{}
    $succeeded = $true
    foreach ($shortName in @($Manifest.components.Keys | Where-Object { $Manifest.components[$_].placementDirectory })) {
        try {
            $files = @(Get-ComponentPlacedFiles -ShortName $shortName -InstallDir $InstallDir -Manifest $Manifest)
        } catch {
            Write-Host "Error: フォルダーの中を調べられません: $($_.Exception.Message)" -ForegroundColor Red
            $succeeded = $false
            continue
        }
        $previousData[$shortName] = $Manifest.components[$shortName]
        $componentData = $previousData[$shortName].Clone()
        $componentData.files = $files
        $componentData.Remove("placementDirectory")
        $componentData.Remove("existingFiles")
        $Manifest.components[$shortName] = $componentData
    }

    if ($previousData.Count -gt 0 -and -not (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest)) {
        foreach ($shortName in $previousData.Keys) { $Manifest.components[$shortName] = $previousData[$shortName] }
        $succeeded = $false
    }
    if (-not $succeeded) {
        Write-Host "前に途中で止まった部品のファイルを確かめられませんでした。原因を取り除いてから、Manage-Bin.cmd を開き直してください。それまで、その部品は変更できません。" -ForegroundColor Yellow
    }
    return $succeeded
}

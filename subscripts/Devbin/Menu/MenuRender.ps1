# MenuRender.ps1
# コンポーネントマネージャー TUI 画面の描画処理

# ヘッダー行数 (行 0〜4: 空行、タイトル、空行、ヘッダー項目行、区切り線)
$script:HEADER_ROWS = 5
# フッター行数 (スクロール情報、凡例、空行、キーバインドおよび選択件数)
$script:FOOTER_ROWS = 4

# コンポーネントの状態に対応する表示文字列および前景色を取得します。
function Get-StatusDisplay {
    param([string]$Status)
    switch ($Status) {
        "Installed"    { return @{ Label = "Installed";     Color = [ConsoleColor]::White } }
        "Updateable"   { return @{ Label = "Updateable";    Color = [ConsoleColor]::Cyan } }
        "Broken"       { return @{ Label = "Broken";        Color = [ConsoleColor]::Yellow } }
        "Legacy"       { return @{ Label = "Legacy";        Color = [ConsoleColor]::White } }
        default        { return @{ Label = "Not Installed"; Color = [ConsoleColor]::White } }
    }
}

function Get-DisabledStatusDisplay {
    param([string]$Reason)

    if ($Reason -eq "Unavailable") {
        return @{ Label = "Unavailable"; Color = [ConsoleColor]::DarkGray }
    }

    return @{ Label = "External"; Color = [ConsoleColor]::DarkGray }
}

# 日本語を含む文字列を画面セル幅で切り詰め、残りの幅を Fill で埋めます。折り返しを防ぐために使います。
function Get-MenuCellText {
    param([string]$Text, [int]$Width, [string]$Fill = " ")

    if ($Width -le 0) { return "" }
    $line = ""
    $cells = 0
    foreach ($character in $Text.ToCharArray()) {
        $characterWidth = if ($character -match '[\u1100-\u115F\u2E80-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE10-\uFE19\uFE30-\uFE6F\uFF01-\uFF60\uFFE0-\uFFE6]') { 2 } else { 1 }
        if ($cells + $characterWidth -gt $Width) { break }
        $line += $character
        $cells += $characterWidth
    }
    return $line + ($Fill * ($Width - $cells))
}

# 体系の区切りの文字列を、画面セル幅に合わせて生成します。
function Get-MenuHeadingText {
    param([string]$Name, [int]$Width)

    return (Get-MenuCellText -Text " --- $Name " -Width $Width -Fill "-")
}

# 一覧に表示していない部品の変更を知らせる文字列を返します (変更がない場合は "")。
# 表示しない部品だけに変更がある場合、一覧の状態はすべて Installed になり、変更に気付けないためです。
function Get-UnlistedChangeNotice {
    param([hashtable]$State)

    $count = Get-UnlistedComponentChangeCount `
        -Packages $State.Packages `
        -Items @(Get-MenuItemList -State $State) `
        -Checked $State.Checked `
        -Reinstall $State.Reinstall `
        -Statuses $State.Statuses `
        -Manifest $State.Manifest `
        -InstallDir $State.InstallDir `
        -PackagesDir $State.PackagesDir
    if ($count -eq 0) { return "" }
    return " 表示していない部品に $count 件の変更があります。Enter で確認できます。"
}

# コンポーネント行または体系の区切りを 1 行描画します。
function Render-MenuLine {
    param(
        [int]$Row,
        [int]$Number,
        [hashtable]$Item,
        [bool]$IsChecked,
        [bool]$IsReinstall,
        [bool]$IsDisabled,
        [string]$DisableReason = "",
        [string]$Status,
        [string]$Version = "",
        [bool]$IsCursor,
        [array]$Packages
    )

    [Console]::SetCursorPosition(0, $Row)

    if ($Item.IsHeading) {
        $width = [Math]::Max(1, [Console]::WindowWidth - 1)
        $line = Get-MenuHeadingText -Name $Item.Name -Width $width
        [Console]::ForegroundColor = [ConsoleColor]::Cyan
        [Console]::BackgroundColor = [ConsoleColor]::Black
        [Console]::Write($line)
        [Console]::ResetColor()
        return
    }

    $prefix    = if ($IsCursor) { ">" } else { " " }
    $isLocked  = Test-MenuItemLocked -IsDisabled $IsDisabled -DisableReason $DisableReason -Status $Status
    $checkbox  = if ($isLocked -and -not $IsChecked) { "[-]" } elseif ($IsReinstall) { "[R]" } elseif ($IsChecked) { "[X]" } else { "[ ]" }
    $statusDisp = Get-StatusDisplay -Status $Status
    if ($IsDisabled -and $Status -eq "NotInstalled") {
        $statusDisp = Get-DisabledStatusDisplay -Reason $DisableReason
    }
    $depDisplay = Get-DependencyDisplay -PackageConfig $Item -Packages $Packages

    $componentField = "$checkbox $($Item.Name)"
    $line = "$prefix{0,3}  {1,-36} {2,-22} {3,-15} {4}" -f $Number, $componentField, $Version, $statusDisp.Label, $depDisplay

    $width = [Console]::WindowWidth - 1
    if ($line.Length -lt $width) {
        $line = $line.PadRight($width)
    } elseif ($line.Length -gt $width) {
        $line = $line.Substring(0, $width)
    }

    if ($IsCursor) {
        [Console]::ForegroundColor = [ConsoleColor]::White
        [Console]::BackgroundColor = [ConsoleColor]::DarkBlue
    } elseif ($isLocked -and -not $IsChecked) {
        [Console]::ForegroundColor = [ConsoleColor]::DarkGray
        [Console]::BackgroundColor = [ConsoleColor]::Black
    } else {
        [Console]::ForegroundColor = $statusDisp.Color
        [Console]::BackgroundColor = [ConsoleColor]::Black
    }
    [Console]::Write($line)
    [Console]::ResetColor()
}

# フッター領域 (凡例および操作ガイド) を描画します。
function Render-Footer {
    param([hashtable]$State)

    # footerStart = ヘッダー + ビューポート + スクロール情報行
    $footerStart = $script:HEADER_ROWS + $State.ViewportSize + 1
    $width = [Console]::WindowWidth - 1

    # 凡例
    [Console]::SetCursorPosition(0, $footerStart)
    [Console]::Write((" [X] Selected Installed  [R] Reinstall / Update  [ ] Not Selected  [-] External / Unavailable").PadRight($width))

    # 表示していない部品の変更の案内 (変更がなければ空行)
    [Console]::SetCursorPosition(0, $footerStart + 1)
    [Console]::Write((Get-MenuCellText -Text (Get-UnlistedChangeNotice -State $State) -Width $width))

    # キーバインド + 選択数
    [Console]::SetCursorPosition(0, $footerStart + 2)
    $checkedCount = ($State.Checked.Values | Where-Object { $_ }).Count
    [Console]::Write((" ↑↓/Wheel/Click:移動 | Space/同じ行Click:切替 | A:全選択 N:全解除 Enter:適用 U:削除 Q:終了 | 選択: $checkedCount / $(@(Get-MenuItemList -State $State).Count)").PadRight($width))

    [Console]::ResetColor()
}

# メニュー画面全体を描画します (フルリドロー)。
function Render-Menu {
    param([hashtable]$State)

    # 描画前に前景色・背景色をリセットし、画面をクリアします。
    [Console]::ResetColor()
    [Console]::Clear()
    [Console]::CursorVisible = $false
    $width = [Console]::WindowWidth - 1

    # 行 0: 空行
    [Console]::SetCursorPosition(0, 0)
    [Console]::Write(" ".PadRight($width))

    # 行 1: タイトル
    [Console]::SetCursorPosition(0, 1)
    $title = "=== devbin-win コンポーネント マネージャー ==="
    if ($State.ContainsKey("OfflineMode") -and $State.OfflineMode) {
        $title = "=== devbin-win コンポーネント マネージャー  [オフライン] ==="
    }
    [Console]::Write($title.PadRight($width))

    # 行 2: 空行
    [Console]::SetCursorPosition(0, 2)
    [Console]::Write(" ".PadRight($width))

    # 行 3: ヘッダー行
    [Console]::SetCursorPosition(0, 3)
    [Console]::Write(("  {0,3}  {1,-36} {2,-22} {3,-15} {4}" -f "#", "コンポーネント", "版", "状態", "依存").PadRight($width))

    # 行 4: 区切り線
    [Console]::SetCursorPosition(0, 4)
    [Console]::Write((" " + "-" * ($width - 1)).PadRight($width))
    [Console]::ResetColor()

    # ビューポートサイズを算出します (コンソールウィンドウのリサイズにも対応)。
    # WindowHeight の最終行への書き込みによる不要なバッファースクロールを防ぐため、1 行の余白を確保します。
    $items = @(Get-MenuRowList -State $State)
    $itemCount = $items.Count
    $maxViewport = [Console]::WindowHeight - 1 - $script:HEADER_ROWS - $script:FOOTER_ROWS
    $State.ViewportSize = [Math]::Min($itemCount, [Math]::Max(1, $maxViewport))
    Update-Viewport -State $State

    # ビューポート内のコンポーネントと区切りを描画します。
    $viewEnd = [Math]::Min($itemCount, $State.ViewportTop + $State.ViewportSize)
    for ($i = $State.ViewportTop; $i -lt $viewEnd; $i++) {
        $item = $items[$i]
        if ($null -eq $item) {
            continue
        }
        Render-MenuLine `
            -Row ($script:HEADER_ROWS + $i - $State.ViewportTop) `
            -Number (Get-MenuRowNumber -Rows $items -Index $i) `
            -Item $item `
            -IsChecked (Get-MenuFlag -Map $State.Checked -ItemOrName $item) `
            -IsReinstall (Get-MenuFlag -Map $State.Reinstall -ItemOrName $item) `
            -IsDisabled (Get-MenuFlag -Map $State.Disabled -ItemOrName $item) `
            -DisableReason (Get-MenuDisableReason -State $State -ItemOrName $item) `
            -Status (Get-MenuFlag -Map $State.Statuses -ItemOrName $item -Default "NotInstalled") `
            -Version ([string](Get-MenuFlag -Map $State.Versions -ItemOrName $item -Default "")) `
            -IsCursor ($i -eq $State.CursorIndex) `
            -Packages $State.Packages
    }

    # スクロール情報行 (ビューポート直下) を描画します。
    $scrollRow = $script:HEADER_ROWS + $State.ViewportSize
    [Console]::SetCursorPosition(0, $scrollRow)
    $aboveCount = $State.ViewportTop
    $belowCount = $itemCount - $viewEnd
    if ($aboveCount -gt 0 -or $belowCount -gt 0) {
        $parts = @()
        if ($aboveCount -gt 0) { $parts += "^ $aboveCount" }
        if ($belowCount -gt 0) { $parts += "v $belowCount" }
        $indicator = " " + ($parts -join " | ") + " "
        [Console]::ForegroundColor = [ConsoleColor]::DarkGray
        [Console]::Write((" ".PadRight($width - $indicator.Length) + $indicator))
        [Console]::ResetColor()
    } else {
        [Console]::Write(" ".PadRight($width))
    }

    Render-Footer -State $State

    # カーソル位置をフッター最終行の末尾に退避します (CursorVisible = $false のため非表示)。
    $lastRow = $script:HEADER_ROWS + $State.ViewportSize + $script:FOOTER_ROWS - 1
    [Console]::SetCursorPosition(0, $lastRow)

    $State.NeedRedraw = $false
}

# MenuActions.ps1
# 選択内容の適用処理および操作計画・実行結果の表示

# 選択状態の適用処理: 差分計算、確認、および実行を行います。
function Apply-CheckedState {
    param(
        [hashtable]$State,
        [hashtable]$InputModeState
    )

    # 操作計画の作成は Install モジュール側で実施し、UI 側では表示および確認のみを行います。
    $plan = New-ComponentChangePlan `
        -Packages $State.Packages `
        -Items $State.Items `
        -Checked $State.Checked `
        -Reinstall $State.Reinstall `
        -Statuses $State.Statuses `
        -Manifest $State.Manifest `
        -InstallDir $State.InstallDir `
        -PackagesDir $State.PackagesDir `
        -DisableReasons $State.DisableReasons

    if (-not $plan.Success) {
        [Console]::Clear()
        [Console]::CursorVisible = $true
        Write-Host ""
        Write-Host " 依存関係エラー: 計画を作成できません" -ForegroundColor Red
        Write-Host ""
        foreach ($message in $plan.Errors) {
            Write-Host "   $message" -ForegroundColor Yellow
        }
        Write-Host ""
        Write-Host " 依存先を確認してから再度 Enter キーを押してください。" -ForegroundColor DarkGray
        Write-Host " 任意のキーを押すとメニューに戻ります..." -ForegroundColor DarkGray
        [Console]::ReadKey($true) | Out-Null
        Resume-MenuConsole -State $State -InputModeState $InputModeState
        return
    }

    if ($plan.IsEmpty) {
        [Console]::Clear()
        [Console]::CursorVisible = $true
        Write-Host ""
        Write-Host " 変更はありません。" -ForegroundColor Green
        Start-Sleep -Seconds 1
        Resume-MenuConsole -State $State -InputModeState $InputModeState
        return
    }

    # TUI 描画を一時停止し、標準スクロール表示へ切り替えます。
    Restore-ConsoleInputMode -InputModeState $InputModeState
    [Console]::Clear()
    [Console]::CursorVisible = $true

    Show-ChangePlan -Plan $plan

    if (-not (Confirm-ChangePlan)) {
        Write-Host ""
        Write-Host "キャンセルしました"
        Start-Sleep -Milliseconds 500
        Resume-MenuConsole -State $State -InputModeState $InputModeState
        return
    }

    Write-Host ""

    # 処理適用中はシステムのサスペンドおよびスクリーンセーバーを抑止します。
    Start-BusySignal
    $outcome = $null
    try {
        $outcome = Invoke-ComponentChangePlan `
            -Plan $plan `
            -Packages $State.Packages `
            -InstallDir $State.InstallDir `
            -ScriptDir $State.ScriptDir `
            -Manifest $State.Manifest

        Sync-EnvironmentVariables -VariableNames @("PATH", "BROWSER_PATH", "PUPPETEER_EXECUTABLE_PATH") -Silent | Out-Null

        Show-ChangeOutcome -Outcome $outcome
    } finally {
        Stop-BusySignal
        # エラー発生時にもコンポーネント状態表示の更新およびコンソール状態の復元を確実に実行します。
        Update-MenuStatuses -State $State -Plan $plan -Outcome $outcome
    }

    Write-Host ""
    Write-Host " 任意のキーを押すとメニューに戻ります..."
    [Console]::ReadKey($true) | Out-Null

    Resume-MenuConsole -State $State -InputModeState $InputModeState
}

# 適用予定の操作計画を表示します。
function Show-ChangePlan {
    param([PSCustomObject]$Plan)

    Write-Host ""
    Write-Host "=== 適用内容の確認 ==="
    Write-Host ""

    $retireEntries = @($Plan.Retire | Where-Object { $_ })
    if ($retireEntries.Count -gt 0) {
        Write-Host " 廃止した部品の削除:"
        foreach ($entry in $retireEntries) {
            Write-Host "   - $($entry.Name)"
        }
        Write-Host ""
    }

    if ($Plan.Install.Count -gt 0) {
        Write-Host " インストール:"
        foreach ($entry in $Plan.Install) {
            Write-Host "   + $($entry.Name)"
        }
        Write-Host ""
    }

    if ($Plan.Reinstall.Count -gt 0) {
        Write-Host " 再インストール/アップデート:"
        foreach ($entry in $Plan.Reinstall) {
            Write-Host "   ~ $($entry.Name)"
        }
        Write-Host ""
    }

    if ($Plan.Uninstall.Count -gt 0) {
        Write-Host " アンインストール:"
        foreach ($entry in $Plan.Uninstall) {
            Write-Host "   - $($entry.Name)"
        }
        Write-Host ""
    }

    $forgetEntries = @($Plan.Forget | Where-Object { $_ })
    if ($forgetEntries.Count -gt 0) {
        Write-Host " 登録の解除 (ファイルは変更しません):"
        foreach ($entry in $forgetEntries) {
            Write-Host "   x $($entry.Name)"
        }
        Write-Host ""
    }
}

# ユーザーへ操作計画の適用続行を確認します。
function Confirm-ChangePlan {
    return Read-ConfirmationKey -Prompt " 続行しますか? [Y/n/Esc] " -DefaultYes
}

# 操作計画の実行結果を表示します。
function Show-ChangeOutcome {
    param([PSCustomObject]$Outcome)

    Write-Host ""
    Write-Host "=== 適用結果 ==="
    Write-Host ""

    if ($Outcome.NotStarted) {
        $uncheckedItems = @($Outcome.FilesInUse | Where-Object { $_ -and $_.Unchecked })
        $items = @($Outcome.FilesInUse | Where-Object { $_ -and -not $_.Unchecked })
        if (@($Outcome.MissingSources).Count -gt 0) {
            Write-Host " 変更を始めませんでした。次の配布物を用意できません。" -ForegroundColor Red
            $items = @($Outcome.MissingSources)
        } elseif ($items.Count -gt 0) {
            Write-Host " 変更を始めませんでした。次のファイルが使用中です。このフォルダーのツールを終了してから、もう一度適用してください。" -ForegroundColor Red
        }
        foreach ($item in $items) {
            Write-Host "   $($item.Name): $($item.Item)" -ForegroundColor Yellow
            $keepNames = @($item.KeepNames | Where-Object { $_ })
            if ($keepNames.Count -gt 0) {
                if ($item.StillRequired) {
                    Write-Host "     この配布物を使う部品: $($keepNames -join '、') ([X] にしても、この配布物は必要です)" -ForegroundColor Yellow
                } else {
                    Write-Host "     この配布物を必要とする部品: $($keepNames -join '、')" -ForegroundColor Yellow
                }
            }
            if ($item.ReplacesRetired) {
                Write-Host "     廃止した部品のファイルと置き換えるため、この配布物なしでは適用できません。" -ForegroundColor Yellow
            }
        }
        $linkedItems = @($Outcome.LinkedPaths | Where-Object { $_ })
        if ($linkedItems.Count -gt 0) {
            Write-Host " 変更を始めませんでした。部品のファイルの場所が、次のリンクの先になります。リンクを外してから、もう一度適用してください。" -ForegroundColor Red
            foreach ($item in $linkedItems) { Write-Host "   $($item.Name): $($item.Item) (リンクの先: $($item.Target))" -ForegroundColor Yellow }
        }
        if ($uncheckedItems.Count -gt 0) {
            Write-Host " 変更を始めませんでした。次のフォルダーの中を調べられません。アクセス権などの原因を取り除いてから、Manage-Bin.cmd を開き直してください。" -ForegroundColor Red
            foreach ($item in $uncheckedItems) { Write-Host "   $($item.Name): $($item.Item)" -ForegroundColor Yellow }
        }
        if (@($Outcome.MissingSources).Count -gt 0) {
            Write-Host ""
            Write-Host " $(if (-not $Outcome.Offline) { "ネットワークの接続を確かめるか、" })配布物を packages に置くか、次のように選択を変えてから、もう一度適用してください。"
            Write-Host "   導入済みの部品を今の版のまま残す: Space キーで [X] (今のまま) にします。"
            Write-Host "     「この配布物を必要とする部品」がある場合は、その部品をすべて [X] にします。"
            Write-Host "   新しく導入する部品をやめる: Space キーで [ ] (選択なし) にします。"
        }
        return
    }

    foreach ($result in $Outcome.Results) {
        $color = switch ($result.Status) {
            "Failed"  { "Red" }
            "Skipped" { "Yellow" }
            "Aborted" { "Red" }
            default   { "Green" }
        }
        $text = "   $($result.Status): $($result.ShortName)"
        if (-not [string]::IsNullOrWhiteSpace($result.Message)) {
            $text += " - $($result.Message)"
        }
        Write-Host $text -ForegroundColor $color

        foreach ($warning in $result.Warnings) {
            Write-Host "     警告: $warning" -ForegroundColor Yellow
        }
    }

    Write-Host ""
    if ($Outcome.Aborted) {
        Write-Host " 適用を中止しました。完了済みの操作は次のとおりです。" -ForegroundColor Red
    } elseif ($Outcome.Success) {
        Write-Host " 完了しました。" -ForegroundColor Green
    } else {
        Write-Host " 一部の操作が完了しませんでした。" -ForegroundColor Yellow
    }
}

# メニュー画面へ復帰する前に、コンソールの入力モードおよびカーソル状態を復元します。
# キャンセル時およびエラー終了時にも本関数を確実に呼び出します。
function Resume-MenuConsole {
    param(
        [hashtable]$State,
        [hashtable]$InputModeState
    )

    $newInputModeState = Enable-ConsoleMouseInput
    if ($newInputModeState.Enabled) {
        $InputModeState.Handle = $newInputModeState.Handle
        $InputModeState.OriginalMode = $newInputModeState.OriginalMode
        $InputModeState.Enabled = $true
    }

    [Console]::CursorVisible = $false
    $State.NeedRedraw = $true
}

function Invoke-MenuProductUninstall {
    param(
        [hashtable]$State,
        [hashtable]$InputModeState
    )

    [Console]::Clear()
    [Console]::CursorVisible = $true
    Restore-ConsoleInputMode -InputModeState $InputModeState

    $result = Invoke-ProductUninstall -InstallDir $State.InstallDir
    if ($result.Status -eq "Success" -or ($result.Status -eq "Failed" -and $result.RestartRequired)) {
        Write-Host ""
        Write-Host " 任意のキーを押すと終了します..."
        [Console]::ReadKey($true) | Out-Null
        return "quit"
    }

    Write-Host ""
    switch ($result.Status) {
        "Failed" {
            Write-Host " 完全アンインストールに失敗しました。任意のキーを押すとメニューに戻ります..." -ForegroundColor Yellow
        }
        "Refused" {
            Write-Host " 標準のインストール先ではないため実行しませんでした。任意のキーを押すとメニューに戻ります..." -ForegroundColor Yellow
        }
        default {
            Write-Host " キャンセルしました。任意のキーを押すとメニューに戻ります..."
        }
    }
    [Console]::ReadKey($true) | Out-Null

    $newInputModeState = Enable-ConsoleMouseInput
    if ($newInputModeState.Enabled) {
        $InputModeState.Handle = $newInputModeState.Handle
        $InputModeState.OriginalMode = $newInputModeState.OriginalMode
        $InputModeState.Enabled = $true
    }

    [Console]::CursorVisible = $false
    $State.NeedRedraw = $true
    return "continue"
}

# Menu.Tests.ps1
# Menu モジュールの対話型メニュー機能のテスト
# 画面描画およびキー入力待機は行わず、状態管理ロジックのみを検証します。

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

Describe "Get-MenuItems" {

    It "Hidden なパッケージは一覧に出さない" {
        $packages = @(
            (New-TestPackage -ShortName "visible"),
            (New-TestPackage -ShortName "hidden-dep" -Extra @{ Hidden = $true })
        )
        $items = @(Get-MenuItems -Packages $packages)

        ($items | ForEach-Object { $_.ShortName }) -join "," | Should Be "visible"
    }

    It "空の一覧でも失敗しない" {
        $items = @(Get-MenuItems -Packages @())

        $items.Count | Should Be 0
    }
}

Describe "Get-MenuItemList / Get-MenuFlag" {

    It "単一の hashtable でも 1 件の配列として扱える" {
        InModuleScope Devbin {
            $pkg = @{ ShortName = "only"; Name = "Only" }
            $state = @{ Items = $pkg }
            $items = @(Get-MenuItemList -State $state)

            $items.Count | Should Be 1
            ($null -eq $items[0]) | Should Be $false
            $items[0].ShortName | Should Be "only"
        }
    }

    It "Items が無ければ空の配列を返す" {
        InModuleScope Devbin {
            @(Get-MenuItemList -State @{}).Count | Should Be 0
            @(Get-MenuItemList -State $null).Count | Should Be 0
        }
    }

    It "null キーでは終了エラーにしない" {
        InModuleScope Devbin {
            $map = @{ a = $true }
            { Get-MenuFlag -Map $map -ItemOrName $null } | Should Not Throw
            Get-MenuFlag -Map $map -ItemOrName $null | Should Be $false
            Get-MenuFlag -Map $map -ItemOrName @{ Name = "x" } | Should Be $false
            Get-MenuFlag -Map $map -ItemOrName "a" | Should Be $true
        }
    }
}

Describe "Get-DependencyDisplay" {

    It "見える依存は名前で並べる" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $packages = @(
                (New-TestPackage -ShortName "dep1"),
                (New-TestPackage -ShortName "app" -DependsOn @("dep1"))
            )
            $app = $packages | Where-Object { $_.ShortName -eq "app" }

            (Get-DependencyDisplay -PackageConfig $app -Packages $packages) | Should Be "-> dep1"
        }
    }

    It "隠し依存は auto として示す" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $packages = @(
                (New-TestPackage -ShortName "mingw64-hidden" -Extra @{ Hidden = $true }),
                (New-TestPackage -ShortName "app" -DependsOn @("mingw64-hidden"))
            )
            $app = $packages | Where-Object { $_.ShortName -eq "app" }

            (Get-DependencyDisplay -PackageConfig $app -Packages $packages) | Should Be "(auto: hidden)"
        }
    }

    It "依存がなければ - を返す" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $app = New-TestPackage -ShortName "app"

            (Get-DependencyDisplay -PackageConfig $app -Packages @($app)) | Should Be "-"
        }
    }
}

Describe "Set-MenuSelectionState" {

    It "導入済みがある場合は現在の状態を引き継ぐ" {
        InModuleScope Devbin {
            $checked = @{}
            $reinstall = @{}
            Set-MenuSelectionState -Checked $checked -Reinstall $reinstall -ShortName "a" `
                -Status "Updateable" -IsDisabled $false -HasAnyInstalled $true -IsDefaultChecked $false

            $checked["a"] | Should Be $true
            $reinstall["a"] | Should Be $true
        }
    }

    It "壊れている項目は再インストールを選ぶ" {
        InModuleScope Devbin {
            $checked = @{}
            $reinstall = @{}
            Set-MenuSelectionState -Checked $checked -Reinstall $reinstall -ShortName "a" `
                -Status "Broken" -IsDisabled $false -HasAnyInstalled $true -IsDefaultChecked $false

            "$($checked["a"]) $($reinstall["a"])" | Should Be "True True"
        }
    }

    It "初回導入では既定の選択に従う" {
        InModuleScope Devbin {
            $checked = @{}
            $reinstall = @{}
            Set-MenuSelectionState -Checked $checked -Reinstall $reinstall -ShortName "a" `
                -Status "NotInstalled" -IsDisabled $false -HasAnyInstalled $false -IsDefaultChecked $true

            $checked["a"] | Should Be $true
            $reinstall["a"] | Should Be $false
        }
    }

    It "使えない項目は未導入なら選択しない" {
        InModuleScope Devbin {
            $checked = @{}
            $reinstall = @{}
            Set-MenuSelectionState -Checked $checked -Reinstall $reinstall -ShortName "a" `
                -Status "NotInstalled" -IsDisabled $true -HasAnyInstalled $false -IsDefaultChecked $true

            $checked["a"] | Should Be $false
        }
    }
}

Describe "Update-Viewport" {

    It "カーソルが上に出たら追従する" {
        InModuleScope Devbin {
            $state = @{ CursorIndex = 2; ViewportTop = 5; ViewportSize = 10 }
            Update-Viewport -State $state

            $state.ViewportTop | Should Be 2
        }
    }

    It "カーソルが下に出たら追従する" {
        InModuleScope Devbin {
            $state = @{ CursorIndex = 12; ViewportTop = 0; ViewportSize = 10 }
            Update-Viewport -State $state

            $state.ViewportTop | Should Be 3
        }
    }

    It "表示範囲内なら動かさない" {
        InModuleScope Devbin {
            $state = @{ CursorIndex = 4; ViewportTop = 2; ViewportSize = 10 }
            Update-Viewport -State $state

            $state.ViewportTop | Should Be 2
        }
    }

    It "一覧より下にはみ出さない" {
        InModuleScope Devbin {
            $state = @{
                Items = @(@{ ShortName = "a" }, @{ ShortName = "b" }, @{ ShortName = "c" })
                CursorIndex = 1
                ViewportTop = 2
                ViewportSize = 3
            }
            Update-Viewport -State $state

            $state.ViewportTop | Should Be 0
        }
    }
}

Describe "Set-AllMenuItemsChecked / Clear-AllMenuItemsChecked" {

    It "使えない未導入の項目は選択しない" {
        InModuleScope Devbin {
            $state = @{
                Items      = @(@{ ShortName = "a" }, @{ ShortName = "b" })
                Checked    = @{ a = $false; b = $false }
                Reinstall  = @{ a = $false; b = $false }
                Disabled   = @{ a = $false; b = $true }
                Statuses   = @{ a = "NotInstalled"; b = "NotInstalled" }
                NeedRedraw = $false
            }
            Set-AllMenuItemsChecked -State $state

            $state.Checked["a"] | Should Be $true
            $state.Checked["b"] | Should Be $false
        }
    }

    It "すべての選択を外す" {
        InModuleScope Devbin {
            $state = @{
                Items      = @(@{ ShortName = "a" }, @{ ShortName = "b" })
                Checked    = @{ a = $true; b = $true }
                Reinstall  = @{ a = $true; b = $true }
                Disabled   = @{ a = $false; b = $false }
                Statuses   = @{ a = "Installed"; b = "Installed" }
                NeedRedraw = $false
            }
            Clear-AllMenuItemsChecked -State $state

            $state.Checked["a"] | Should Be $false
            $state.Reinstall["b"] | Should Be $false
        }
    }
}

Describe "Get-StatusDisplay" {

    It "未知の状態は Not Installed として表示する" {
        InModuleScope Devbin {
            (Get-StatusDisplay -Status "Installed").Label | Should Be "Installed"
            (Get-StatusDisplay -Status "NoSuchStatus").Label | Should Be "Not Installed"
        }
    }
}

Describe "Initialize-MenuState" {

    It "表示項目が 1 件でも Items は配列になり、0 番目が読める" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $pkg = New-TestPackage -ShortName "only"
            $state = Initialize-MenuState `
                -Packages @($pkg) `
                -Manifest @{ version = 1; components = @{} } `
                -InstallDir "C:\nonexistent-devbin-test" `
                -ScriptDir "C:\nonexistent-devbin-test"

            $state.Items -is [System.Array] | Should Be $true
            $state.Items.Count | Should Be 1
            ($null -eq $state.Items[0]) | Should Be $false
            $state.Items[0].ShortName | Should Be "only"
            $state.ContainsKey("DisableReasons") | Should Be $true
            $state.ContainsKey("OfflineMode") | Should Be $true
            { Get-MenuFlag -Map $state.Checked -ItemOrName $state.Items[0] } | Should Not Throw
        }
    }

    It "DisableIfSystemFiles のファイルがすべてシステム ディレクトリにあれば External にする" {
        $global:DevbinTestSystemDir = New-TestDirectory
        try {
            Set-Content -LiteralPath (Join-Path $global:DevbinTestSystemDir "a.dll") -Value "a" -Encoding ASCII
            Set-Content -LiteralPath (Join-Path $global:DevbinTestSystemDir "b.dll") -Value "b" -Encoding ASCII
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                Mock Get-DevbinSystemDirectory { return $global:DevbinTestSystemDir }
                $packages = @(
                    (New-TestPackage -ShortName "present" -Extra @{ DisableIfSystemFiles = @("a.dll", "b.dll") }),
                    (New-TestPackage -ShortName "partial" -Extra @{ DisableIfSystemFiles = @("a.dll", "missing.dll") }),
                    (New-TestPackage -ShortName "plain")
                )
                $state = Initialize-MenuState `
                    -Packages $packages `
                    -Manifest @{ version = 1; components = @{} } `
                    -InstallDir "C:\nonexistent-devbin-test" `
                    -ScriptDir "C:\nonexistent-devbin-test"

                $state.Disabled["present"] | Should Be $true
                $state.DisableReasons["present"] | Should Be "External"
                $state.ExternalPaths["present"] | Should Be (Join-Path $global:DevbinTestSystemDir "a.dll")
                $state.Disabled["partial"] | Should Be $false
                $state.DisableReasons["partial"] | Should Be ""
                $state.Disabled["plain"] | Should Be $false
            }
        } finally {
            Remove-TestDirectory -Path $global:DevbinTestSystemDir
            Remove-Variable -Name DevbinTestSystemDir -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It "公式の導入先に実体があり devbin-win の登録が無ければ External、登録があれば自身のものとして扱う" {
        $global:DevbinTestHomeDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $global:DevbinTestHomeDir ".local\bin\app.exe") -Force | Out-Null
            InModuleScope Devbin {
                . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
                Mock Get-DevbinHomeDirectory { return $global:DevbinTestHomeDir }
                $pkg = New-TestPackage -ShortName "app" -PathDirs @(".local\bin") -DetectFiles @(".local\bin\app.exe") -Extra @{ InstallRoot = "Home"; DisableIfCommand = "devbin-test-nonexistent-command" }

                $state = Initialize-MenuState -Packages @($pkg) -Manifest @{ version = 1; components = @{} } `
                    -InstallDir "C:\nonexistent-devbin-test" -ScriptDir "C:\nonexistent-devbin-test"
                $state.Statuses["app"] | Should Be "NotInstalled"
                $state.DisableReasons["app"] | Should Be "External"
                $state.ExternalPaths["app"] | Should Be (Join-Path $global:DevbinTestHomeDir ".local\bin\app.exe")
                $state.Checked["app"] | Should Be $false

                $manifest = @{ version = 1; components = @{ app = @{ version = "1.0"; files = @(); pathDirs = @(".local\bin") } } }
                $state = Initialize-MenuState -Packages @($pkg) -Manifest $manifest `
                    -InstallDir "C:\nonexistent-devbin-test" -ScriptDir "C:\nonexistent-devbin-test"
                $state.Statuses["app"] | Should Be "Installed"
                $state.DisableReasons["app"] | Should Be ""
            }
        } finally {
            Remove-TestDirectory -Path $global:DevbinTestHomeDir
            Remove-Variable -Name DevbinTestHomeDir -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe "廃止した部品と表示しない部品のメニューでの扱い" {

    # 更新前の環境: old (廃止) が tool.exe と lib.dll を持ち、app は導入済みです。
    function New-TestUpgradeFixture {
        $installDir = New-TestDirectory
        foreach ($file in @("tool.exe", "lib.dll", "app.exe")) {
            New-Item -ItemType File -Path (Join-Path $installDir $file) -Force | Out-Null
        }
        return @{
            InstallDir = $installDir
            Packages   = @(
                (New-TestPackage -ShortName "lib" -DetectFiles @("lib.dll") -Extra @{ Hidden = $true }),
                (New-TestPackage -ShortName "app" -DependsOn @("lib") -DetectFiles @("app.exe")),
                (New-TestPackage -ShortName "tool" -DetectFiles @("tool.exe")),
                (New-TestPackage -ShortName "other" -DetectFiles @("other.exe") -Extra @{ DefaultChecked = $true })
            )
            Manifest   = New-TestManifest -Components @{
                old = (New-TestManifestEntry -Files @("tool.exe", "lib.dll"))
                app = (New-TestManifestEntry -Files @("app.exe"))
            }
        }
    }

    It "廃止した部品のファイルを除いて状態を判定し、置き換える項目を選択する" {
        $global:DevbinTestFixture = New-TestUpgradeFixture
        try {
            InModuleScope Devbin {
                $fixture = $global:DevbinTestFixture
                $state = Initialize-MenuState -Packages $fixture.Packages -Manifest $fixture.Manifest -InstallDir $fixture.InstallDir -ScriptDir (Join-Path $fixture.InstallDir "subscripts")

                $state.Statuses["lib"] | Should Be "NotInstalled"
                $state.Statuses["app"] | Should Be "Installed"
                $state.Statuses["tool"] | Should Be "NotInstalled"
                $state.Checked["tool"] | Should Be $true
                $state.Checked["other"] | Should Be $false
                # 廃止 (old) と、依存部品 (lib) の導入の 2 件です。表示している tool の導入は数えません。
                Get-UnlistedChangeNotice -State $state | Should Be " 表示していない部品に 2 件の変更があります。Enter で確認できます。"

                # 適用に失敗して記録が残った場合も、同じ選択を保ちます。
                $state.Checked["tool"] = $false
                Update-MenuStatuses -State $state -Plan ([PSCustomObject]@{ Uninstall = @([PSCustomObject]@{ ShortName = "lib" }) })
                $state.Checked["tool"] | Should Be $true
                $state.Checked.ContainsKey("lib") | Should Be $false
            }
        } finally {
            Remove-TestDirectory -Path $global:DevbinTestFixture.InstallDir
            Remove-Variable -Name DevbinTestFixture -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It "表示していない部品に変更がなければ案内を表示しない" {
        $global:DevbinTestFixture = New-TestUpgradeFixture
        try {
            $global:DevbinTestFixture.Manifest = New-TestManifest -Components @{
                lib = (New-TestManifestEntry -Files @("lib.dll"))
                app = (New-TestManifestEntry -Files @("app.exe"))
            }
            InModuleScope Devbin {
                $fixture = $global:DevbinTestFixture
                $state = Initialize-MenuState -Packages $fixture.Packages -Manifest $fixture.Manifest -InstallDir $fixture.InstallDir -ScriptDir (Join-Path $fixture.InstallDir "subscripts")
                Get-UnlistedChangeNotice -State $state | Should Be ""
            }
        } finally {
            Remove-TestDirectory -Path $global:DevbinTestFixture.InstallDir
            Remove-Variable -Name DevbinTestFixture -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It "確認画面の先頭に廃止した部品を示し、依存部品の削除も示す" {
        InModuleScope Devbin {
            $global:DevbinTestLines = @()
            Mock Write-Host { $global:DevbinTestLines += [string]$Object }
            $entry = { param($Name) [PSCustomObject]@{ ShortName = $Name; Name = $Name } }
            Show-ChangePlan -Plan ([PSCustomObject]@{
                Retire = @((& $entry "old")); Install = @((& $entry "new")); Reinstall = @((& $entry "app"))
                Uninstall = @((& $entry "lib")); Forget = @()
            })
            (@($global:DevbinTestLines | Where-Object { $_ }) -join "|") |
                Should Be "=== 適用内容の確認 ===| 廃止した部品の削除:|   - old| インストール:|   + new| 再インストール/アップデート:|   ~ app| アンインストール:|   - lib"
            Remove-Variable -Name DevbinTestLines -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It "適用結果に、廃止した部品の削除と、削除できなかった理由を示す" {
        InModuleScope Devbin {
            $global:DevbinTestLines = @()
            Mock Write-Host { $global:DevbinTestLines += [string]$Object }
            Show-ChangeOutcome -Outcome ([PSCustomObject]@{
                Success = $false; Aborted = $true
                Results = @(
                    (New-ComponentChangeResult -Status "Retired" -ShortName "old-a"),
                    (New-ComponentChangeResult -Status "Failed" -ShortName "old-b" -Message "理由")
                )
            })
            ($global:DevbinTestLines -contains "   Retired: old-a") | Should Be $true
            ($global:DevbinTestLines -contains "   Failed: old-b - 理由") | Should Be $true
            Remove-Variable -Name DevbinTestLines -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It "変更を始めなかった場合は、理由と対象をすべて示し、完了済みの操作の案内を示さない" {
        InModuleScope Devbin {
            $global:DevbinTestLines = @()
            Mock Write-Host { $global:DevbinTestLines += [string]$Object }
            $item = { param($Name, $Item) [PSCustomObject]@{ ShortName = $Name; Name = $Name; Item = $Item } }
            Show-ChangeOutcome -Outcome ([PSCustomObject]@{
                Success = $false; Aborted = $true; NotStarted = $true; Results = @(); MissingSources = @()
                FilesInUse = @((& $item "CMake" "cmake.exe"), (& $item "GNU Make" "make.exe"))
            })
            Show-ChangeOutcome -Outcome ([PSCustomObject]@{
                Success = $false; Aborted = $true; NotStarted = $true; Results = @(); FilesInUse = @()
                MissingSources = @((& $item "GNU Make" "make.zst"))
            })
            (@($global:DevbinTestLines | Where-Object { $_ }) -join "|") | Should Be ("=== 適用結果 ===|" +
                " 変更を始めませんでした。次のファイルが使用中です。このフォルダーのツールを終了してから、もう一度適用してください。|   CMake: cmake.exe|   GNU Make: make.exe|" +
                "=== 適用結果 ===| 変更を始めませんでした。次の配布物を用意できません。|   GNU Make: make.zst|" +
                " ネットワークの接続を確かめるか、配布物を packages に置くか、次のように選択を変えてから、もう一度適用してください。|" +
                "   導入済みの部品を今の版のまま残す: Space キーで [X] (今のまま) にします。|     「この配布物を必要とする部品」がある場合は、その部品をすべて [X] にします。|" +
                "   新しく導入する部品をやめる: Space キーで [ ] (選択なし) にします。")

            $global:DevbinTestLines = @()
            $unchecked = & $item "CMake" "C:\bin\cmake (拒否)"
            $unchecked | Add-Member -NotePropertyName Unchecked -NotePropertyValue $true
            Show-ChangeOutcome -Outcome ([PSCustomObject]@{ Success = $false; Aborted = $true; NotStarted = $true; Results = @(); MissingSources = @(); FilesInUse = @($unchecked) })
            (@($global:DevbinTestLines | Where-Object { $_ }) -join "|") | Should Be ("=== 適用結果 ===|" +
                " 変更を始めませんでした。次のフォルダーの中を調べられません。アクセス権などの原因を取り除いてから、Manage-Bin.cmd を開き直してください。|   CMake: C:\bin\cmake (拒否)")

            $global:DevbinTestLines = @()
            $linked = [PSCustomObject]@{ ShortName = "cmake"; Name = "CMake"; Item = "share"; Target = "D:\work\share" }
            Show-ChangeOutcome -Outcome ([PSCustomObject]@{ Success = $false; Aborted = $true; NotStarted = $true; Results = @(); MissingSources = @(); LinkedPaths = @($linked); FilesInUse = @() })
            (@($global:DevbinTestLines | Where-Object { $_ }) -join "|") | Should Be ("=== 適用結果 ===|" +
                " 変更を始めませんでした。部品のファイルの場所が、次のリンクの先になります。リンクを外してから、もう一度適用してください。|   CMake: share (リンクの先: D:\work\share)")

            $global:DevbinTestLines = @()
            $source = & $item "lib" "lib.zst"
            foreach ($property in @{ KeepNames = @("a", "b"); StillRequired = $true }.GetEnumerator()) { $source | Add-Member -NotePropertyName $property.Key -NotePropertyValue $property.Value }
            Show-ChangeOutcome -Outcome ([PSCustomObject]@{ Success = $false; Aborted = $true; NotStarted = $true; Results = @(); FilesInUse = @(); MissingSources = @($source) })
            ($global:DevbinTestLines -join "|") | Should Match "この配布物を使う部品: a、b \(\[X\] にしても、この配布物は必要です\)"
            Remove-Variable -Name DevbinTestLines -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe "Initialize-ConsoleInputType" {

    It "コンソール入力のネイティブ定義を用意する" {
        InModuleScope Devbin {
            Initialize-ConsoleInputType

            (("Devbin.ConsoleInputNative" -as [type]) -ne $null) | Should Be $true
        }
    }

    It "繰り返し呼んでも失敗しない" {
        InModuleScope Devbin {
            { Initialize-ConsoleInputType; Initialize-ConsoleInputType } | Should Not Throw
        }
    }
}

Describe "Set-MenuImeClosed" {

    It "確認済みの Manage-Bin 入力先だけに IME 閉状態を設定する" {
        InModuleScope Devbin {
            $script:imeFocusWindow = [IntPtr]123
            Mock Get-MenuImeTarget { return @{ IsTarget = $true; FocusWindow = $script:imeFocusWindow; ThreadId = [uint32]7; Reason = "" } }
            Mock Set-MenuImeOpenStatus { return @{ Success = $true; Reason = "" } }
            Mock Test-MenuImeJapaneseLayout { return $true }
            Mock Send-MenuImeOffKey { return @{ Success = $true; Reason = "" } }

            $result = Set-MenuImeClosed

            $result.Success | Should Be $true
            Assert-MockCalled Set-MenuImeOpenStatus -Times 1 -ParameterFilter { $FocusWindow -eq [IntPtr]123 }
            Assert-MockCalled Test-MenuImeJapaneseLayout -Times 1 -ParameterFilter { $ThreadId -eq 7 }
            Assert-MockCalled Send-MenuImeOffKey -Times 1
        }
    }

    It "TSF の端末で IMM 操作が失敗しても日本語レイアウトでは IME OFF キーで閉じる" {
        InModuleScope Devbin {
            Mock Get-MenuImeTarget { return @{ IsTarget = $true; FocusWindow = [IntPtr]123; ThreadId = [uint32]7; Reason = "" } }
            Mock Set-MenuImeOpenStatus { return @{ Success = $false; Reason = "IME の開状態が OFF になりませんでした" } }
            Mock Test-MenuImeJapaneseLayout { return $true }
            Mock Send-MenuImeOffKey { return @{ Success = $true; Reason = "" } }

            $result = Set-MenuImeClosed

            $result.Success | Should Be $true
            Assert-MockCalled Send-MenuImeOffKey -Times 1
        }
    }

    It "日本語以外のレイアウトでは IME OFF キーを送信しない" {
        InModuleScope Devbin {
            $script:menuImeOffKeySent = $false
            Mock Get-MenuImeTarget { return @{ IsTarget = $true; FocusWindow = [IntPtr]123; ThreadId = [uint32]7; Reason = "" } }
            Mock Set-MenuImeOpenStatus { return @{ Success = $false; Reason = "IME ウィンドウを取得できません" } }
            Mock Test-MenuImeJapaneseLayout { return $false }
            Mock Send-MenuImeOffKey { $script:menuImeOffKeySent = $true }

            $result = Set-MenuImeClosed

            $result.Success | Should Be $false
            $result.Reason | Should Be "IME ウィンドウを取得できません"
            $script:menuImeOffKeySent | Should Be $false
        }
    }

    It "対象端末を確認できない場合は IMM を操作しない" {
        InModuleScope Devbin {
            $script:menuImeOpenStatusCalled = $false
            $script:menuImeOffKeySent = $false
            Mock Get-MenuImeTarget { return @{ IsTarget = $false; Reason = "前景端末を確認できません" } }
            Mock Set-MenuImeOpenStatus { $script:menuImeOpenStatusCalled = $true }
            Mock Send-MenuImeOffKey { $script:menuImeOffKeySent = $true }

            $result = Set-MenuImeClosed

            $result.Success | Should Be $false
            $result.Reason | Should Be "前景端末を確認できません"
            $script:menuImeOpenStatusCalled | Should Be $false
            $script:menuImeOffKeySent | Should Be $false
        }
    }
}

Describe "Test-MenuImeHostTerminal" {

    It "端末の環境変数と前景プロセス名が一致する場合だけ対象とする" {
        InModuleScope Devbin {
            $savedWtSession = $env:WT_SESSION
            $savedTermProgram = $env:TERM_PROGRAM
            try {
                $env:WT_SESSION = "test-session"
                $env:TERM_PROGRAM = $null
                Test-MenuImeHostTerminal -ProcessName "WindowsTerminal" | Should Be $true
                Test-MenuImeHostTerminal -ProcessName "Code" | Should Be $false

                $env:WT_SESSION = $null
                $env:TERM_PROGRAM = "vscode"
                Test-MenuImeHostTerminal -ProcessName "Code" | Should Be $true
                Test-MenuImeHostTerminal -ProcessName "Code - Insiders" | Should Be $true
                Test-MenuImeHostTerminal -ProcessName "WindowsTerminal" | Should Be $false
                Test-MenuImeHostTerminal -ProcessName "notepad" | Should Be $false
            } finally {
                $env:WT_SESSION = $savedWtSession
                $env:TERM_PROGRAM = $savedTermProgram
            }
        }
    }
}

Describe "SendInput の構造体" {

    It "INPUT のサイズが OS の定義と一致する" {
        InModuleScope Devbin {
            Initialize-ConsoleInputType
            $expected = if ([IntPtr]::Size -eq 8) { 40 } else { 28 }
            [Runtime.InteropServices.Marshal]::SizeOf([type][Devbin.ConsoleInputNative+INPUT]) | Should Be $expected
        }
    }
}

Describe "メニューのマウスクリック" {

    It "左ボタンの新しい押下とダブルクリックを検出し、解放とドラッグは無視する" {
        InModuleScope Devbin {
            $inputState = @{ LeftButtonDown = $false }
            $leftPress = [pscustomobject]@{ dwEventFlags = 0; dwButtonState = [uint32]1 }
            $leftMove = [pscustomobject]@{ dwEventFlags = 1; dwButtonState = [uint32]1 }
            $leftRelease = [pscustomobject]@{ dwEventFlags = 0; dwButtonState = [uint32]0 }
            $doubleClick = [pscustomobject]@{ dwEventFlags = 2; dwButtonState = [uint32]1 }

            (Test-MenuLeftClickPress -InputModeState $inputState -MouseEvent $leftPress) | Should Be $true
            (Test-MenuLeftClickPress -InputModeState $inputState -MouseEvent $leftMove) | Should Be $false
            (Test-MenuLeftClickPress -InputModeState $inputState -MouseEvent $leftRelease) | Should Be $false
            $inputState.LeftButtonDown | Should Be $false
            (Test-MenuLeftClickPress -InputModeState $inputState -MouseEvent $doubleClick) | Should Be $true
        }
    }

    It "表示中の別行をクリックすると選択行だけを移動する" {
        InModuleScope Devbin {
            Mock Move-MenuCursor {
                param($State, $Delta)
                $State.CursorIndex += $Delta
                return "continue"
            }
            Mock Invoke-MenuCursorToggle { throw "選択状態は切り替えない" }

            $state = @{
                Items = @(@{ ShortName = "a" }, @{ ShortName = "b" }, @{ ShortName = "c" }, @{ ShortName = "d" })
                CursorIndex = 2
                ViewportTop = 1
                ViewportSize = 3
            }
            $mouseEvent = [pscustomobject]@{
                dwEventFlags = 0
                dwButtonState = [uint32]1
                dwMousePosition = [pscustomobject]@{ Y = 7 }
            }

            (Handle-MouseInput -State $state -MouseEvent $mouseEvent) | Should Be "continue"
            $state.CursorIndex | Should Be 3
        }
    }

    It "現在の選択行をクリックすると Space と共通の切り替え処理を呼ぶ" {
        InModuleScope Devbin {
            Mock Invoke-MenuCursorToggle {
                $State.ToggleCalled = $true
                return "continue"
            }
            Mock Move-MenuCursor { throw "選択行は移動しない" }

            $state = @{
                Items = @(@{ ShortName = "a" }, @{ ShortName = "b" })
                CursorIndex = 1
                ViewportTop = 0
                ViewportSize = 2
                ToggleCalled = $false
            }
            $mouseEvent = [pscustomobject]@{
                dwEventFlags = 0
                dwButtonState = [uint32]1
                dwMousePosition = [pscustomobject]@{ Y = 6 }
            }

            (Handle-MouseInput -State $state -MouseEvent $mouseEvent) | Should Be "continue"
            $state.ToggleCalled | Should Be $true
        }
    }

    It "一覧外のクリックと右クリックは無視する" {
        InModuleScope Devbin {
            Mock Move-MenuCursor { throw "項目は移動しない" }
            Mock Invoke-MenuCursorToggle { throw "選択状態は切り替えない" }

            $state = @{
                Items = @(@{ ShortName = "a" })
                CursorIndex = 0
                ViewportTop = 0
                ViewportSize = 1
            }
            $outsideClick = [pscustomobject]@{
                dwEventFlags = 0
                dwButtonState = [uint32]1
                dwMousePosition = [pscustomobject]@{ Y = 4 }
            }
            $rightClick = [pscustomobject]@{
                dwEventFlags = 0
                dwButtonState = [uint32]2
                dwMousePosition = [pscustomobject]@{ Y = 5 }
            }

            (Handle-MouseInput -State $state -MouseEvent $outsideClick) | Should Be "continue"
            (Handle-MouseInput -State $state -MouseEvent $rightClick) | Should Be "continue"
        }
    }
}

Describe "メニューの分割" {

    $subscriptsDir = Get-DevbinSubscriptsDir

    It "Setup-Menu.psm1 が残っていない" {
        (Test-Path (Join-Path $subscriptsDir "Setup-Menu.psm1")) | Should Be $false
    }

    It "Menu が責務ごとのファイルに分かれている" {
        $menuDir = Join-Path $subscriptsDir "Devbin\Menu"
        $files = Get-ChildItem $menuDir -Filter "*.ps1" | ForEach-Object { $_.Name } | Join-SortedText

        $files | Should Be "ConsoleInput.ps1,MenuActions.ps1,MenuLoop.ps1,MenuNavigation.ps1,MenuRender.ps1,MenuState.ps1"
    }

    It "コンソール入力の定義は読み込み時に走らせない" {
        $consoleInputPath = Join-Path $subscriptsDir "Devbin\Menu\ConsoleInput.ps1"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($consoleInputPath, [ref]$null, [ref]$null)
        $topLevel = @($ast.EndBlock.Statements | Where-Object { -not ($_ -is [System.Management.Automation.Language.FunctionDefinitionAst]) })

        # スクリプト直下に関数定義と定数代入のみが存在することを確認します (Add-Type は関数内にカプセル化)。
        @($topLevel | Where-Object { -not ($_ -is [System.Management.Automation.Language.AssignmentStatementAst]) }).Count | Should Be 0
    }
}

Describe "体系別メニューの区切り" {

    It "体系の先頭に区切りを生成し、選択対象と番号には含めない" {
        InModuleScope Devbin {
            $state = @{ Items = @(
                @{ ShortName = "a"; MenuGroup = "基盤" },
                @{ ShortName = "b"; MenuGroup = "基盤" },
                @{ ShortName = "c"; MenuGroup = "文書" }
            ); Checked = @{}; Reinstall = @{}; Disabled = @{}; Statuses = @{} }
            $rows = @(Get-MenuRowList -State $state)
            $rows.Count | Should Be 5
            $rows[0].IsHeading | Should Be $true
            $rows[0].Name | Should Be "基盤"
            $rows[3].Name | Should Be "文書"
            @(Get-MenuItemList -State $state).Count | Should Be 3
            (Get-MenuRowNumber -Rows $rows -Index 4) | Should Be 3
            Toggle-CheckedItem -State $state -Index 0
            $state.Checked.Count | Should Be 0
            Set-AllMenuItemsChecked -State $state
            $state.Checked.Count | Should Be 3
            Clear-AllMenuItemsChecked -State $state
            @($state.Checked.Values | Where-Object { $_ }).Count | Should Be 0
            Toggle-CheckedItem -State $state -Index 4
            $state.Checked.c | Should Be $true
            $state.Checked.a | Should Be $false
        }
    }

    It "上下移動は区切りを飛ばし、先頭と末尾では現在行に留まる" {
        InModuleScope Devbin {
            Mock Render-MenuLine { }
            $state = @{ Items = @(
                @{ ShortName = "a"; MenuGroup = "基盤" },
                @{ ShortName = "b"; MenuGroup = "文書" }
            ); CursorIndex = 1; ViewportTop = 0; ViewportSize = 4
                Checked = @{}; Reinstall = @{}; Disabled = @{}; Statuses = @{}; Packages = @() }
            Move-MenuCursor -State $state -Delta -1 | Out-Null
            $state.CursorIndex | Should Be 1
            Move-MenuCursor -State $state -Delta 1 | Out-Null
            $state.CursorIndex | Should Be 3
            Move-MenuCursor -State $state -Delta 1 | Out-Null
            $state.CursorIndex | Should Be 3
            Move-MenuCursor -State $state -Delta -1 | Out-Null
            $state.CursorIndex | Should Be 1
        }
    }

    It "スクロールした一覧の区切りクリックは無視し、項目クリックとホイールは行位置で動作する" {
        InModuleScope Devbin {
            Mock Render-MenuLine { }
            Mock Invoke-MenuCursorToggle { throw "区切りは選択できない" }
            $state = @{ Items = @(
                @{ ShortName = "a"; MenuGroup = "基盤" },
                @{ ShortName = "b"; MenuGroup = "文書" }
            ); CursorIndex = 1; ViewportTop = 1; ViewportSize = 3
                Checked = @{}; Reinstall = @{}; Disabled = @{}; Statuses = @{}; Packages = @() }
            $click = [pscustomobject]@{ dwEventFlags = 0; dwButtonState = [uint32]1
                dwMousePosition = [pscustomobject]@{ Y = 6 } }
            Handle-MouseInput -State $state -MouseEvent $click | Out-Null
            $state.CursorIndex | Should Be 1
            $click.dwMousePosition.Y = 7
            Handle-MouseInput -State $state -MouseEvent $click | Out-Null
            $state.CursorIndex | Should Be 3
            $wheel = [pscustomobject]@{ dwEventFlags = 4; dwButtonState = [uint32](120 -shl 16)
                dwMousePosition = [pscustomobject]@{ Y = 5 } }
            Handle-MouseInput -State $state -MouseEvent $wheel | Out-Null
            $state.CursorIndex | Should Be 1
        }
    }

    It "ビューポートの上限は区切りを含む表示行数で計算する" {
        InModuleScope Devbin {
            $state = @{ Items = @(
                @{ ShortName = "a"; MenuGroup = "基盤" },
                @{ ShortName = "b"; MenuGroup = "文書" }
            ); CursorIndex = 3; ViewportTop = 0; ViewportSize = 2 }
            Update-Viewport -State $state
            $state.ViewportTop | Should Be 2
        }
    }

    It "初期カーソルは最初のコンポーネントに置く" {
        InModuleScope Devbin {
            Mock Get-ComponentStatus { return "NotInstalled" }
            Mock Test-DevbinOfflineMode { return $false }
            $packages = @(@{ ShortName = "a"; MenuGroup = "基盤"; DefaultChecked = $true })
            $state = Initialize-MenuState -Packages $packages -Manifest @{} -InstallDir "C:\devbin-test" -ScriptDir "C:\devbin-test\subscripts"
            $state.CursorIndex | Should Be 1
            $state.Items.Count | Should Be 1
            $state.Checked.a | Should Be $true
        }
    }

    It "現行カタログの10体系は表示順を保ち、すべての依存元が先に定義される" {
        InModuleScope Devbin {
            $catalog = Import-PackageCatalog -Path (Join-Path $script:DevbinSubscriptsDir "config\packages.psd1")
            $state = @{ Items = @(Get-MenuItems -Packages $catalog.Packages) }
            $rows = @(Get-MenuRowList -State $state)
            $groups = @($rows | Where-Object { $_.IsHeading } | ForEach-Object { $_.Name })
            ($groups -join ",") | Should Be "基盤・ランタイム,パッケージ管理,C/C++・ビルド,品質・計測,ドキュメント変換・生成,MkDocs,スライド・図版・メディア,文書処理用ライブラリ,Git ホスティング・AI,システム・文字コード"
            $positions = @{}
            for ($i = 0; $i -lt $catalog.Packages.Count; $i++) { $positions[$catalog.Packages[$i].ShortName] = $i }
            foreach ($pkg in $catalog.Packages) {
                foreach ($dep in $pkg.DependsOn) {
                    ($positions[$dep] -lt $positions[$pkg.ShortName]) | Should Be $true
                }
            }
            $rows.Count | Should Be ($state.Items.Count + 10)
        }
    }
}

Describe "区切りの表示幅" {
    It "日本語を2セルとして数え、狭い幅でも折り返さない" {
        InModuleScope Devbin {
            (Get-MenuHeadingText -Name "基盤" -Width 12) | Should Be " --- 基盤 --"
            (Get-MenuHeadingText -Name "基盤" -Width 8) | Should Be " --- 基-"
            (Get-MenuHeadingText -Name "MkDocs" -Width 16) | Should Be " --- MkDocs ----"
            (Get-MenuHeadingText -Name "基盤" -Width 0) | Should Be ""
        }
    }
}

Describe "案内の表示幅" {
    It "日本語を 2 セルとして数え、空白で埋めるか切り詰める" {
        InModuleScope Devbin {
            Get-MenuCellText -Text " 変更" -Width 8 | Should Be " 変更   "
            Get-MenuCellText -Text " 変更" -Width 4 | Should Be " 変 "
            Get-MenuCellText -Text "" -Width 3 | Should Be "   "
        }
    }
}

Describe "版の表示" {
    It "状態に応じて、導入される版、導入されている版、更新の版を示す" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $package = New-TestPackage -ShortName "app" -Version "2.0.0"
            $manifest = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "1.0.0") }
            $common = @{ PackageConfig = $package; Manifest = $manifest; InstallDir = "C:\nonexistent-devbin-test"; PackagesDir = "C:\nonexistent-devbin-test" }

            (Get-MenuVersionDisplay @common -Status "NotInstalled") | Should Be "2.0.0"
            (Get-MenuVersionDisplay @common -Status "Installed") | Should Be "1.0.0"
            (Get-MenuVersionDisplay @common -Status "Updateable") | Should Be "1.0.0 -> 2.0.0"
            (Get-MenuVersionDisplay @common -Status "Legacy") | Should Be ""
            (Get-MenuVersionDisplay @common -Status "NotInstalled" -DisableReason "External") | Should Be ""
            (Get-MenuVersionDisplay @common -Status "NotInstalled" -DisableReason "External" -FileVersion "3.0.0") | Should Be "3.0.0"
        }
    }

    It "自己更新するツールと External の項目は、ファイルから読み取った版を示す" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $installDir = New-TestDirectory
            $externalDir = New-TestDirectory
            try {
                Set-Content -LiteralPath (Join-Path $installDir "app.cmd") -Value "@echo Test App 1.5.3." -Encoding ASCII
                Set-Content -LiteralPath (Join-Path $installDir "silent.cmd") -Value "@echo no version" -Encoding ASCII
                $tool = Join-Path $externalDir "tool.cmd"
                Set-Content -LiteralPath $tool -Value "@echo tool version 9.0.1-essentials_build built with gcc 14.2.0" -Encoding ASCII
                $packages = @(
                    (New-TestPackage -ShortName "app" -Version "1.0.0" -DetectFiles @("app.cmd") -Extra @{ SelfUpdating = $true; VersionArgs = @("--version") }),
                    (New-TestPackage -ShortName "silent" -Version "1.0.0" -DetectFiles @("silent.cmd") -Extra @{ SelfUpdating = $true; VersionArgs = @("--version") }),
                    (New-TestPackage -ShortName "tool" -Version "9.0.1" -Extra @{ VersionArgs = @("-version"); VersionOutputPattern = 'tool version (\d+(?:\.\d+)+)' })
                )
                $state = @{
                    Items          = $packages
                    Statuses       = @{ app = "Installed"; silent = "Installed"; tool = "NotInstalled" }
                    DisableReasons = @{ app = ""; silent = ""; tool = "External" }
                    ExternalPaths  = @{ tool = $tool }
                    Manifest       = New-TestManifest -Components @{ app = (New-TestManifestEntry -Version "1.0.0"); silent = (New-TestManifestEntry -Version "1.0.0") }
                    InstallDir     = $installDir
                    PackagesDir    = $installDir
                }

                Update-MenuVersions -State $state
                $state.Versions["app"] | Should Be "1.5.3"
                # 版を読み取れない場合はマニフェストの記録値を示します。
                $state.Versions["silent"] | Should Be "1.0.0"
                $state.Versions["tool"] | Should Be "9.0.1"
            } finally {
                Remove-TestDirectory -Path $installDir
                Remove-TestDirectory -Path $externalDir
            }
        }
    }

    It "期限までに終了しないプロセスは強制終了し、版不明とする" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $dir = New-TestDirectory
            try {
                $slow = Join-Path $dir "slow.cmd"
                Set-Content -LiteralPath $slow -Value "@ping -n 6 127.0.0.1 >nul`r`n@echo slow 1.0.0" -Encoding ASCII
                $probe = Start-VersionProbe -Path $slow -Arguments @("--version")
                $processId = $probe.Process.Id
                (Wait-VersionProbe -Probe $probe -DeadlineUtc ([datetime]::UtcNow.AddMilliseconds(200))) | Should Be ""
                ($null -eq (Get-Process -Id $processId -ErrorAction SilentlyContinue)) | Should Be $true
            } finally {
                Remove-TestDirectory -Path $dir
            }
        }
    }

    It "フォント ファイルは name テーブルの版を読み取る" {
        InModuleScope Devbin {
            . (Join-Path $env:DEVBIN_TESTS_DIR "TestHelpers.ps1")
            $dir = New-TestDirectory
            try {
                # name テーブルだけを持つ最小のフォント ファイルを組み立てます。
                $text = [System.Text.Encoding]::BigEndianUnicode.GetBytes("Version 2.2.0; ttfautohint (v1.8.4)")
                $be16 = { param([int]$v) [byte[]]@((($v -shr 8) -band 0xFF), ($v -band 0xFF)) }
                $be32 = { param([long]$v) [byte[]]@((($v -shr 24) -band 0xFF), (($v -shr 16) -band 0xFF), (($v -shr 8) -band 0xFF), ($v -band 0xFF)) }
                $name = @() + (& $be16 0) + (& $be16 1) + (& $be16 18) +
                    (& $be16 3) + (& $be16 1) + (& $be16 0x409) + (& $be16 5) + (& $be16 $text.Length) + (& $be16 0) + $text
                $font = @() + (& $be32 0x00010000) + (& $be16 1) + (& $be16 16) + (& $be16 0) + (& $be16 0) +
                    [System.Text.Encoding]::ASCII.GetBytes("name") + (& $be32 0) + (& $be32 28) + (& $be32 $name.Length) + $name
                $path = Join-Path $dir "test.ttf"
                [System.IO.File]::WriteAllBytes($path, [byte[]]$font)

                (Get-FontFileVersionText -Path $path) | Should Be "Version 2.2.0; ttfautohint (v1.8.4)"
                (Get-ExecutableVersion -Path $path) | Should Be "2.2.0"
            } finally {
                Remove-TestDirectory -Path $dir
            }
        }
    }

    It "抜き出し用の正規表現のキャプチャ グループを連結する" {
        InModuleScope Devbin {
            $gitPattern = '(\d+(?:\.\d+)+)(?:\.windows\.(\d+))?'
            (Get-VersionFromText -Text "2.56.0.windows.3" -Pattern $gitPattern) | Should Be "2.56.0.3"
            (Get-VersionFromText -Text "git version 2.56.0" -Pattern $gitPattern) | Should Be "2.56.0"
            (Get-VersionFromText -Text "PowerShell 7.6.9") | Should Be "7.6.9"
            (Get-VersionFromText -Text "no version") | Should Be ""
        }
    }

    It "実行ファイルの版情報があれば、起動せずに読み取る" {
        InModuleScope Devbin {
            $path = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
            (Get-ExecutableVersion -Path $path) | Should Match '^\d+(\.\d+)+$'
        }
    }
}

# ChangePlan.Tests.ps1
# コンポーネント操作計画の作成および適用処理のテスト

. (Join-Path $PSScriptRoot "TestHelpers.ps1")
Import-DevbinModules

# 計画作成に必要なテスト用状態ハッシュテーブルを構築します。
function New-TestPlanState {
    param(
        [array]$Packages,
        [hashtable]$Checked = @{},
        [hashtable]$Reinstall = @{},
        [hashtable]$Statuses = @{},
        [hashtable]$Manifest = $null
    )

    $items = @($Packages | Where-Object { -not ($_.ContainsKey("Hidden") -and $_.Hidden) })
    $checkedAll = @{}
    $reinstallAll = @{}
    $statusAll = @{}
    foreach ($package in $items) {
        $shortName = $package.ShortName
        $checkedAll[$shortName] = [bool]$Checked[$shortName]
        $reinstallAll[$shortName] = [bool]$Reinstall[$shortName]
        $statusAll[$shortName] = if ($Statuses.ContainsKey($shortName)) { $Statuses[$shortName] } else { "NotInstalled" }
    }

    return @{
        Packages  = $Packages
        Items     = $items
        Checked   = $checkedAll
        Reinstall = $reinstallAll
        Statuses  = $statusAll
        Manifest  = if ($Manifest) { $Manifest } else { New-TestManifest }
    }
}

function Invoke-TestPlan {
    param([hashtable]$State)

    return New-ComponentChangePlan `
        -Packages $State.Packages `
        -Items $State.Items `
        -Checked $State.Checked `
        -Reinstall $State.Reinstall `
        -Statuses $State.Statuses `
        -Manifest $State.Manifest `
        -InstallDir "C:\nonexistent-devbin-test" `
        -PackagesDir "C:\nonexistent-devbin-test" `
        -DisableReasons $(if ($State.ContainsKey("DisableReasons")) { $State.DisableReasons } else { @{} })
}

Describe "Broken の選択を外したときの登録解除" {

    $packages = @(
        (New-TestPackage -ShortName "lost" -PathDirs @("lost")),
        (New-TestPackage -ShortName "keep")
    )

    It "選択を外した Broken は Forget、再インストールを選べば再インストール、「今のまま」なら変更なしになる" {
        $state = New-TestPlanState -Packages $packages -Statuses @{ lost = "Broken"; keep = "Installed" } -Checked @{ keep = $true }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $true
        $plan.IsEmpty | Should Be $false
        (@($plan.Forget | ForEach-Object { $_.ShortName }) -join ",") | Should Be "lost"
        @($plan.Uninstall).Count | Should Be 0
        @($plan.Reinstall).Count | Should Be 0

        $state = New-TestPlanState -Packages $packages -Statuses @{ lost = "Broken"; keep = "Installed" } -Checked @{ lost = $true; keep = $true } -Reinstall @{ lost = $true }
        $plan = Invoke-TestPlan -State $state
        (@($plan.Reinstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "lost"
        @($plan.Forget).Count | Should Be 0

        $state.Reinstall["lost"] = $false
        (Invoke-TestPlan -State $state).IsEmpty | Should Be $true
    }

    It "途中で止まった部品は、選択を外すとアンインストールになる" {
        $entry = New-TestManifestEntry -Files @("lost.exe")
        $entry.inProgress = $true
        $state = New-TestPlanState -Packages $packages -Statuses @{ lost = "Broken"; keep = "Installed" } -Checked @{ keep = $true } `
            -Manifest (New-TestManifest -Components @{ lost = $entry; keep = (New-TestManifestEntry) })
        $plan = Invoke-TestPlan -State $state
        (@($plan.Uninstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "lost"
        @($plan.Forget).Count | Should Be 0
    }

    It "Forget はファイルを変更せず、マニフェストの登録だけを解除して保存する" {
        $installDir = New-TestDirectory
        try {
            $kept = Join-Path $installDir "lost\remaining.txt"
            New-Item -ItemType File -Path $kept -Force | Out-Null
            $manifest = New-TestManifest -Components @{ lost = (New-TestManifestEntry -Files @("lost\remaining.txt")); keep = (New-TestManifestEntry -Files @()) }
            Mock Sync-ComponentManagerPath -ModuleName Devbin { }
            Mock Uninstall-Component -ModuleName Devbin { $true }
            $plan = [PSCustomObject]@{
                Success = $true; Errors = @(); Install = @(); Reinstall = @(); Uninstall = @()
                Forget = @([PSCustomObject]@{ Action = "Forget"; ShortName = "lost"; Name = "Lost"; IsLegacy = $false })
                IsEmpty = $false
            }

            $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $packages -InstallDir $installDir -ScriptDir $installDir -Manifest $manifest

            $outcome.Success | Should Be $true
            $outcome.Results[0].Status | Should Be "Forgotten"
            $manifest.components.ContainsKey("lost") | Should Be $false
            $manifest.components.ContainsKey("keep") | Should Be $true
            Test-Path -LiteralPath $kept | Should Be $true
            (Read-Manifest -InstallDir $installDir).components.ContainsKey("lost") | Should Be $false
            Assert-MockCalled Uninstall-Component -ModuleName Devbin -Times 0 -Exactly
            Assert-MockCalled Sync-ComponentManagerPath -ModuleName Devbin -Times 1 -Exactly
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "New-ComponentChangePlan の External の依存先" {

    $packages = @(
        (New-TestPackage -ShortName "runtime"),
        (New-TestPackage -ShortName "tool" -DependsOn @("runtime"))
    )

    It "依存先が External なら、未選択でも依存を満たしたものとし、依存先を導入しない" {
        $state = New-TestPlanState -Packages $packages -Checked @{ tool = $true }
        $state.DisableReasons = @{ runtime = "External"; tool = "" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $true
        (@($plan.Install | ForEach-Object { $_.ShortName }) -join ",") | Should Be "tool"
    }

    It "依存先が External でなければ、未選択の依存先はこれまでどおりエラーにする" {
        $state = New-TestPlanState -Packages $packages -Checked @{ tool = $true }
        $state.DisableReasons = @{ runtime = ""; tool = "" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $false
        ($plan.Errors -join " ") | Should Match "runtime"
    }

    It "依存先が Unavailable (オフラインで資材なし) なら依存を満たしたとはみなさない" {
        $state = New-TestPlanState -Packages $packages -Checked @{ tool = $true }
        $state.DisableReasons = @{ runtime = "Unavailable"; tool = "" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $false
    }

    It "External でも devbin-win に導入済みの依存先は、削除を依存元が止める" {
        $manifest = New-TestManifest -Components @{
            runtime = (New-TestManifestEntry)
            tool    = (New-TestManifestEntry)
        }
        $state = New-TestPlanState -Packages $packages -Manifest $manifest `
            -Checked @{ tool = $true } -Statuses @{ runtime = "Installed"; tool = "Installed" }
        $state.DisableReasons = @{ runtime = "External"; tool = "" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $false
        ($plan.Errors -join " ") | Should Match "runtime"
    }
}

Describe "New-ComponentChangePlan" {

    $packages = @(
        (New-TestPackage -ShortName "base"),
        (New-TestPackage -ShortName "mid" -DependsOn @("base")),
        (New-TestPackage -ShortName "leaf" -DependsOn @("mid"))
    )

    It "導入は依存先から順に並べる" {
        $state = New-TestPlanState -Packages $packages -Checked @{ base = $true; mid = $true; leaf = $true }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $true
        (@($plan.Install | ForEach-Object { $_.ShortName }) -join ",") | Should Be "base,mid,leaf"
    }

    It "削除は依存元から順に並べる" {
        $manifest = New-TestManifest -Components @{
            base = (New-TestManifestEntry)
            mid  = (New-TestManifestEntry)
            leaf = (New-TestManifestEntry)
        }
        $state = New-TestPlanState -Packages $packages -Manifest $manifest `
            -Statuses @{ base = "Installed"; mid = "Installed"; leaf = "Installed" }
        $plan = Invoke-TestPlan -State $state

        (@($plan.Uninstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "leaf,mid,base"
    }

    It "残るパッケージが必要とする依存先を外そうとしたら中断する" {
        $manifest = New-TestManifest -Components @{
            base = (New-TestManifestEntry)
            mid  = (New-TestManifestEntry)
        }
        # base の選択のみを解除します (mid が残存するため base は削除不可)。
        $state = New-TestPlanState -Packages $packages -Manifest $manifest `
            -Checked @{ mid = $true } `
            -Statuses @{ base = "Installed"; mid = "Installed"; leaf = "NotInstalled" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $false
        ($plan.Errors -join " ") | Should Match "base"
    }

    It "新規導入する依存元が必要とする導入済み依存先を削除しない" {
        $state = New-TestPlanState -Packages $packages `
            -Manifest (New-TestManifest -Components @{ base = (New-TestManifestEntry) }) `
            -Checked @{ mid = $true } -Statuses @{ base = "Installed" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $false
        ($plan.Errors -join " ") | Should Match "base"
    }

    It "Legacy の依存元が必要とする依存先を削除しない" {
        $state = New-TestPlanState -Packages $packages `
            -Checked @{ mid = $true } -Statuses @{ base = "Legacy"; mid = "Legacy" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $false
        ($plan.Errors -join " ") | Should Match "base"
    }

    It "依存先が未チェックかつ未インストールなら失敗として返す" {
        $state = New-TestPlanState -Packages $packages -Checked @{ leaf = $true }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $false
    }

    It "Hidden 依存はメニューに出ないが導入計画には入る" {
        $withHidden = @(
            (New-TestPackage -ShortName "hidden-dep" -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "app" -DependsOn @("hidden-dep"))
        )
        $state = New-TestPlanState -Packages $withHidden -Checked @{ app = $true }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $true
        (@($plan.Install | ForEach-Object { $_.ShortName }) -join ",") | Should Be "hidden-dep,app"
    }

    It "再インストールを選んだ Broken と Updateable は再インストールにする" {
        $manifest = New-TestManifest -Components @{
            base = (New-TestManifestEntry)
            mid  = (New-TestManifestEntry)
        }
        $state = New-TestPlanState -Packages $packages -Manifest $manifest `
            -Checked @{ base = $true; mid = $true } `
            -Reinstall @{ base = $true; mid = $true } `
            -Statuses @{ base = "Broken"; mid = "Updateable"; leaf = "NotInstalled" }
        $plan = Invoke-TestPlan -State $state

        (@($plan.Reinstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "base,mid"
    }

    It "壊れたまま残す依存先を使う部品は、今のままにはできるが、導入と更新はできない" {
        foreach ($case in @(
            @{ Status = "Installed"; Reinstall = $false; Success = $true },
            @{ Status = "Updateable"; Reinstall = $false; Success = $true },
            @{ Status = "Updateable"; Reinstall = $true; Success = $false },
            @{ Status = "NotInstalled"; Reinstall = $false; Success = $false }
        )) {
            $state = New-TestPlanState -Packages $packages -Checked @{ base = $true; mid = $true } `
                -Reinstall @{ mid = $case.Reinstall } -Statuses @{ base = "Broken"; mid = $case.Status }
            $plan = Invoke-TestPlan -State $state
            "$($case.Status) $($case.Reinstall) $($plan.Success)" | Should Be "$($case.Status) $($case.Reinstall) $($case.Success)"
            if (-not $case.Success) { ($plan.Errors -join "`n") | Should Match "壊れている" }
        }
    }

    It "再導入でも不足した Hidden 依存を計画に含める" {
        $packagesWithHidden = @(
            (New-TestPackage -ShortName "app" -DependsOn @("hidden")),
            (New-TestPackage -ShortName "hidden" -Extra @{ Hidden = $true })
        )
        $state = New-TestPlanState -Packages $packagesWithHidden -Checked @{ app = $true } `
            -Statuses @{ app = "Updateable" } -Reinstall @{ app = $true }
        $plan = Invoke-TestPlan -State $state
        $plan.Success | Should Be $true
        $plan.Install.Count | Should Be 1
        $plan.Install[0].ShortName | Should Be "hidden"
        $plan.Reinstall[0].ShortName | Should Be "app"
    }

    It "壊れた依存先を新規導入と再導入に重複登録しない" {
        $state = New-TestPlanState -Packages $packages -Checked @{ base = $true; mid = $true } `
            -Statuses @{ base = "Broken" } -Reinstall @{ base = $true }
        $plan = Invoke-TestPlan -State $state
        $plan.Install.Count | Should Be 1
        $plan.Install[0].ShortName | Should Be "mid"
        $plan.Reinstall.Count | Should Be 1
        $plan.Reinstall[0].ShortName | Should Be "base"
    }

    It "依存先の再インストールで消える依存元を同じ計画で再インストールする" {
        $nested = @(
            (New-TestPackage -ShortName "runtime" -DetectFiles @("runtime\run.exe") -Extra @{ TargetDirectory = "runtime" }),
            (New-TestPackage -ShortName "tool" -DependsOn @("runtime") -DetectFiles @("runtime\Scripts\tool.exe")),
            (New-TestPackage -ShortName "plugin" -DependsOn @("runtime", "tool") -DetectFiles @("runtime\Lib\plugin\__init__.py")),
            (New-TestPackage -ShortName "outside" -DependsOn @("runtime") -DetectFiles @("outside.exe"))
        )
        $state = New-TestPlanState -Packages $nested `
            -Checked @{ runtime = $true; tool = $true; plugin = $true; outside = $true } `
            -Reinstall @{ runtime = $true } `
            -Statuses @{ runtime = "Updateable"; tool = "Installed"; plugin = "Installed"; outside = "Installed" }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $true
        (@($plan.Reinstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "runtime,tool,plugin"
        $plan.Install.Count | Should Be 0
    }

    It "選択を外した依存元は再インストールせず削除する" {
        $nested = @(
            (New-TestPackage -ShortName "runtime" -DetectFiles @("runtime\run.exe") -Extra @{ TargetDirectory = "runtime" }),
            (New-TestPackage -ShortName "tool" -DependsOn @("runtime") -DetectFiles @("runtime\Scripts\tool.exe"))
        )
        $state = New-TestPlanState -Packages $nested `
            -Checked @{ runtime = $true } -Reinstall @{ runtime = $true } `
            -Statuses @{ runtime = "Installed"; tool = "Installed" }
        $plan = Invoke-TestPlan -State $state

        (@($plan.Reinstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "runtime"
        (@($plan.Uninstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "tool"
    }

    It "Legacy の削除対象には印を付ける" {
        $state = New-TestPlanState -Packages $packages `
            -Statuses @{ base = "Legacy"; mid = "NotInstalled"; leaf = "NotInstalled" }
        $plan = Invoke-TestPlan -State $state

        $plan.Uninstall[0].ShortName | Should Be "base"
        $plan.Uninstall[0].IsLegacy | Should Be $true
    }

    It "変更が無ければ IsEmpty を返す" {
        $state = New-TestPlanState -Packages $packages
        $plan = Invoke-TestPlan -State $state

        $plan.IsEmpty | Should Be $true
    }
}

Describe "Invoke-ComponentChangePlan" {

    # 配布物の準備は専用のテストで確かめるため、ここではすべてそろっているものとします。
    Mock Get-ChangePlanMissingSources -ModuleName Devbin { }

    $packages = @(
        (New-TestPackage -ShortName "base"),
        (New-TestPackage -ShortName "mid" -DependsOn @("base"))
    )

    function New-TestChangePlan {
        param(
            [array]$Install = @(),
            [array]$Reinstall = @(),
            [array]$Uninstall = @()
        )

        return [PSCustomObject]@{
            Success   = $true
            Errors    = @()
            Install   = @($Install)
            Reinstall = @($Reinstall)
            Uninstall = @($Uninstall)
            IsEmpty   = $false
        }
    }

    function New-TestEntry {
        param([string]$Action, [string]$ShortName)

        return [PSCustomObject]@{
            Action    = $Action
            ShortName = $ShortName
            Name      = $ShortName
            IsLegacy  = $false
        }
    }

    It "依存先が失敗したら依存元をスキップする" {
        $installDir = New-TestDirectory
        try {
            $global:DevbinTestFailShortName = "base"
            InModuleScope Devbin {
                Mock Install-Component { return ($ShortName -ne $global:DevbinTestFailShortName) }
            }

            $plan = New-TestChangePlan -Install @(
                (New-TestEntry -Action "Install" -ShortName "base"),
                (New-TestEntry -Action "Install" -ShortName "mid")
            )
            $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $packages `
                -InstallDir $installDir -ScriptDir (Get-DevbinSubscriptsDir) -Manifest (New-TestManifest)

            $outcome.Success | Should Be $false
            $outcome.Results[0].Status | Should Be "Failed"
            $outcome.Results[1].Status | Should Be "Skipped"
            $outcome.Results[1].Message | Should Match "base"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "依存先の修復失敗後は新規導入も再導入も実行しない" {
        $installDir = New-TestDirectory
        try {
            InModuleScope Devbin {
                Mock Install-Component { throw "依存先の失敗後に導入してはいけません" }
                Mock Update-Component {
                    if ($ShortName -ne "base") { throw "依存先の失敗後に再導入してはいけません" }
                    return $false
                }
            }
            foreach ($action in @("Install", "Reinstall")) {
                $plan = New-TestChangePlan -Reinstall @((New-TestEntry -Action "Reinstall" -ShortName "base"))
                $plan.$action += New-TestEntry -Action $action -ShortName "mid"
                $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $packages `
                    -InstallDir $installDir -ScriptDir (Get-DevbinSubscriptsDir) -Manifest (New-TestManifest)
                $outcome.Success | Should Be $false
                $outcome.Results.Count | Should Be 2
                $outcome.Results[0].ShortName | Should Be "base"
                $outcome.Results[0].Status | Should Be "Failed"
                $outcome.Results[1].Status | Should Be "Skipped"
            }
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "成功すると操作ごとにマニフェストを保存する" {
        $installDir = New-TestDirectory
        try {
            InModuleScope Devbin {
                Mock Install-Component {
                    Add-ComponentToManifest -Manifest $Manifest -ShortName $ShortName `
                        -Version "1.0.0" -ArchiveFile "(test)" -Files @() -PathDirs @()
                    return $true
                }
            }

            $manifest = New-TestManifest
            $plan = New-TestChangePlan -Install @((New-TestEntry -Action "Install" -ShortName "base"))
            $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $packages `
                -InstallDir $installDir -ScriptDir (Get-DevbinSubscriptsDir) -Manifest $manifest

            $outcome.Success | Should Be $true
            $outcome.Results[0].Status | Should Be "Installed"

            $saved = Read-Manifest -InstallDir $installDir
            $saved.components.ContainsKey("base") | Should Be $true
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "マニフェストを保存できなければ適用を中止する" {
        $root = New-TestDirectory
        try {
            InModuleScope Devbin {
                Mock Install-Component { return $true }
            }

            $installDir = Join-Path $root "no\such\place"
            $plan = New-TestChangePlan -Install @(
                (New-TestEntry -Action "Install" -ShortName "base"),
                (New-TestEntry -Action "Install" -ShortName "mid")
            )
            $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $packages `
                -InstallDir $installDir -ScriptDir (Get-DevbinSubscriptsDir) -Manifest (New-TestManifest)

            $outcome.Aborted | Should Be $true
            $outcome.Results.Count | Should Be 1
            $outcome.Results[0].Status | Should Be "Aborted"
        } finally {
            Remove-TestDirectory -Path $root
        }
    }

    It "再インストールは失敗してもマニフェストを保存する" {
        $installDir = New-TestDirectory
        try {
            InModuleScope Devbin {
                Mock Update-Component {
                    # 実際の Update-Component 処理は失敗時にもマニフェストから対象を除外します。
                    Remove-ComponentFromManifest -Manifest $Manifest -ShortName $ShortName
                    return $false
                }
            }

            $manifest = New-TestManifest -Components @{ base = (New-TestManifestEntry) }
            $plan = New-TestChangePlan -Reinstall @((New-TestEntry -Action "Reinstall" -ShortName "base"))
            $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $packages `
                -InstallDir $installDir -ScriptDir (Get-DevbinSubscriptsDir) -Manifest $manifest

            $outcome.Results[0].Status | Should Be "Failed"

            $saved = Read-Manifest -InstallDir $installDir
            $saved.components.ContainsKey("base") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "New-ComponentChangePlan の廃止した部品" {

    $packages = @(
        (New-TestPackage -ShortName "lib-new" -Extra @{ Hidden = $true } -DetectFiles @("lib.dll")),
        (New-TestPackage -ShortName "app" -DependsOn @("lib-new"))
    )

    It "導入の記録にあり、定義にない部品を Retire とし、記録にある短い名前で示す" {
        $state = New-TestPlanState -Packages @((New-TestPackage -ShortName "app")) -Checked @{ app = $true } -Statuses @{ app = "Installed" } `
            -Manifest (New-TestManifest -Components @{ app = (New-TestManifestEntry); old = (New-TestManifestEntry) })
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $true
        $plan.IsEmpty | Should Be $false
        (@($plan.Retire | ForEach-Object { "$($_.Action):$($_.ShortName):$($_.Name)" }) -join ",") | Should Be "Retire:old:old"
        (@($plan.Install) + @($plan.Reinstall) + @($plan.Uninstall) + @($plan.Forget)).Count | Should Be 0
    }

    It "廃止した部品と同じファイルを持つ、表示しない依存部品を導入する" {
        $installDir = New-TestDirectory
        try {
            New-Item -ItemType File -Path (Join-Path $installDir "lib.dll") -Force | Out-Null
            $state = New-TestPlanState -Packages $packages -Checked @{ app = $true } -Statuses @{ app = "Installed" } `
                -Manifest (New-TestManifest -Components @{ app = (New-TestManifestEntry); "lib-old" = (New-TestManifestEntry -Files @("lib.dll")) })
            $plan = New-ComponentChangePlan -Packages $state.Packages -Items $state.Items -Checked $state.Checked -Reinstall $state.Reinstall `
                -Statuses $state.Statuses -Manifest $state.Manifest -InstallDir $installDir -PackagesDir $installDir

            (@($plan.Retire | ForEach-Object { $_.ShortName }) -join ",") | Should Be "lib-old"
            (@($plan.Install | ForEach-Object { $_.ShortName }) -join ",") | Should Be "lib-new"
            @($plan.Reinstall).Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }
}

Describe "New-ComponentChangePlan の表示しない依存部品" {

    # 依存元 (app) は Installed のまま変更せず、依存先 (lib) の状態だけを変えて計画を作成します。
    function Get-TestHiddenPlan {
        param([string]$InstalledVersion, [bool]$FileExists, [switch]$Unregistered)

        $installDir = New-TestDirectory
        try {
            if ($FileExists) { New-Item -ItemType File -Path (Join-Path $installDir "lib.dll") -Force | Out-Null }
            $packages = @(
                (New-TestPackage -ShortName "lib" -Version "2.0.0" -DetectFiles @("lib.dll") -Extra @{ Hidden = $true }),
                (New-TestPackage -ShortName "app" -DependsOn @("lib"))
            )
            $components = @{ app = (New-TestManifestEntry) }
            if (-not $Unregistered) { $components["lib"] = New-TestManifestEntry -Version $InstalledVersion -Files @("lib.dll") }
            $state = New-TestPlanState -Packages $packages -Checked @{ app = $true } -Statuses @{ app = "Installed" } -Manifest (New-TestManifest -Components $components)
            return New-ComponentChangePlan -Packages $state.Packages -Items $state.Items -Checked $state.Checked -Reinstall $state.Reinstall `
                -Statuses $state.Statuses -Manifest $state.Manifest -InstallDir $installDir -PackagesDir $installDir
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    function Get-TestPlanSummary {
        param([PSCustomObject]$Plan)
        return (@("Retire", "Install", "Reinstall", "Uninstall", "Forget") | ForEach-Object {
            $action = $_
            $Plan.$action | Where-Object { $_ } | ForEach-Object { "${action}:$($_.ShortName)" }
        }) -join ","
    }

    It "導入していなければインストールする" {
        Get-TestPlanSummary (Get-TestHiddenPlan -Unregistered -FileExists $false) | Should Be "Install:lib"
    }

    It "古ければ、依存元を更新しない場合も再インストールする" {
        Get-TestPlanSummary (Get-TestHiddenPlan -InstalledVersion "1.0.0" -FileExists $true) | Should Be "Reinstall:lib"
    }

    It "壊れていれば再インストールする" {
        Get-TestPlanSummary (Get-TestHiddenPlan -InstalledVersion "2.0.0" -FileExists $false) | Should Be "Reinstall:lib"
    }

    It "ファイルはあるが導入の記録がなければ再インストールする" {
        Get-TestPlanSummary (Get-TestHiddenPlan -Unregistered -FileExists $true) | Should Be "Reinstall:lib"
    }

    It "定義と同じか新しければ何もしない" {
        (Get-TestHiddenPlan -InstalledVersion "2.0.0" -FileExists $true).IsEmpty | Should Be $true
        (Get-TestHiddenPlan -InstalledVersion "3.0.0" -FileExists $true).IsEmpty | Should Be $true
    }

    It "どの部品からも使われなければ、依存元の後にアンインストールする" {
        $packages = @(
            (New-TestPackage -ShortName "base-lib" -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "lib" -DependsOn @("base-lib") -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "shared" -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "app" -DependsOn @("lib", "shared")),
            (New-TestPackage -ShortName "other" -DependsOn @("shared"))
        )
        $components = @{}
        foreach ($package in $packages) { $components[$package.ShortName] = New-TestManifestEntry }
        $state = New-TestPlanState -Packages $packages -Checked @{ other = $true } -Statuses @{ app = "Installed"; other = "Installed" } `
            -Manifest (New-TestManifest -Components $components)
        $state.Statuses["shared"] = "Installed"
        Get-TestPlanSummary (Invoke-TestPlan -State $state) | Should Be "Uninstall:app,Uninstall:lib,Uninstall:base-lib"
    }

    It "依存元がなく、登録だけが残った部品もアンインストールする" {
        $packages = @(
            (New-TestPackage -ShortName "lib" -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "app")
        )
        $state = New-TestPlanState -Packages $packages -Checked @{ app = $true } -Statuses @{ app = "Installed" } `
            -Manifest (New-TestManifest -Components @{ app = (New-TestManifestEntry); lib = (New-TestManifestEntry) })
        Get-TestPlanSummary (Invoke-TestPlan -State $state) | Should Be "Uninstall:lib"
    }

    It "一覧に表示していない部品の変更だけを数える" {
        $packages = @(
            (New-TestPackage -ShortName "lib" -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "unused" -Extra @{ Hidden = $true }),
            (New-TestPackage -ShortName "app" -DependsOn @("lib")),
            (New-TestPackage -ShortName "tool")
        )
        $state = New-TestPlanState -Packages $packages -Checked @{ app = $true; tool = $true } -Statuses @{ app = "Installed"; tool = "NotInstalled" } `
            -Manifest (New-TestManifest -Components @{ app = (New-TestManifestEntry); unused = (New-TestManifestEntry); old = (New-TestManifestEntry) })
        $state.Statuses["lib"] = "Updateable"
        $arguments = @{ Packages = $packages; Items = $state.Items; Checked = $state.Checked; Reinstall = $state.Reinstall; Statuses = $state.Statuses; InstallDir = "C:\nonexistent-devbin-test" }

        Get-UnlistedComponentChangeCount @arguments -Manifest $state.Manifest | Should Be 3
        $arguments.Statuses["lib"] = "Installed"
        Get-UnlistedComponentChangeCount @arguments -Manifest (New-TestManifest -Components @{ app = (New-TestManifestEntry); lib = (New-TestManifestEntry) }) | Should Be 0
    }
}

Describe "Invoke-ComponentChangePlan の廃止した部品" {

    # 配布物の準備は専用のテストで確かめるため、ここではすべてそろっているものとします。
    Mock Get-ChangePlanMissingSources -ModuleName Devbin { }

    $packages = @((New-TestPackage -ShortName "app"), (New-TestPackage -ShortName "extra"))

    function New-TestRetirePlan {
        $entry = { param($Action, $ShortName) [PSCustomObject]@{ Action = $Action; ShortName = $ShortName; Name = $ShortName; IsLegacy = $false } }
        return [PSCustomObject]@{
            Success = $true; Errors = @(); IsEmpty = $false
            Retire = @((& $entry "Retire" "old-a"), (& $entry "Retire" "old-b"))
            Install = @((& $entry "Install" "app"))
            Reinstall = @(); Uninstall = @((& $entry "Uninstall" "extra")); Forget = @()
        }
    }

    function Register-TestRetireMock {
        param([string]$FailShortName = "")

        $global:DevbinTestCalls = @()
        $global:DevbinTestFailShortName = $FailShortName
        Mock Remove-RetiredComponent -ModuleName Devbin {
            $global:DevbinTestCalls += "Retire:$ShortName"
            if ($ShortName -eq $global:DevbinTestFailShortName) { return $false }
            Remove-ComponentFromManifest -Manifest $Manifest -ShortName $ShortName
            return $true
        }
        Mock Install-Component -ModuleName Devbin { $global:DevbinTestCalls += "Install:$ShortName"; return $true }
        Mock Uninstall-Component -ModuleName Devbin { $global:DevbinTestCalls += "Uninstall:$ShortName"; return $true }
    }

    function Invoke-TestRetirePlan {
        param([string]$InstallDir, [hashtable]$Manifest)
        return Invoke-ComponentChangePlan -Plan (New-TestRetirePlan) -Packages $packages -InstallDir $InstallDir -ScriptDir $InstallDir -Manifest $Manifest
    }

    It "ほかの操作より先に削除し、ファイルの記録がない場合は登録だけを解除したことを示す" {
        $installDir = New-TestDirectory
        try {
            Register-TestRetireMock
            $manifest = New-TestManifest -Components @{ "old-a" = (New-TestManifestEntry -Files @("a.dll")); "old-b" = (New-TestManifestEntry) }
            $outcome = Invoke-TestRetirePlan -InstallDir $installDir -Manifest $manifest

            ($global:DevbinTestCalls -join ",") | Should Be "Retire:old-a,Retire:old-b,Install:app,Uninstall:extra"
            $outcome.Success | Should Be $true
            $outcome.Results[0].Status | Should Be "Retired"
            $outcome.Results[0].Message | Should Be ""
            $outcome.Results[1].Status | Should Be "Retired"
            $outcome.Results[1].Message | Should Be "登録だけを解除しました。ファイルの記録がないため、本体が残っている場合があります"
            (Read-Manifest -InstallDir $installDir).components.Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "削除できなければ、以降の操作を行わずに中止する" {
        $installDir = New-TestDirectory
        try {
            Register-TestRetireMock -FailShortName "old-b"
            $manifest = New-TestManifest -Components @{ "old-a" = (New-TestManifestEntry -Files @("a.dll")); "old-b" = (New-TestManifestEntry -Files @("b.dll")) }
            $outcome = Invoke-TestRetirePlan -InstallDir $installDir -Manifest $manifest

            ($global:DevbinTestCalls -join ",") | Should Be "Retire:old-a,Retire:old-b"
            $outcome.Success | Should Be $false
            $outcome.Aborted | Should Be $true
            $outcome.Results[1].Status | Should Be "Failed"
            $outcome.Results[1].Message | Should Be "ファイルを削除できませんでした。このフォルダーのツールを終了してから、もう一度適用してください"
            # 完了した分だけが保存され、失敗した部品の記録は残ります。
            (@((Read-Manifest -InstallDir $installDir).components.Keys) -join ",") | Should Be "old-b"
        } finally {
            Remove-TestDirectory -Path $installDir
        }
    }

    It "導入の記録を保存できなければ、以降の操作を行わずに中止する" {
        $root = New-TestDirectory
        try {
            Register-TestRetireMock
            $manifest = New-TestManifest -Components @{ "old-a" = (New-TestManifestEntry); "old-b" = (New-TestManifestEntry) }
            $outcome = Invoke-TestRetirePlan -InstallDir (Join-Path $root "no\such\place") -Manifest $manifest

            ($global:DevbinTestCalls -join ",") | Should Be "Retire:old-a"
            $outcome.Aborted | Should Be $true
            $outcome.Results[0].Status | Should Be "Aborted"
        } finally {
            Remove-TestDirectory -Path $root
            Remove-Variable -Name DevbinTestCalls, DevbinTestFailShortName -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe "Invoke-ComponentChangePlan の変更を始める前の確認" {

    # 廃止した部品 old、更新する部品 app、選択を外した部品 extra、変更しない部品 keep を導入した環境を作ります。
    function New-TestPreflightFixture {
        $root = New-TestDirectory
        $installDir = Join-Path $root "bin"
        foreach ($relative in @("old.dll", "shared.dll", "app\bin\app.exe", "app\share\data.txt", "extra.exe", "extra.exe.old-1", "keep.exe", "npm-old.js")) {
            New-Item -ItemType File -Path (Join-Path $installDir $relative) -Force | Out-Null
        }
        $packages = @(
            (New-TestPackage -ShortName "app" -DependsOn @("lib") -DetectFiles @("app\bin\app.exe") -Extra @{ TargetDirectory = "app"; DownloadUrl = "https://example.invalid/app-1.0.0.zip" }),
            (New-TestPackage -ShortName "lib" -Extra @{ Hidden = $true; DownloadUrl = "https://example.invalid/lib-1.0.0.zip" }),
            (New-TestPackage -ShortName "extra" -DetectFiles @("extra.exe") -Extra @{ CleanupPatterns = @("extra.exe.old-*") }),
            (New-TestPackage -ShortName "keep" -DetectFiles @("keep.exe"))
        )
        $manifest = New-TestManifest -Components @{
            old   = (New-TestManifestEntry -Files @("old.dll", "shared.dll"))
            npm   = (New-TestManifestEntry -ArchiveFile "(npm install -g)" -Files @("npm-old.js"))
            app   = (New-TestManifestEntry -Version "0.9.0" -Files @("app"))
            extra = (New-TestManifestEntry -Files @("extra.exe"))
            keep  = (New-TestManifestEntry -Files @("keep.exe", "shared.dll"))
        }
        Write-Manifest -InstallDir $installDir -Manifest $manifest | Out-Null
        $entry = { param($Action, $ShortName) [PSCustomObject]@{ Action = $Action; ShortName = $ShortName; Name = $ShortName.ToUpperInvariant(); IsLegacy = $false } }
        return [PSCustomObject]@{
            Root = $root; InstallDir = $installDir; Packages = $packages; Manifest = $manifest
            Plan = [PSCustomObject]@{
                Success = $true; Errors = @(); IsEmpty = $false
                Retire = @((& $entry "Retire" "npm"), (& $entry "Retire" "old")); Install = @((& $entry "Install" "lib")); Reinstall = @((& $entry "Reinstall" "app"))
                Uninstall = @((& $entry "Uninstall" "extra")); Forget = @()
            }
        }
    }

    function Get-TestTreeState {
        param([string]$Path)
        return (@(Get-ChildItem -LiteralPath $Path -Recurse -File -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)|$((Get-FileHash -LiteralPath $_.FullName).Hash)" }) -join "`n")
    }

    function Invoke-TestPreflightPlan {
        param([PSCustomObject]$Fixture)
        return Invoke-ComponentChangePlan -Plan $Fixture.Plan -Packages $Fixture.Packages -InstallDir $Fixture.InstallDir `
            -ScriptDir (Join-Path $Fixture.Root "subscripts") -Manifest $Fixture.Manifest
    }

    # モジュールが公開していない関数を呼び出します。
    function Invoke-TestInternalFunction {
        param([string]$Name, [hashtable]$Parameters)
        return & (Get-Module Devbin) { param($Name, $Parameters) & $Name @Parameters } $Name $Parameters
    }

    function Get-TestItemText {
        param([array]$Items)
        return ($Items | ForEach-Object { "$($_.Name)=$($_.Item -replace '\\', '/')" } | Join-SortedText)
    }

    Context "使用中のファイル" {
        It "廃止、再インストール、選択を外した部品の使用中のファイルをすべて返し、何も変えない" {
            $fixture = New-TestPreflightFixture
            try {
                Mock Get-ChangePlanMissingSources -ModuleName Devbin { }
                Mock Test-FileInUse -ModuleName Devbin { return $true }
                Mock Remove-RetiredComponent -ModuleName Devbin { throw "変更を始めてはいけません" }
                $before = Get-TestTreeState -Path $fixture.InstallDir

                $outcome = Invoke-TestPreflightPlan -Fixture $fixture

                $outcome.Success | Should Be $false
                $outcome.Aborted | Should Be $true
                $outcome.NotStarted | Should Be $true
                @($outcome.Results).Count | Should Be 0
                # フォルダーごと削除する部品は中のファイル、CleanupPatterns のファイルも含みます。
                # 変更しない部品と共有するファイル (shared.dll) と、npm で導入した部品は含みません。
                Get-TestItemText -Items $outcome.FilesInUse |
                    Should Be "APP=app/bin/app.exe,APP=app/share/data.txt,EXTRA=extra.exe,EXTRA=extra.exe.old-1,OLD=old.dll"
                Get-TestTreeState -Path $fixture.InstallDir | Should Be $before
                $fixture.Manifest.components.Count | Should Be 5
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "計画の中の部品どうしの共有" {
        It "変更する部品どうしだけが共有するファイルも確かめる" {
            $fixture = New-TestPreflightFixture
            try {
                Mock Test-FileInUse -ModuleName Devbin { return ($Path -match "shared\.dll$") }
                $fixture.Manifest.components["keep"].files = @("keep.exe")
                $fixture.Manifest.components["extra"].files = @("extra.exe", "shared.dll")

                $items = @(Invoke-TestInternalFunction -Name "Get-ChangePlanFilesInUse" -Parameters @{ Plan = $fixture.Plan; Packages = $fixture.Packages; InstallDir = $fixture.InstallDir; Manifest = $fixture.Manifest })
                Get-TestItemText -Items $items | Should Be "OLD=shared.dll"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "途中で止まった部品" {
        It "記録にないファイルは削除しないため、確かめない" {
            $fixture = New-TestPreflightFixture
            try {
                Mock Test-FileInUse -ModuleName Devbin { return ($Path -match "app\.exe$") }
                $parameters = @{ Plan = $fixture.Plan; Packages = $fixture.Packages; InstallDir = $fixture.InstallDir; Manifest = $fixture.Manifest }
                $fixture.Manifest.components["app"].files = @()

                $items = @(Invoke-TestInternalFunction -Name "Get-ChangePlanFilesInUse" -Parameters $parameters)
                Get-TestItemText -Items $items | Should Be "APP=app/bin/app.exe"

                $fixture.Manifest.components["app"].inProgress = $true
                @(Invoke-TestInternalFunction -Name "Get-ChangePlanFilesInUse" -Parameters $parameters).Count | Should Be 0
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "調べられないもの" {
        Mock Get-ChangePlanMissingSources -ModuleName Devbin { }
        Mock Test-FileInUse -ModuleName Devbin { return $false }

        It "中を調べられないフォルダーがあれば、場所を示し、何も変えない" {
            $fixture = New-TestPreflightFixture
            try {
                Mock Get-DirectoryTreeEntries -ModuleName Devbin { throw "$Path (拒否)" }
                $before = Get-TestTreeState -Path $fixture.InstallDir
                $outcome = Invoke-TestPreflightPlan -Fixture $fixture
                $outcome.NotStarted | Should Be $true
                (@($outcome.FilesInUse | ForEach-Object { "$($_.Name)=$($_.Unchecked)=$($_.Item -match 'app \(拒否\)$')" }) -join ",") | Should Be "APP=True=True"
                Get-TestTreeState -Path $fixture.InstallDir | Should Be $before
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "調べられない、ほかの部品と共有するフォルダー" {
        Mock Test-FileInUse -ModuleName Devbin { return $false }
        Mock Get-DirectoryTreeEntries -ModuleName Devbin { throw "$Path (拒否)" }

        It "廃止した部品の削除の対象を求められなければ、場所を示す" {
            $fixture = New-TestPreflightFixture
            try {
                foreach ($file in @("shared\old.dll", "shared\keep.dll")) { New-Item -ItemType File -Path (Join-Path $fixture.InstallDir $file) -Force | Out-Null }
                $manifest = New-TestManifest -Components @{ gone = (New-TestManifestEntry -Files @("shared")); keep = (New-TestManifestEntry -Files @("shared\keep.dll")) }
                $fixture.Plan.Retire = @([PSCustomObject]@{ Action = "Retire"; ShortName = "gone"; Name = "GONE" })
                $fixture.Plan.Reinstall = @()
                $items = @(Invoke-TestInternalFunction -Name "Get-ChangePlanFilesInUse" -Parameters @{ Plan = $fixture.Plan; Packages = @(New-TestPackage -ShortName "keep"); InstallDir = $fixture.InstallDir; Manifest = $manifest })
                (@($items | ForEach-Object { "$($_.Name)=$($_.Unchecked)=$($_.Item -match 'shared \(拒否\)$')" }) -join ",") | Should Be "GONE=True=True"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "bin の外へ導入する部品" {
        It "公式の導入先のファイルも、導入先からの相対パスで返す" {
            $homeDir = New-TestDirectory
            $fixture = New-TestPreflightFixture
            try {
                $global:DevbinTestHomeDir = $homeDir
                Mock Get-DevbinHomeDirectory -ModuleName Devbin { $global:DevbinTestHomeDir }
                Mock Test-FileInUse -ModuleName Devbin { return $true }
                foreach ($relative in @(".local\bin\extra.exe", ".local\bin\other.exe")) {
                    New-Item -ItemType File -Path (Join-Path $homeDir $relative) -Force | Out-Null
                }
                $package = New-TestPackage -ShortName "extra" -DetectFiles @(".local\bin\extra.exe") -Extra @{ InstallRoot = "Home" }
                $fixture.Plan.Retire = @()
                $fixture.Plan.Reinstall = @()

                $items = @(Invoke-TestInternalFunction -Name "Get-ChangePlanFilesInUse" -Parameters @{ Plan = $fixture.Plan; Packages = @($package); InstallDir = $fixture.InstallDir; Manifest = $fixture.Manifest })
                Get-TestItemText -Items $items | Should Be "EXTRA=.local/bin/extra.exe"
            } finally {
                Remove-Variable -Name DevbinTestHomeDir -Scope Global -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $homeDir
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "配布物の不足" {
        It "OFFLINE がある場合も取得に失敗した場合も、不足をすべて返し、使用中の確認より先に、何も変えずに終わる" {
            foreach ($offline in @($true, $false)) {
                $fixture = New-TestPreflightFixture
                try {
                    Mock Test-FileInUse -ModuleName Devbin { throw "配布物の確認が先です" }
                    Mock Remove-RetiredComponent -ModuleName Devbin { throw "変更を始めてはいけません" }
                    Mock Invoke-PackageAcquisition -ModuleName Devbin { [PSCustomObject]@{ Success = $false; Messages = @("取得できません"); FailedShortNames = @() } }
                    $packagesDir = Join-Path $fixture.Root "packages"
                    New-Item -ItemType Directory -Path $packagesDir -Force | Out-Null
                    if ($offline) { New-Item -ItemType File -Path (Join-Path $packagesDir "OFFLINE") -Force | Out-Null }
                    $before = Get-TestTreeState -Path $fixture.InstallDir

                    $outcome = Invoke-TestPreflightPlan -Fixture $fixture

                    $outcome.NotStarted | Should Be $true
                    @($outcome.Results).Count | Should Be 0
                    # 画面に表示しない依存部品 (lib) も含みます。
                    Get-TestItemText -Items $outcome.MissingSources | Should Be "app=app-1.0.0.zip,lib=lib-1.0.0.zip"
                    Get-TestTreeState -Path $fixture.InstallDir | Should Be $before
                    Assert-MockCalled Invoke-PackageAcquisition -ModuleName Devbin -Scope It -Times $(if ($offline) { 0 } else { 2 }) -Exactly
                } finally {
                    Remove-TestDirectory -Path $fixture.Root
                }
            }
        }
    }

    Context "配布物の取得" {
        It "不足している配布物を取得できれば、不足として返さない" {
            $fixture = New-TestPreflightFixture
            try {
                $global:DevbinTestPackagesDir = Join-Path $fixture.Root "packages"
                New-Item -ItemType Directory -Path $global:DevbinTestPackagesDir -Force | Out-Null
                Mock Invoke-PackageAcquisition -ModuleName Devbin {
                    foreach ($name in $ShortNames) { New-Item -ItemType File -Path (Join-Path $global:DevbinTestPackagesDir "$name-1.0.0.zip") -Force | Out-Null }
                    [PSCustomObject]@{ Success = $true; Messages = @(); FailedShortNames = @() }
                }
                @(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters @{
                    ShortNames = @("lib", "app"); Packages = $fixture.Packages; InstallDir = $fixture.InstallDir; ScriptDir = (Join-Path $fixture.Root "subscripts")
                }).Count | Should Be 0
            } finally {
                Remove-Variable -Name DevbinTestPackagesDir -Scope Global -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "導入済みの、packages のファイルを使う依存部品" {
        It "計画に入らなくても、不足を確かめる。依存元が計画になければ確かめない" {
            $root = New-TestDirectory
            try {
                $packages = @(
                    (New-TestPackage -ShortName "get-pip" -Extra @{ ExtractStrategy = "CopyToPackages"; Hidden = $true; DownloadUrl = "https://example.invalid/pip-1.0.0.tar.gz" }),
                    (New-TestPackage -ShortName "python" -DependsOn @("get-pip")),
                    (New-TestPackage -ShortName "pip-tool" -DependsOn @("python") -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "pip-tool" })
                )
                New-Item -ItemType File -Path (Join-Path $root "packages\python.zip") -Force | Out-Null
                Mock Invoke-PackageAcquisition -ModuleName Devbin { [PSCustomObject]@{ Success = $false; Messages = @(); FailedShortNames = @() } }
                $parameters = @{ ShortNames = @("python"); Packages = $packages; InstallDir = (Join-Path $root "bin"); ScriptDir = (Join-Path $root "subscripts") }

                Get-TestItemText -Items @(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters $parameters) | Should Be "get-pip=pip-1.0.0.tar.gz"
                $parameters.ShortNames = @("get-pip", "python")
                Get-TestItemText -Items @(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters $parameters) | Should Be "get-pip=pip-1.0.0.tar.gz"
                $parameters.ShortNames = @("pip-tool")
                (@(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters $parameters | ForEach-Object { $_.ShortName }) -join ",") | Should Be "pip-tool"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }

    Context "配布物の種類" {
        It "npm、pip、Python の初期設定、Visual Studio Build Tools の配布物も確かめる" {
            $root = New-TestDirectory
            try {
                $packages = @(
                    (New-TestPackage -ShortName "npm-tool" -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = "npm-tool" }),
                    (New-TestPackage -ShortName "pip-tool" -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "pip-tool" }),
                    (New-TestPackage -ShortName "get-pip" -Extra @{ ExtractStrategy = "CopyToPackages"; DownloadUrl = "https://example.invalid/pip-1.0.0.tar.gz" }),
                    (New-TestPackage -ShortName "vsbt" -Extra @{ ExtractStrategy = "VSBuildTools" })
                )
                Mock Invoke-PackageAcquisition -ModuleName Devbin { [PSCustomObject]@{ Success = $false; Messages = @(); FailedShortNames = @() } }
                $parameters = @{ ShortNames = @("npm-tool", "pip-tool", "get-pip", "vsbt"); Packages = $packages; InstallDir = (Join-Path $root "bin"); ScriptDir = (Join-Path $root "subscripts") }

                $missing = @(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters $parameters)
                (@($missing | ForEach-Object { $_.ShortName }) -join ",") | Should Be "npm-tool,pip-tool,get-pip,vsbt"
                $missing[0].Item | Should Match "導入済みの npm が必要です"
                $missing[1].Item | Should Match "^pip-tool==1\.0\.0 の wheel .*導入済みの Python が必要です"
                $missing[2].Item | Should Be "pip-1.0.0.tar.gz"

                # オンラインの VSBuildTools は、ファイルがあっても取得処理で照合し、失敗すれば不足として扱います。
                foreach ($relative in @("channel_release.json", "manifest_release.json", "x64\payload.msi")) {
                    New-Item -ItemType File -Path (Join-Path $root "packages\vsbt\$relative") -Force | Out-Null
                }
                $parameters.ShortNames = @("vsbt")
                @(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters $parameters)[0].Item | Should Be "配布物の取得に失敗しました"

                # オフラインでは取得処理を呼ばず、Python の初期設定に必要な wheel も確かめます。
                New-Item -ItemType File -Path (Join-Path $root "packages\OFFLINE") -Force | Out-Null
                @(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters $parameters).Count | Should Be 0
                New-Item -ItemType File -Path (Join-Path $root "packages\pip-1.0.0.tar.gz") -Force | Out-Null
                $parameters.ShortNames = @("get-pip")
                (@(Invoke-TestInternalFunction -Name "Get-ChangePlanMissingSources" -Parameters $parameters | ForEach-Object { $_.Item }) -join ",") | Should Match "wheel \(pip-packages\)"
            } finally {
                Remove-TestDirectory -Path $root
            }
        }
    }
}

Describe "Invoke-ComponentChangePlan の変更を始めた後の削除の失敗" {

    Mock Get-ChangePlanMissingSources -ModuleName Devbin { }
    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Install-Component -ModuleName Devbin {
        New-Item -ItemType File -Path (Join-Path $InstallDir "app\bin\app.exe") -Force | Out-Null
        Add-ComponentToManifest -Manifest $Manifest -ShortName $ShortName -Version "1.0.0" -ArchiveFile "(test)" -Files @("app") -PathDirs @()
        return $true
    }

    # 確認の後に使われ始めたファイルを再現します。$global:DevbinTestLockedName に一致するパスは削除できません。
    Mock Remove-ComponentPath -ModuleName Devbin {
        if (-not (Test-Path -LiteralPath $Path)) { return $true }
        if ($global:DevbinTestLockedName -and $Path -match $global:DevbinTestLockedName) { return $false }
        Remove-Item -LiteralPath $Path -Recurse -Force
        return $true
    }

    function New-TestRemovalFixture {
        $installDir = New-TestDirectory
        foreach ($relative in @("app\bin\app.exe", "app\share\data.txt", "extra.exe", "extra.dll")) {
            New-Item -ItemType File -Path (Join-Path $installDir $relative) -Force | Out-Null
        }
        $packages = @(
            (New-TestPackage -ShortName "app" -DetectFiles @("app\bin\app.exe") -Extra @{ TargetDirectory = "app" }),
            (New-TestPackage -ShortName "extra" -DetectFiles @("extra.exe"))
        )
        $manifest = New-TestManifest -Components @{
            app   = (New-TestManifestEntry -Version "1.0.0" -Files @("app"))
            extra = (New-TestManifestEntry -Files @("extra.exe", "extra.dll"))
        }
        Write-Manifest -InstallDir $installDir -Manifest $manifest | Out-Null
        return @{ InstallDir = $installDir; Packages = $packages; Manifest = $manifest }
    }

    It "再インストールで削除できなければ、記録を残して中止し、画面を開き直しても更新の対象に選ばれる" {
        $fixture = New-TestRemovalFixture
        try {
            $global:DevbinTestLockedName = "app$"
            $state = New-TestMenuState -Fixture $fixture
            $state.Reinstall["app"] = $true
            $state.Checked["extra"] = $false

            $outcome = Invoke-TestMenuApply -State $state
            $outcome.Success | Should Be $false
            $outcome.Aborted | Should Be $true
            # 以降の操作 (extra のアンインストール) は行いません。
            @($outcome.Results).Count | Should Be 1
            $outcome.Results[0].Status | Should Be "Failed"
            $outcome.Results[0].Message | Should Be "ファイルを削除できませんでした。このフォルダーのツールを終了してから、もう一度適用してください"
            Assert-MockCalled Install-Component -ModuleName Devbin -Scope It -Times 0 -Exactly
            (Read-Manifest -InstallDir $fixture.InstallDir).components.ContainsKey("app") | Should Be $true
            $state.Reinstall["app"] | Should Be $true

            # 途中まで削除した部品は導入済みと判定されず、開き直した画面でも再インストールの対象になります。
            $fixture.Manifest = Read-Manifest -InstallDir $fixture.InstallDir
            $state = New-TestMenuState -Fixture $fixture
            $state.Statuses["app"] | Should Be "Broken"
            $state.Checked["app"] | Should Be $true

            $global:DevbinTestLockedName = ""
            $outcome = Invoke-TestMenuApply -State $state
            $outcome.Success | Should Be $true
            $outcome.Results[0].Status | Should Be "Reinstalled"
            $state.Statuses["app"] | Should Be "Installed"
            Test-Path (Join-Path $fixture.InstallDir "app\share\data.txt") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    It "選択を外した部品を削除できなければ、記録を残して中止し、適用し直すと削除が終わる" {
        $fixture = New-TestRemovalFixture
        try {
            $global:DevbinTestLockedName = "extra\.dll$"
            $state = New-TestMenuState -Fixture $fixture
            $state.Checked["extra"] = $false

            $outcome = Invoke-TestMenuApply -State $state
            $outcome.Aborted | Should Be $true
            $outcome.Results[0].Status | Should Be "Failed"
            $outcome.Results[0].Message | Should Match "^ファイルを削除できませんでした"
            (Read-Manifest -InstallDir $fixture.InstallDir).components.ContainsKey("extra") | Should Be $true
            $state.Statuses["extra"] | Should Be "Broken"
            $state.Checked["extra"] | Should Be $false

            $global:DevbinTestLockedName = ""
            $outcome = Invoke-TestMenuApply -State $state
            $outcome.Success | Should Be $true
            $outcome.Results[0].Status | Should Be "Uninstalled"
            Test-Path (Join-Path $fixture.InstallDir "extra.dll") | Should Be $false
            Test-Path (Join-Path $fixture.InstallDir "extra.exe") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    It "記録のないレガシーの部品を削除できなければ、消すファイルの記録を残し、適用し直すと削除が終わる" {
        $fixture = New-TestRemovalFixture
        try {
            $global:DevbinTestLockedName = "extra\.exe$"
            $fixture.Manifest.components.Remove("extra")
            $state = New-TestMenuState -Fixture $fixture
            $state.Statuses["extra"] | Should Be "Legacy"
            $state.Checked["extra"] = $false

            $outcome = Invoke-TestMenuApply -State $state
            $outcome.Aborted | Should Be $true
            $outcome.NotStarted | Should BeNullOrEmpty
            ((Read-Manifest -InstallDir $fixture.InstallDir).components["extra"].files -join ",") | Should Be "extra.exe"
            $state.Statuses["extra"] | Should Be "Broken"
            $state.Checked["extra"] | Should Be $false

            $global:DevbinTestLockedName = ""
            (Invoke-TestMenuApply -State $state).Results[0].Status | Should Be "Uninstalled"
            Test-Path (Join-Path $fixture.InstallDir "extra.exe") | Should Be $false
        } finally {
            Remove-TestDirectory -Path $fixture.InstallDir
        }
    }

    Context "変更を始めずに終わった場合" {
        It "利用者の選択を残す" {
            $fixture = New-TestRemovalFixture
            try {
                Mock Test-FileInUse -ModuleName Devbin { return $true }
                # extra は登録だけの解除 (Broken の選択解除)、app は同じ版の再インストール、fresh は新規のインストールです。
                Remove-Item -LiteralPath (Join-Path $fixture.InstallDir "extra.exe")
                $fixture.Packages += New-TestPackage -ShortName "fresh" -DetectFiles @("fresh.exe")
                $state = New-TestMenuState -Fixture $fixture
                $state.Reinstall["app"] = $true
                $state.Checked["extra"] = $false
                $state.Checked["fresh"] = $true

                (Invoke-TestMenuApply -State $state).NotStarted | Should Be $true
                $state.Reinstall["app"] | Should Be $true
                $state.Checked["extra"] | Should Be $false
                $state.Checked["fresh"] | Should Be $true
                $state.Reinstall["fresh"] | Should Be $false
            } finally {
                Remove-TestDirectory -Path $fixture.InstallDir
                Remove-Variable -Name DevbinTestLockedName, DevbinTestState, DevbinTestFixture -Scope Global -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe "Invoke-ComponentChangePlan の Node.js か Python を初めて導入する場合の例外" {

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }
    # 実行する PC に入っている npm と Python を使わず、導入先のものは、置かれたファイルから使えるかを判定します。
    Mock Test-NpmCommand -ModuleName Devbin { return ($NpmCommandPath -ne "npm.cmd" -and (Test-Path $NpmCommandPath) -and -not (Test-Path "$NpmCommandPath.partial")) }
    Mock Test-PipCommand -ModuleName Devbin { return ($PythonCommandPath -ne "python.exe" -and (Test-Path $PythonCommandPath) -and -not (Test-Path (Join-Path (Split-Path $PythonCommandPath -Parent) "Lib\partial.py"))) }

    # 取得の処理の代わりに、呼ばれた時点の導入の状態を記録し、配布物を置きます。npm と pip の部品は、導入済みの npm と Python がなければ失敗します。
    Mock Invoke-PackageAcquisition -ModuleName Devbin {
        foreach ($name in $ShortNames) {
            $strategy = [string](Get-PackageByShortName -ShortName $name -Packages $Packages).ExtractStrategy
            # 使える npm と Python の本体と、途中のファイルだけが残っていることを示すファイルです。
            $tool, $partial = switch ($strategy) { "NpmInstall" { "npm.cmd", "npm.cmd.partial" } "PipInstall" { "python3\python.exe", "python3\Lib\partial.py" } default { "", "" } }
            $hasTool = (-not $tool) -or ((Test-Path (Join-Path $Context.InstallDir $tool)) -and -not (Test-Path (Join-Path $Context.InstallDir $partial)))
            $global:DevbinTestAcquisitions += "$name=$hasTool"
            if (-not $hasTool -or $global:DevbinTestFailNames -contains $name) { continue }
            $relative = switch ($strategy) { "NpmInstall" { "npm-packages\$name\ready" } "PipInstall" { "pip-packages\$($name -replace '-', '_')-1.0.0-py3-none-any.whl" } default { "$name-1.0.0.zip" } }
            New-Item -ItemType File -Path (Join-Path $Context.PackagesDir $relative) -Force | Out-Null
        }
        return [PSCustomObject]@{ Success = $true; Messages = @(); FailedShortNames = @() }
    }
    Mock Get-NpmCacheStatus -ModuleName Devbin {
        $isValid = Test-Path (Join-Path $PackagesDir "npm-packages\$($PackageConfig.ShortName)\ready")
        return [PSCustomObject]@{ IsValid = $isValid; Missing = @("cache"); Invalid = @() }
    }
    Mock Invoke-ExtractStrategy -ModuleName Devbin {
        $files = switch ([string]$PackageConfig.ShortName) {
            "nodejs" { @("node.exe", "npm.cmd") }
            "python" { @("python3\python.exe") }
            default { if ($PackageConfig.ExtractStrategy -eq "NpmInstall") { @("node_modules\$($PackageConfig.NpmPackage)\package.json") } else { @($PackageConfig.DetectFiles) } }
        }
        foreach ($file in $files) {
            New-Item -ItemType File -Path (Join-Path $BinDir $file) -Force | Out-Null
            if ($file -match "package\.json$") { Set-Content -Path (Join-Path $BinDir $file) -Value "{`"name`":`"$($PackageConfig.NpmPackage)`",`"version`":`"1.0.0`"}" }
        }
        if ($PackageConfig.ShortName -eq "python" -and $global:DevbinTestPipFails) {
            # python-setup.ps1 が、pip を導入できずに終わった状態です。
            New-Item -ItemType File -Path (Join-Path $BinDir "python3\Lib\partial.py") -Force | Out-Null
            $Outcome.FailureMessage = "導入後の設定のスクリプトが失敗しました"
            return $false
        }
        return $true
    }

    function New-TestFirstInstallFixture {
        param([switch]$Offline)
        $root = New-TestDirectory
        $installDir = Join-Path $root "bin"
        New-Item -ItemType Directory -Path $installDir, (Join-Path $root "packages") -Force | Out-Null
        if ($Offline) { New-Item -ItemType File -Path (Join-Path $root "packages\OFFLINE") -Force | Out-Null }
        $archive = { param($Name) "https://example.invalid/$Name-1.0.0.zip" }
        $npm = { param($Name, $DependsOn) New-TestPackage -ShortName $Name -DependsOn $DependsOn -Extra @{ ExtractStrategy = "NpmInstall"; NpmPackage = $Name } }
        $global:DevbinTestAcquisitions = @()
        $global:DevbinTestFailNames = @()
        $global:DevbinTestPipFails = $false
        return @{
            Root = $root; InstallDir = $installDir; Manifest = (New-TestManifest)
            Packages = @(
                (New-TestPackage -ShortName "nodejs" -DetectFiles @("node.exe") -Extra @{ DownloadUrl = (& $archive "nodejs") }),
                (New-TestPackage -ShortName "python" -DetectFiles @("python3\python.exe") -Extra @{ DownloadUrl = (& $archive "python"); TargetDirectory = "python3"; PostSetupScript = "python-setup.ps1" }),
                (& $npm "npm-a" @("nodejs")), (& $npm "npm-b" @("npm-a")), (& $npm "npm-c" @("nodejs")),
                (New-TestPackage -ShortName "pip-a" -DependsOn @("python") -DetectFiles @("pip-a.exe") -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "pip-a" })
            )
        }
    }

    function New-TestFirstInstallState {
        param([hashtable]$Fixture, [string[]]$Names)
        $state = New-TestMenuState -Fixture $Fixture
        foreach ($name in $Names) { $state.Checked[$name] = $true }
        return $state
    }

    function Get-TestResultText {
        param([PSCustomObject]$Outcome)
        return ($Outcome.Results | ForEach-Object { "$($_.Status):$($_.ShortName)" } | Join-SortedText)
    }

    $allNames = @("nodejs", "python", "npm-a", "npm-b", "npm-c", "pip-a")

    It "Node.js と Python を同じ計画で初めて導入する場合は、npm と pip の部品の配布物を導入の途中で取得する" {
        $fixture = New-TestFirstInstallFixture
        try {
            $state = New-TestFirstInstallState -Fixture $fixture -Names $allNames
            $outcome = Invoke-TestMenuApply -State $state

            $outcome.Success | Should Be $true
            Get-TestResultText -Outcome $outcome | Should Be "Installed:nodejs,Installed:npm-a,Installed:npm-b,Installed:npm-c,Installed:pip-a,Installed:python"
            # 本体のアーカイブは変更を始める前に、部品の配布物は本体の導入の後に 1 回だけ取得します。
            ($global:DevbinTestAcquisitions | Select-Object -First 2 | Join-SortedText) | Should Be "nodejs=True,python=True"
            ($global:DevbinTestAcquisitions | Select-Object -Skip 2 | Join-SortedText) | Should Be "npm-a=True,npm-b=True,npm-c=True,pip-a=True"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "途中の取得に失敗した部品と、それに依存する部品だけが失敗し、適用し直すと続きから導入できる" {
        $fixture = New-TestFirstInstallFixture
        try {
            $global:DevbinTestFailNames = @("npm-a")
            $state = New-TestFirstInstallState -Fixture $fixture -Names $allNames
            $outcome = Invoke-TestMenuApply -State $state

            $outcome.Success | Should Be $false
            Get-TestResultText -Outcome $outcome | Should Be "Failed:npm-a,Installed:nodejs,Installed:npm-c,Installed:pip-a,Installed:python,Skipped:npm-b"
            # 失敗した部品とスキップした部品の選択が残るため、選び直さずに適用できます。
            $state.Checked["npm-a"] | Should Be $true
            $state.Checked["npm-b"] | Should Be $true

            $global:DevbinTestFailNames = @()
            $outcome = Invoke-TestMenuApply -State $state
            $outcome.Success | Should Be $true
            Get-TestResultText -Outcome $outcome | Should Be "Installed:npm-a,Installed:npm-b"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "pip を導入できなければ Python の失敗とし、途中のファイルを残さず、適用し直すと Python から導入できる" {
        $fixture = New-TestFirstInstallFixture
        try {
            # 導入の前からある、Python の記録にないファイルは残します。
            $userFile = Join-Path $fixture.InstallDir "python3\user.txt"
            New-Item -ItemType File -Path $userFile -Force | Out-Null

            $global:DevbinTestPipFails = $true
            $state = New-TestFirstInstallState -Fixture $fixture -Names $allNames
            $outcome = Invoke-TestMenuApply -State $state

            Get-TestResultText -Outcome $outcome | Should Be "Failed:python,Installed:nodejs,Installed:npm-a,Installed:npm-b,Installed:npm-c,Skipped:pip-a"
            ($outcome.Results | Where-Object { $_.ShortName -eq "python" }).Message | Should Be "導入後の設定のスクリプトが失敗しました"
            (@(Get-ChildItem -LiteralPath (Join-Path $fixture.InstallDir "python3") -Recurse -File | ForEach-Object { $_.Name }) -join ",") | Should Be "user.txt"
            $state.Statuses["python"] | Should Be "Broken"

            # メニューを開き直して選んだ場合も、続きから導入できます。
            $global:DevbinTestPipFails = $false
            $outcome = Invoke-TestMenuApply -State (New-TestFirstInstallState -Fixture $fixture -Names @("python", "pip-a"))
            $outcome.Success | Should Be $true
            Get-TestResultText -Outcome $outcome | Should Be "Installed:pip-a,Reinstalled:python"
            Test-Path $userFile | Should Be $true
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "Python の再インストールで pip を導入できなければ、途中のファイルを残さず、適用し直すと導入できる" {
        $fixture = New-TestFirstInstallFixture
        try {
            $state = New-TestFirstInstallState -Fixture $fixture -Names @("python", "pip-a")
            (Invoke-TestMenuApply -State $state).Success | Should Be $true

            $global:DevbinTestPipFails = $true
            $state.Reinstall["python"] = $true
            $outcome = Invoke-TestMenuApply -State $state
            Get-TestResultText -Outcome $outcome | Should Be "Failed:python"
            ($outcome.Results | Select-Object -First 1).Message | Should Be "導入後の設定のスクリプトが失敗しました"
            $state.Statuses["python"] | Should Be "Broken"
            Test-Path (Join-Path $fixture.InstallDir "python3") | Should Be $false

            $global:DevbinTestPipFails = $false
            $outcome = Invoke-TestMenuApply -State $state
            Get-TestResultText -Outcome $outcome | Should Be "Reinstalled:python"
            $state.Statuses["python"] | Should Be "Installed"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "Python の本体だけがなくなった場合は、使えない pip の部品の配布物も途中で取得し、初期選択のまま適用すると直る" {
        $fixture = New-TestFirstInstallFixture
        try {
            # pip の部品のファイルは残っていますが、Python がないため使えません。
            $fixture.Packages = @($fixture.Packages | Where-Object { @("python", "pip-a") -contains $_.ShortName })
            $fixture.Packages[1].DetectFiles = @("python3\Scripts\pip-a.exe")
            foreach ($file in @("python3\python3.dll", "python3\Scripts\pip-a.exe")) { New-Item -ItemType File -Path (Join-Path $fixture.InstallDir $file) -Force | Out-Null }
            $fixture.Manifest = New-TestManifest -Components @{ python = (New-TestManifestEntry -Files @("python3")); "pip-a" = (New-TestManifestEntry -Files @("python3\Scripts\pip-a.exe")) }
            $state = New-TestMenuState -Fixture $fixture
            "$($state.Statuses['python']) $($state.Reinstall['python']) $($state.Statuses['pip-a'])" | Should Be "Broken True Installed"

            $outcome = Invoke-TestMenuApply -State $state
            Get-TestResultText -Outcome $outcome | Should Be "Reinstalled:pip-a,Reinstalled:python"
            ($global:DevbinTestAcquisitions -join ",") | Should Be "python=True,pip-a=True"
            "$($state.Statuses['python']) $($state.Statuses['pip-a'])" | Should Be "Installed Installed"
            foreach ($file in @("python3\python.exe", "python3\Scripts\pip-a.exe")) { Test-Path (Join-Path $fixture.InstallDir $file) | Should Be $true }
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    Context "置く先のフォルダーを調べられない場合" {
        # 削除するファイル (pip-a.exe) は調べられますが、置く先の python3 は調べられない状態です。
        Mock Get-DirectoryTreeEntries -ModuleName Devbin -ParameterFilter { $Path -match "python3$" } { throw "$Path\private (拒否)" }

        It "使えている pip の部品を消さずに、場所を示して止まる" {
            $fixture = New-TestFirstInstallFixture
            try {
                foreach ($file in @("python3\python.exe", "pip-a.exe", "packages\pip-packages\pip_a-1.0.0-py3-none-any.whl")) { New-Item -ItemType File -Path (Join-Path $fixture.InstallDir $file) -Force | Out-Null }
                $fixture.Manifest = New-TestManifest -Components @{ python = (New-TestManifestEntry -Files @("python3")); "pip-a" = (New-TestManifestEntry -Version "0.9.0" -Files @("pip-a.exe")) }
                $plan = [PSCustomObject]@{ Retire = @(); Install = @(); Uninstall = @(); Reinstall = @([PSCustomObject]@{ Action = "Reinstall"; ShortName = "pip-a"; Name = "PIP-A" }) }
                foreach ($action in @("Reinstall", "Install")) {
                    $items = @(& (Get-Module Devbin) { param($Plan, $Fixture) Get-ChangePlanFilesInUse -Plan $Plan -Packages $Fixture.Packages -InstallDir $Fixture.InstallDir -Manifest $Fixture.Manifest } $plan $fixture)
                    (@($items | ForEach-Object { "$($_.Name)=$($_.Unchecked)=$($_.Item -match 'private \(拒否\)$')" }) -join ",") | Should Be "PIP-A=True=True"
                    $plan.Install = $plan.Reinstall
                    $plan.Reinstall = @()
                }

                $state = New-TestMenuState -Fixture $fixture
                $state.Reinstall["pip-a"] = $true
                (Invoke-TestMenuApply -State $state).NotStarted | Should Be $true
                Test-Path (Join-Path $fixture.InstallDir "pip-a.exe") | Should Be $true
                $state.Statuses["pip-a"] | Should Not Be "Broken"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "途中のファイルを削除できない場合" {
        It "導入済みとせず、適用し直すと入れ直す" {
            Mock Remove-IncompleteComponentFiles -ModuleName Devbin { }
            $fixture = New-TestFirstInstallFixture
            try {
                $global:DevbinTestPipFails = $true
                $state = New-TestFirstInstallState -Fixture $fixture -Names @("python")
                Get-TestResultText -Outcome (Invoke-TestMenuApply -State $state) | Should Be "Failed:python"
                $state.Statuses["python"] | Should Be "Broken"

                $global:DevbinTestPipFails = $false
                Get-TestResultText -Outcome (Invoke-TestMenuApply -State $state) | Should Be "Reinstalled:python"
                Test-Path (Join-Path $fixture.InstallDir "python3\Lib") | Should Be $false
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    It "OFFLINE がある場合は例外とせず、何も変えずに終わる" {
        $fixture = New-TestFirstInstallFixture -Offline
        try {
            foreach ($name in @("nodejs", "python")) { New-Item -ItemType File -Path (Join-Path $fixture.Root "packages\$name-1.0.0.zip") -Force | Out-Null }
            $plan = [PSCustomObject]@{
                Success = $true; Errors = @(); IsEmpty = $false; Retire = @(); Reinstall = @(); Uninstall = @(); Forget = @()
                Install = @($allNames | ForEach-Object { [PSCustomObject]@{ Action = "Install"; ShortName = $_; Name = $_; IsLegacy = $false } })
            }
            $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages $fixture.Packages -InstallDir $fixture.InstallDir -ScriptDir (Join-Path $fixture.Root "subscripts") -Manifest $fixture.Manifest

            $outcome.NotStarted | Should Be $true
            ($outcome.MissingSources | ForEach-Object { $_.ShortName } | Join-SortedText) | Should Be "npm-a,npm-b,npm-c,pip-a"
            @($global:DevbinTestAcquisitions).Count | Should Be 0
            @(Get-ChildItem -LiteralPath $fixture.InstallDir -Force).Count | Should Be 0
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "npm と pip を独立に判定し、Node.js だけがある場合は npm の部品を先に、pip の部品を途中で取得する" {
        $fixture = New-TestFirstInstallFixture
        try {
            foreach ($name in @("node.exe", "npm.cmd")) { New-Item -ItemType File -Path (Join-Path $fixture.InstallDir $name) -Force | Out-Null }
            $fixture.Manifest = New-TestManifest -Components @{ nodejs = (New-TestManifestEntry -Files @("node.exe", "npm.cmd")) }

            # npm の部品を取得できなければ、Python と pip の部品も含めて始めません。
            $global:DevbinTestFailNames = @("npm-c")
            $state = New-TestFirstInstallState -Fixture $fixture -Names @("python", "npm-c", "pip-a")
            $outcome = Invoke-TestMenuApply -State $state
            $outcome.NotStarted | Should Be $true
            (@($outcome.MissingSources | ForEach-Object { $_.ShortName }) -join ",") | Should Be "npm-c"
            Test-Path (Join-Path $fixture.InstallDir "python3") | Should Be $false

            $global:DevbinTestFailNames = @()
            $outcome = Invoke-TestMenuApply -State $state
            Get-TestResultText -Outcome $outcome | Should Be "Installed:npm-c,Installed:pip-a,Installed:python"
            $global:DevbinTestAcquisitions[-1] | Should Be "pip-a=True"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "壊れている pip の部品と、導入済みの npm の部品の配布物も途中で取得し、取得に失敗しても使えるものを失わない" {
        $fixture = New-TestFirstInstallFixture
        try {
            $installDir = $fixture.InstallDir
            foreach ($file in @("node_modules\npm-a\package.json", "node_modules\npm-b\package.json")) {
                New-Item -ItemType File -Path (Join-Path $installDir $file) -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $installDir $file) -Value "{`"name`":`"$(Split-Path (Split-Path $file -Parent) -Leaf)`",`"version`":`"0.9.0`"}"
            }
            New-Item -ItemType File -Path (Join-Path $installDir "partial.py") -Force | Out-Null
            foreach ($name in @("nodejs", "python")) { $fixture.Manifest.components[$name] = New-TestManifestEntry -Files @("$name.old") }
            foreach ($name in @("npm-a", "npm-b")) { $fixture.Manifest.components[$name] = New-TestManifestEntry -Version "0.9.0" -ArchiveFile "(npm install -g)" -Files @("node_modules\$name") }
            $fixture.Manifest.components["pip-a"] = New-TestManifestEntry -Files @("partial.py")
            $fixture.Manifest.components["pip-a"].inProgress = $true

            $state = New-TestMenuState -Fixture $fixture
            ($allNames | Where-Object { $_ -ne "npm-c" } | ForEach-Object { "$_=$($state.Statuses[$_]):$($state.Reinstall[$_])" } | Join-SortedText) |
                Should Be "nodejs=Broken:True,npm-a=Updateable:True,npm-b=Updateable:True,pip-a=Broken:True,python=Broken:True"

            $global:DevbinTestFailNames = @("npm-a", "pip-a")
            $outcome = Invoke-TestMenuApply -State $state
            Get-TestResultText -Outcome $outcome | Should Be "Failed:npm-a,Failed:pip-a,Reinstalled:nodejs,Reinstalled:python,Skipped:npm-b"
            # npm の部品は、パッケージも記録も元のままです。
            foreach ($name in @("npm-a", "npm-b")) {
                Get-Content -LiteralPath (Join-Path $installDir "node_modules\$name\package.json") -Raw | Should Match "0\.9\.0"
                "$($state.Statuses[$name]) $($state.Reinstall[$name]) $($state.Manifest.components[$name].version)" | Should Be "Updateable True 0.9.0"
            }
            $state.Statuses["pip-a"] | Should Be "Broken"

            $global:DevbinTestFailNames = @()
            $outcome = Invoke-TestMenuApply -State $state
            Get-TestResultText -Outcome $outcome | Should Be "Reinstalled:npm-a,Reinstalled:npm-b,Reinstalled:pip-a"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    It "使える pip の部品の再インストールと、Node.js が計画にない場合は例外に含めない" {
        $fixture = New-TestFirstInstallFixture
        try {
            $entry = { param($Action, $ShortName) [PSCustomObject]@{ Action = $Action; ShortName = $ShortName; Name = $ShortName; IsLegacy = $false } }
            $newPlan = { param($Install, $Reinstall) [PSCustomObject]@{ Success = $true; Errors = @(); IsEmpty = $false; Retire = @(); Install = $Install; Reinstall = $Reinstall; Uninstall = @(); Forget = @() } }
            $invoke = {
                param($Plan)
                $outcome = Invoke-ComponentChangePlan -Plan $Plan -Packages $fixture.Packages -InstallDir $fixture.InstallDir -ScriptDir (Join-Path $fixture.Root "subscripts") -Manifest $fixture.Manifest
                return "$($outcome.NotStarted):" + (@($outcome.MissingSources | ForEach-Object { $_.ShortName }) -join ",")
            }

            # 部品だけが再インストールの場合です。npm の部品は、既存のパッケージを先に削除しないため、例外に含めます。
            $text = & $invoke (& $newPlan @((& $entry "Install" "nodejs"), (& $entry "Install" "python")) @((& $entry "Reinstall" "npm-c"), (& $entry "Reinstall" "pip-a")))
            $text | Should Be "True:pip-a"

            # Node.js が計画に含まれない場合です。
            $text = & $invoke (& $newPlan @((& $entry "Install" "npm-c")) @())
            $text | Should Be "True:npm-c"

            # 記録がなくても、使える npm がある場合です。途中の取得に回さず、変更を始める前に取得します。
            foreach ($name in @("node.exe", "npm.cmd")) { New-Item -ItemType File -Path (Join-Path $fixture.InstallDir $name) | Out-Null }
            $global:DevbinTestFailNames = @("npm-c")
            $text = & $invoke (& $newPlan @((& $entry "Install" "npm-c")) @((& $entry "Reinstall" "nodejs")))
            $text | Should Be "True:npm-c"
        } finally {
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    foreach ($hasRecord in @($false, $true)) {
        It "壊れて npm と pip が動かない Node.js と Python は、再インストールでも初めての導入と同じに扱う (導入の記録=$hasRecord)" {
            $fixture = New-TestFirstInstallFixture
            try {
                $names = @("npm-a", "npm-b", "npm-c", "pip-a")
                foreach ($file in @("node.exe", "npm.cmd", "npm.cmd.partial", "python3\python.exe", "python3\Lib\partial.py")) {
                    New-Item -ItemType File -Path (Join-Path $fixture.InstallDir $file) -Force | Out-Null
                }
                if ($hasRecord) {
                    $fixture.Manifest = New-TestManifest -Components @{ nodejs = (New-TestManifestEntry -Files @("node.exe", "npm.cmd")); python = (New-TestManifestEntry -Files @("python3")) }
                }

                # Node.js と Python を入れ直した後に取得します。
                $state = New-TestFirstInstallState -Fixture $fixture -Names $names
                foreach ($name in @("nodejs", "python")) {
                    $state.Statuses[$name] | Should Be $(if ($hasRecord) { "Installed" } else { "Legacy" })
                    $state.Reinstall[$name] = $true
                }
                Mock Invoke-ExtractStrategy -ModuleName Devbin -ParameterFilter { $PackageConfig.ShortName -eq "nodejs" } {
                    foreach ($file in @("node.exe", "npm.cmd")) { New-Item -ItemType File -Path (Join-Path $BinDir $file) -Force | Out-Null }
                    Remove-Item -LiteralPath (Join-Path $BinDir "npm.cmd.partial")
                    return $true
                }
                $global:DevbinTestAcquisitions = @()
                $outcome = Invoke-TestMenuApply -State $state
                Get-TestResultText -Outcome $outcome | Should Be "Installed:npm-a,Installed:npm-b,Installed:npm-c,Installed:pip-a,Reinstalled:nodejs,Reinstalled:python"
                ($global:DevbinTestAcquisitions | Select-Object -First 2 | Join-SortedText) | Should Be "nodejs=True,python=True"
                ($global:DevbinTestAcquisitions | Select-Object -Skip 2 | Join-SortedText) | Should Be "npm-a=True,npm-b=True,npm-c=True,pip-a=True"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }

    Context "導入先の外に npm と Python がある場合" {
        It "例外とせず、変更を始める前に取得する" {
            Mock Test-NpmCommand -ModuleName Devbin { return ($NpmCommandPath -eq "npm.cmd") }
            Mock Test-PipCommand -ModuleName Devbin { return ($PythonCommandPath -eq "python.exe") }
            $fixture = New-TestFirstInstallFixture
            try {
                $global:DevbinTestFailNames = @("npm-c", "pip-a")
                $outcome = Invoke-TestMenuApply -State (New-TestFirstInstallState -Fixture $fixture -Names @("nodejs", "python", "npm-c", "pip-a"))
                $outcome.NotStarted | Should Be $true
                ($outcome.MissingSources | ForEach-Object { $_.ShortName } | Join-SortedText) | Should Be "npm-c,pip-a"
            } finally {
                Remove-TestDirectory -Path $fixture.Root
                Remove-Variable -Name DevbinTestAcquisitions, DevbinTestFailNames, DevbinTestPipFails, DevbinTestState, DevbinTestFixture -Scope Global -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe "Invoke-ComponentChangePlan の展開した後の失敗" {

    Mock Sync-ComponentManagerPath -ModuleName Devbin { }
    Mock Initialize-DevbinComponentStorage -ModuleName Devbin { @() }
    Mock Invoke-PackageAcquisition -ModuleName Devbin { return [PSCustomObject]@{ Success = $true; Messages = @(); FailedShortNames = @() } }

    # 展開の方法と記録の方法が違う 3 つの部品と、その依存元です。設定のスクリプトは fail.txt があれば失敗します。
    function New-TestSetupFixture {
        $root = New-TestDirectory
        $installDir = Join-Path $root "bin"
        $templatesDir = Join-Path $installDir "subscripts\config\templates"
        New-Item -ItemType Directory -Path (Join-Path $installDir "shared"), (Join-Path $installDir "packages\pip-packages"), (Join-Path $installDir "python3\Scripts"), $templatesDir -Force | Out-Null
        Set-Content -Path (Join-Path $templatesDir "setup.ps1") -Encoding ASCII -Value "param([string]`$TargetPath)`nWrite-Output 'line'`nif (Test-Path '$root/fail.txt') { exit 1 }"
        foreach ($name in @("flat", "sub")) { New-TestArchive -Path (Join-Path $installDir "packages\$name-1.0.0.zip") -Entries @("$name-1.0.0\bin\$name.exe", "$name-1.0.0\bin\shared\$name.dll") }
        New-Item -ItemType File -Path (Join-Path $installDir "packages\pip-packages\demo-1.0.0-py3-none-any.whl"), (Join-Path $installDir "packages\child-1.0.0.zip"), (Join-Path $installDir "shared\user.txt"), (Join-Path $installDir "python3\user.txt") | Out-Null
        New-TestConsoleCommand -Path (Join-Path $installDir "python3\python.exe")
        $env:DEVBIN_TEST_CREATE_FILE = @("Scripts\demo.exe", "Lib\site-packages\demo-1.0.0.dist-info\RECORD" | ForEach-Object { Join-Path $installDir "python3\$_" }) -join "|"
        return @{
            Root = $root; InstallDir = $installDir
            Manifest = (New-TestManifest -Components @{ python = (New-TestManifestEntry -Files @("python3")) })
            Packages = @(
                (New-TestPackage -ShortName "python" -DetectFiles @("python3\python.exe") -Extra @{ ExtractStrategy = "TargetDirectory"; TargetDirectory = "python3" }),
                (New-TestPackage -ShortName "flat" -DetectFiles @("bin\flat.exe") -Extra @{ PostSetupScript = "setup.ps1" }),
                (New-TestPackage -ShortName "sub" -DetectFiles @("sub.exe") -Extra @{ ExtractStrategy = "Subdirectory"; ExtractPath = "bin"; PostSetupScript = "setup.ps1" }),
                (New-TestPackage -ShortName "child" -DependsOn @("sub") -Extra @{ ExtractStrategy = "CopyToPackages" }),
                (New-TestPackage -ShortName "demo" -DependsOn @("python") -DetectFiles @("python3\Scripts\demo.exe") -Extra @{ ExtractStrategy = "PipInstall"; PipPackage = "demo" })
            )
        }
    }

    function Get-TestSetupFiles {
        param([hashtable]$Fixture)
        $names = Get-ChildItem -LiteralPath $Fixture.InstallDir -Recurse -File | ForEach-Object { $_.Name } | Where-Object { $_ -match "^(flat|sub|demo)\.|^(user\.txt|python\.exe)$" } | Join-SortedText
        return $names
    }

    It "新規の導入でも再インストールでも、失敗した部品の途中のファイルを残さず、適用し直すと導入できる" {
        $savedExitCode = $env:DEVBIN_TEST_EXIT_CODE
        $usesSubstitute = Enable-TestPowerShellCommand
        $fixture = New-TestSetupFixture
        try {
            $names = @("flat", "sub", "child", "demo")
            $failFile = Join-Path $fixture.Root "fail.txt"
            $state = New-TestMenuState -Fixture $fixture
            foreach ($name in $names) { $state.Checked[$name] = $true }

            foreach ($action in @("Installed", "Reinstalled")) {
                New-Item -ItemType File -Path $failFile | Out-Null
                $env:DEVBIN_TEST_EXIT_CODE = "1"
                $outcome = Invoke-TestMenuApply -State $state
                $failed = @($outcome.Results | Where-Object { $_.Status -eq "Failed" })
                ($failed | ForEach-Object { $_.ShortName } | Join-SortedText) | Should Be "demo,flat,sub"
                @($failed | Where-Object { $_.Message -match "終了コード 1" }).Count | Should Be 3
                (@($outcome.Results | Where-Object { $_.Status -eq "Skipped" } | ForEach-Object { $_.ShortName }) -join ",") | Should Be "child"
                # 前からあったファイルと、Python は残します。
                Get-TestSetupFiles -Fixture $fixture | Should Be "python.exe,user.txt,user.txt"
                foreach ($name in @("flat", "sub", "demo")) {
                    "$name $($state.Statuses[$name]) $($state.Reinstall[$name])" | Should Be "$name Broken True"
                }

                Remove-Item -LiteralPath $failFile
                $env:DEVBIN_TEST_EXIT_CODE = "0"
                $outcome = Invoke-TestMenuApply -State $state
                $outcome.Success | Should Be $true
                Get-TestSetupFiles -Fixture $fixture | Should Be "demo.exe,flat.dll,flat.exe,python.exe,sub.dll,sub.exe,user.txt,user.txt"
                foreach ($name in @("flat", "sub", "demo")) { $state.Reinstall[$name] = $true }
                $state.Reinstall["child"] = $true
            }
        } finally {
            if ($usesSubstitute) { Disable-TestPowerShellCommand }
            $env:DEVBIN_TEST_EXIT_CODE = $savedExitCode
            Remove-Item Env:\DEVBIN_TEST_CREATE_FILE -ErrorAction SilentlyContinue
            Remove-TestDirectory -Path $fixture.Root
        }
    }

    Context "環境変数を設定できない場合" {
        It "置いたファイルを残さない" {
            Mock Set-ComponentEnvVars -ModuleName Devbin { throw "x" }
            $fixture = New-TestSetupFixture
            try {
                $package = $fixture.Packages | Where-Object { $_.ShortName -eq "flat" }
                $package.Remove("PostSetupScript")
                $package.EnvVars = @{ DEVBIN_TEST_UNUSED = "x" }
                $state = New-TestMenuState -Fixture $fixture
                $state.Checked["flat"] = $true
                (@((Invoke-TestMenuApply -State $state).Results | ForEach-Object { "$($_.Status):$($_.ShortName)" }) -join ",") | Should Be "Failed:flat"
                Get-TestSetupFiles -Fixture $fixture | Should Be "python.exe,user.txt,user.txt"
            } finally {
                Remove-Item Env:\DEVBIN_TEST_CREATE_FILE -ErrorAction SilentlyContinue
                Remove-TestDirectory -Path $fixture.Root
            }
        }
    }
}

Describe "一括導入モードの廃止" {

    $binPath = Join-Path (Get-DevbinSubscriptsDir) "Setup-Bin.ps1"

    It "-Install と -Extract のパラメータが無い" {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($binPath, [ref]$null, [ref]$null)
        $names = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })

        ($names -contains "Install") | Should Be $false
        ($names -contains "Extract") | Should Be $false
        ($names -contains "Manage") | Should Be $true
        ($names -contains "Uninstall") | Should Be $true
    }

    It "RunPostInstallInBatch が定義から消えている" {
        $context = New-DevbinContext -SubscriptsDir (Get-DevbinSubscriptsDir)
        $source = Get-Content $context.ConfigPath -Raw

        ($source -match "RunPostInstallInBatch") | Should Be $false
    }

    It "メニューが依存解決とマニフェスト保存を行わない" {
        $menuDir = Join-Path (Get-DevbinSubscriptsDir) "Devbin\Menu"
        $source = ((Get-ChildItem $menuDir -Filter "*.ps1" | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n")

        ($source -match "Write-Manifest") | Should Be $false
        ($source -match "Resolve-DependencyOrder") | Should Be $false
        ($source -match "Get-UninstallOrder") | Should Be $false
        ($source -match "Install-Component") | Should Be $false
    }
}

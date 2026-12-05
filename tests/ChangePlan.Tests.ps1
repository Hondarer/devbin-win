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

    It "選択を外した Broken は Forget になり、チェックしたままなら再インストールになる" {
        $state = New-TestPlanState -Packages $packages -Statuses @{ lost = "Broken"; keep = "Installed" } -Checked @{ keep = $true }
        $plan = Invoke-TestPlan -State $state

        $plan.Success | Should Be $true
        $plan.IsEmpty | Should Be $false
        (@($plan.Forget | ForEach-Object { $_.ShortName }) -join ",") | Should Be "lost"
        @($plan.Uninstall).Count | Should Be 0
        @($plan.Reinstall).Count | Should Be 0

        $state = New-TestPlanState -Packages $packages -Statuses @{ lost = "Broken"; keep = "Installed" } -Checked @{ lost = $true; keep = $true }
        $plan = Invoke-TestPlan -State $state
        (@($plan.Reinstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "lost"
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

    It "Broken と再選択した Updateable は再インストールにする" {
        $manifest = New-TestManifest -Components @{
            base = (New-TestManifestEntry)
            mid  = (New-TestManifestEntry)
        }
        $state = New-TestPlanState -Packages $packages -Manifest $manifest `
            -Checked @{ base = $true; mid = $true } `
            -Reinstall @{ mid = $true } `
            -Statuses @{ base = "Broken"; mid = "Updateable"; leaf = "NotInstalled" }
        $plan = Invoke-TestPlan -State $state

        (@($plan.Reinstall | ForEach-Object { $_.ShortName }) -join ",") | Should Be "base,mid"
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
            -Statuses @{ base = "Broken" }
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

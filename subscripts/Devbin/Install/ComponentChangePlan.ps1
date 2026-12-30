# ComponentChangePlan.ps1
# コンポーネント操作計画の作成および適用
#
# New-ComponentChangePlan は、パッケージ定義・現在状態・ユーザー選択に基づいて操作順序を策定します。
# Invoke-ComponentChangePlan は、確認画面に提示された操作計画を順次実行します。
# 依存関係の解決およびマニフェストの書き込み処理は、UI ではなく本モジュール側で集約して実施します。

# 操作項目 1 件を表すオブジェクトを生成します。
function New-ComponentChangeEntry {
    param(
        [string]$Action,
        [hashtable]$PackageConfig,
        [bool]$IsLegacy = $false,
        # この操作を行わないために「今のまま」にする部品の名前 (部品自身の選択だけで決まる場合は空)
        [string[]]$KeepNames = @(),
        # 廃止した部品のファイルを置き換える操作かどうか (行わないと、廃止した部品の削除でファイルが失われます)
        [bool]$ReplacesRetired = $false,
        # 壊れている部品の操作かどうか (配布物を取得できなくても、使えていたものは失われません)
        [bool]$IsBroken = $false
    )

    return [PSCustomObject]@{
        Action    = $Action
        ShortName = [string]$PackageConfig.ShortName
        Name      = [string]$PackageConfig.Name
        IsLegacy  = $IsLegacy
        KeepNames = @($KeepNames)
        ReplacesRetired = $ReplacesRetired
        IsBroken  = $IsBroken
    }
}

# 操作結果 1 件を表すオブジェクトを生成します。
function New-ComponentChangeResult {
    param(
        [string]$Status,
        [string]$ShortName,
        [string]$Message = "",
        [string[]]$Warnings = @(),
        # 配布物を使えないことによる失敗の理由 (New-PackageSourceFailure のオブジェクト)
        [PSCustomObject]$SourceFailure = $null
    )

    return [PSCustomObject]@{
        Status    = $Status
        ShortName = $ShortName
        Message   = $Message
        Warnings  = @($Warnings)
        SourceFailure = $SourceFailure
    }
}

# パッケージの検出ファイルが、別のパッケージの TargetDirectory 配下にあるかを判定します。
function Test-ComponentInsideTargetDirectory {
    param(
        [hashtable]$PackageConfig,
        [hashtable]$ParentConfig
    )

    if (-not $ParentConfig.ContainsKey("TargetDirectory")) { return $false }
    $targetDir = ([string]$ParentConfig.TargetDirectory).TrimEnd('\', '/')
    if ([string]::IsNullOrWhiteSpace($targetDir)) { return $false }

    $detectFiles = if ($PackageConfig.ContainsKey("DetectFiles")) { @($PackageConfig.DetectFiles) } else { @() }
    foreach ($file in $detectFiles) {
        $normalized = ([string]$file) -replace '/', '\'
        if ($normalized.StartsWith("$targetDir\", [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

# 表示しない部品 (Hidden) を使う、メニューに表示する部品の ShortName を返します。
# 表示する部品どうしの依存はたどりません。例えば pip 本体を使う部品は Python だけで、pip で導入する部品は含めません。
function Get-HiddenComponentUsers {
    param(
        [string]$ShortName,
        [array]$Packages
    )

    $users = @{}
    $visited = @{ $ShortName = $true }
    $pending = New-Object 'System.Collections.Generic.Queue[string]'
    $pending.Enqueue($ShortName)
    while ($pending.Count -gt 0) {
        $current = $pending.Dequeue()
        foreach ($package in $Packages) {
            $name = [string]$package.ShortName
            if ($visited.ContainsKey($name) -or @($package.DependsOn) -notcontains $current) { continue }
            $visited[$name] = $true
            if ($package.Hidden) { $pending.Enqueue($name) } else { $users[$name] = $true }
        }
    }
    return @($Packages | ForEach-Object { [string]$_.ShortName } | Where-Object { $users.ContainsKey($_) })
}

# メニューに表示しない部品 (Hidden) の操作を求めます。
# 部品の版が同じで、使う DLL の版だけが変わる場合にも更新するため、更新する部品だけでなく、適用の後に残るすべての部品の依存先を対象とします。
# KeptShortNames には、適用の後に残る、メニューに表示する部品の ShortName を渡します。
# ChangedShortNames には、インストールまたは再インストールする、メニューに表示する部品の ShortName を渡します。
# オフラインで配布物がない部品は、使う部品がすべて「今のまま」なら変更しません。
# ただし、いまのファイルが廃止した部品のものである場合は、廃止した部品の削除で失われるため、変更に含めます。
# 戻り値: Success / Errors / Order / Changes
#   Order   : 残る部品とその依存先の ShortName (依存先を優先する順序)
#   Changes : 操作項目の一覧。どの部品からも使われない部品は Uninstall とし、変更のない部品は含めません
function Resolve-HiddenComponentChanges {
    param(
        [array]$Packages,
        [string[]]$KeptShortNames = @(),
        [string[]]$ChangedShortNames = @(),
        [hashtable]$Statuses,
        [hashtable]$Manifest,
        [string]$InstallDir,
        [string]$PackagesDir = ""
    )

    $resolution = Resolve-DependencyOrder -ShortNames $KeptShortNames -Packages $Packages
    if (-not $resolution.Success) {
        return [PSCustomObject]@{ Success = $false; Errors = @($resolution.Errors); Order = @(); Changes = @() }
    }

    $retiredPaths = Get-RetiredComponentPaths -Manifest $Manifest -Packages $Packages
    $required = @{}
    $changes = @()

    foreach ($shortName in @($resolution.Order | Where-Object { $_ })) {
        $package = Get-PackageByShortName -ShortName $shortName -Packages $Packages
        if (-not $package -or -not ($package.ContainsKey("Hidden") -and $package.Hidden)) { continue }
        $required[$shortName] = $true

        $status = if ($Statuses.ContainsKey($shortName)) { [string]$Statuses[$shortName] } else {
            Get-ComponentStatus `
                -Manifest $Manifest `
                -InstallDir $InstallDir `
                -PackageConfig $package `
                -PackagesDir $PackagesDir `
                -RetiredPaths $retiredPaths
        }
        if ($status -eq "Installed") { continue }

        $users = @(Get-HiddenComponentUsers -ShortName $shortName -Packages $Packages | Where-Object { $resolution.Order -contains $_ })
        $replacesRetired = @($package.DetectFiles | Where-Object {
            $_ -and (Test-ComponentPathCovered -Path $_ -PathSet $retiredPaths) -and (Test-Path -LiteralPath (Join-Path $InstallDir $_))
        }).Count -gt 0
        if (-not $replacesRetired -and (Test-DevbinOfflineMode -PackagesDir $PackagesDir) -and
            @($users | Where-Object { $ChangedShortNames -contains $_ }).Count -eq 0 -and
            -not (Test-ComponentSourceAvailable -PackageConfig $package -PackagesDir $PackagesDir)) {
            continue
        }
        # 導入の記録がない (Legacy) ファイルは版が分からないため、古い部品 (Updateable) や壊れた部品 (Broken) と同じく入れ直します。
        $changes += New-ComponentChangeEntry -Action $(if ($status -eq "NotInstalled") { "Install" } else { "Reinstall" }) -PackageConfig $package `
            -KeepNames @(if (-not $replacesRetired) { $users | ForEach-Object { [string](Get-PackageByShortName -ShortName $_ -Packages $Packages).Name } }) `
            -ReplacesRetired $replacesRetired
    }

    foreach ($package in $Packages) {
        if (-not ($package.ContainsKey("Hidden") -and $package.Hidden)) { continue }
        if ($required.ContainsKey([string]$package.ShortName)) { continue }
        if (-not (Test-ComponentInstalled -Manifest $Manifest -ShortName $package.ShortName)) { continue }
        $changes += New-ComponentChangeEntry -Action "Uninstall" -PackageConfig $package
    }
    return [PSCustomObject]@{ Success = $true; Errors = @(); Order = @($resolution.Order); Changes = $changes }
}

# メニューの一覧に表示していない部品 (廃止した部品と Hidden の部品) の変更の件数を返します。
function Get-UnlistedComponentChangeCount {
    param(
        [array]$Packages,
        [array]$Items,
        [hashtable]$Checked,
        [hashtable]$Reinstall,
        [hashtable]$Statuses,
        [hashtable]$Manifest,
        [string]$InstallDir,
        [string]$PackagesDir = ""
    )

    $keptShortNames = @($Items | Where-Object { $Checked[[string]$_.ShortName] } | ForEach-Object { [string]$_.ShortName })
    $hidden = Resolve-HiddenComponentChanges `
        -Packages $Packages `
        -KeptShortNames $keptShortNames `
        -ChangedShortNames @($keptShortNames | Where-Object { $Reinstall[$_] -or [string]$Statuses[$_] -eq "NotInstalled" }) `
        -Statuses $Statuses `
        -Manifest $Manifest `
        -InstallDir $InstallDir `
        -PackagesDir $PackagesDir
    if (-not $hidden.Success) { return 0 }
    return @(Get-RetiredComponentNames -Manifest $Manifest -Packages $Packages).Count + $hidden.Changes.Count
}

# オフラインで、変更が必要な表示しない部品 (Hidden) の配布物がない場合に、それを使う選択中の項目の ShortName を返します。
function Get-HiddenSourceMissingUsers {
    param(
        [array]$Packages,
        [array]$Items,
        [hashtable]$Checked,
        [hashtable]$Statuses,
        [hashtable]$Manifest,
        [string]$InstallDir,
        [string]$PackagesDir = ""
    )

    $keptShortNames = @($Items | ForEach-Object { [string]$_.ShortName } | Where-Object { $Checked[$_] })
    $hidden = Resolve-HiddenComponentChanges `
        -Packages $Packages `
        -KeptShortNames $keptShortNames `
        -ChangedShortNames $keptShortNames `
        -Statuses $Statuses `
        -Manifest $Manifest `
        -InstallDir $InstallDir `
        -PackagesDir $PackagesDir
    $users = foreach ($entry in @($hidden.Changes | Where-Object { $_.Action -ne "Uninstall" -and -not $_.ReplacesRetired })) {
        $package = Get-PackageByShortName -ShortName $entry.ShortName -Packages $Packages
        if (Test-ComponentSourceAvailable -PackageConfig $package -PackagesDir $PackagesDir) { continue }
        Get-HiddenComponentUsers -ShortName $entry.ShortName -Packages $Packages | Where-Object { $keptShortNames -contains $_ }
    }
    return @($users | Select-Object -Unique)
}

# 選択状態およびコンポーネント状態から操作計画を生成します。
# 戻り値: Success / Errors / Retire / Install / Reinstall / Uninstall / Forget / IsEmpty
#   Retire    : 廃止した部品 (導入の記録にあり、パッケージ定義にない部品)。ほかの操作より先に、記録を使って削除します
#   Forget    : 選択が外された、途中で止まったのではない Broken の項目。ファイルは変更せず、マニフェストの登録だけを解除します
#   Install   : 依存先を優先する順序
#   Uninstall : 依存元を優先する順序
function New-ComponentChangePlan {
    param(
        [array]$Packages,
        [array]$Items,
        [hashtable]$Checked,
        [hashtable]$Reinstall,
        [hashtable]$Statuses,
        [hashtable]$Manifest,
        [string]$InstallDir,
        [string]$PackagesDir = "",
        # メニューの無効化理由 (ShortName -> "External" または "Unavailable")。External の依存先は devbin-win 外部で満たされているものとして扱います。
        [hashtable]$DisableReasons = @{}
    )

    $installedStatuses = @("Installed", "Legacy", "Updateable")
    $externalNames = @($DisableReasons.Keys | Where-Object { [string]$DisableReasons[$_] -eq "External" })
    $unavailableNames = @($DisableReasons.Keys | Where-Object { [string]$DisableReasons[$_] -eq "Unavailable" })

    $toInstall = @()
    $toReinstall = @()
    $toUninstall = @()
    $toForget = @()
    # 依存先と一緒に再インストールする部品の ShortName と、その依存先の名前
    $removedWithNames = @{}

    foreach ($item in $Items) {
        $shortName = [string]$item.ShortName
        $isChecked = [bool]$Checked[$shortName]
        $status = [string]$Statuses[$shortName]

        if ($isChecked -and $status -eq "NotInstalled") {
            $toInstall += $item
        } elseif ($Reinstall[$shortName] -and ($status -eq "Broken" -or $installedStatuses -contains $status)) {
            $toReinstall += $item
        } elseif (-not $isChecked -and ($installedStatuses -contains $status -or (Test-ComponentInProgress -Manifest $Manifest -ShortName $shortName))) {
            # 途中で止まった項目は、ファイルが残っているため、登録の解除ではなくアンインストールの続きを行います。
            $toUninstall += $item
        } elseif (-not $isChecked -and $status -eq "Broken") {
            # 実体が失われた項目 (例: プログラムの追加と削除でアンインストールされた Kiro CLI) は、登録だけを解除します。
            $toForget += New-ComponentChangeEntry -Action "Forget" -PackageConfig $item
        }
    }

    # 再インストールは TargetDirectory を一括削除するため、その中に導入された依存元 (例: python3 配下の pip パッケージ) も消えます。
    # 依存先の再インストール後に改めて入れ直さずに済むよう、該当する依存元を同じ計画で再インストールします。
    $added = $true
    while ($added) {
        $added = $false
        $reinstallShortNames = @($toReinstall | ForEach-Object { [string]$_.ShortName })
        foreach ($item in $Items) {
            $shortName = [string]$item.ShortName
            if ($reinstallShortNames -contains $shortName) { continue }
            if (-not [bool]$Checked[$shortName]) { continue }
            if (@("Installed", "Updateable") -notcontains [string]$Statuses[$shortName]) { continue }

            $deps = if ($item.ContainsKey("DependsOn")) { @($item.DependsOn) } else { @() }
            $removedWith = $toReinstall | Where-Object {
                ($deps -contains [string]$_.ShortName) -and
                (Test-ComponentInsideTargetDirectory -PackageConfig $item -ParentConfig $_)
            } | Select-Object -First 1
            if ($removedWith) {
                $toReinstall += $item
                $removedWithNames[$shortName] = [string]$removedWith.Name
                $added = $true
            }
        }
    }

    $changedShortNames = @(@($toInstall) + @($toReinstall) | ForEach-Object { [string]$_.ShortName })

    # 依存関係の検証: 選択された項目の依存先が未選択かつ未インストールの場合はエラーを返します。
    $errors = @()
    foreach ($item in $Items) {
        if (-not $Checked[$item.ShortName]) { continue }
        $deps = if ($item.ContainsKey("DependsOn")) { @($item.DependsOn) } else { @() }
        foreach ($dep in $deps) {
            # 非表示 (Hidden) パッケージはインストール処理側で自動導入されるため、ここでは表示項目のみを検証します。
            $depItem = $Items | Where-Object { $_.ShortName -eq $dep } | Select-Object -First 1
            if (-not $depItem) { continue }
            # 壊れたまま残す依存先を使う部品は、「今のまま」にできますが、入れ直すと失敗するため変更できません。
            if ($Checked[$dep] -and [string]$Statuses[$dep] -eq "Broken" -and
                $changedShortNames -contains $item.ShortName -and $changedShortNames -notcontains $dep) {
                $errors += "$($item.Name) を導入または更新するには、壊れている $($depItem.Name) の再インストールが必要です"
                continue
            }
            if ($Checked[$dep]) { continue }
            if ($installedStatuses -contains [string]$Statuses[$dep]) { continue }
            if ($externalNames -contains $dep) { continue }
            # 配布物がなくて選べない依存先は、「今のまま」にした部品には求めません。
            if ($unavailableNames -contains $dep -and $changedShortNames -notcontains $item.ShortName) { continue }
            $errors += "$($item.Name) には $($depItem.Name) が必要です"
        }
    }

    # 残存するパッケージが必要としている依存先は削除対象から除外します。
    $releasedShortNames = @(@($toUninstall) + @($toForget) | ForEach-Object { [string]$_.ShortName })
    foreach ($item in $toUninstall) {
        $dependents = @(Get-Dependents -ShortName $item.ShortName -Packages $Packages -Manifest $Manifest -InstallDir $InstallDir)
        # 新規インストール予定およびレガシーコンポーネントはマニフェストに記録されていないため、選択状態も併せて検証します。
        $dependents += @($Items | Where-Object {
            $Checked[$_.ShortName] -and $_.ContainsKey("DependsOn") -and
            (@($_.DependsOn) -contains $item.ShortName)
        } | ForEach-Object { [string]$_.ShortName })
        $dependents = @($dependents | Select-Object -Unique)
        $stillNeededBy = @($dependents | Where-Object { $releasedShortNames -notcontains $_ })
        foreach ($dependent in $stillNeededBy) {
            $dependentPackage = Get-PackageByShortName -ShortName $dependent -Packages $Packages
            $dependentName = if ($dependentPackage) { [string]$dependentPackage.Name } else { $dependent }
            $errors += "$($item.Name) は $dependentName が必要としているため削除できません"
        }
    }

    # インストール順序の決定: 依存先を優先します。
    $installEntries = @()
    $reinstallEntries = @()
    $reinstallNames = @($toReinstall | ForEach-Object { $_.ShortName })
    $hiddenUninstallEntries = @()
    $keptShortNames = @($Items | Where-Object {
        $Checked[[string]$_.ShortName] -or ($reinstallNames -contains $_.ShortName)
    } | ForEach-Object { [string]$_.ShortName })
    if ($Items.Count -gt 0) {
        $hidden = Resolve-HiddenComponentChanges `
            -Packages $Packages `
            -KeptShortNames $keptShortNames `
            -ChangedShortNames $changedShortNames `
            -Statuses $Statuses `
            -Manifest $Manifest `
            -InstallDir $InstallDir `
            -PackagesDir $PackagesDir
        if (-not $hidden.Success) {
            $errors += $hidden.Errors
        } else {
            $hiddenUninstallEntries = @($hidden.Changes | Where-Object { $_.Action -eq "Uninstall" })

            $seen = @{}
            foreach ($shortName in $hidden.Order) {
                if ($seen.ContainsKey($shortName)) { continue }
                $seen[$shortName] = $true

                $package = Get-PackageByShortName -ShortName $shortName -Packages $Packages
                if (-not $package) { continue }

                if ($package.ContainsKey("Hidden") -and $package.Hidden) {
                    $hiddenEntry = $hidden.Changes | Where-Object { $_.ShortName -eq $shortName } | Select-Object -First 1
                    if ($hiddenEntry -and $hiddenEntry.Action -eq "Install") { $installEntries += $hiddenEntry }
                    if ($hiddenEntry -and $hiddenEntry.Action -eq "Reinstall") { $reinstallEntries += $hiddenEntry }
                    continue
                }

                $status = [string]$Statuses[$shortName]
                if ($reinstallNames -contains $shortName) {
                    $reinstallEntries += New-ComponentChangeEntry -Action "Reinstall" -PackageConfig $package -KeepNames @($removedWithNames[$shortName] | Where-Object { $_ }) `
                        -IsBroken ($status -eq "Broken")
                    continue
                }
                if ($status -eq "Broken" -or $installedStatuses -contains $status) { continue }
                # devbin-win 外部に導入済みの依存先は、新たに導入しません。
                if ($externalNames -contains $shortName -and $status -eq "NotInstalled") { continue }
                # 配布物がなくて選べない依存先は、使う部品が「今のまま」の場合だけ、ここへ来ます (検証で確認済み)。
                if ($unavailableNames -contains $shortName -and -not $Checked[$shortName]) { continue }

                $installEntries += New-ComponentChangeEntry -Action "Install" -PackageConfig $package
            }
        }
    }

    # アンインストール順序の決定: 依存元を優先します (残存パッケージが必要とする依存先は除外済み)。
    $uninstallEntries = @()
    if (($toUninstall.Count + $hiddenUninstallEntries.Count) -gt 0) {
        $orderedShortNames = @(Get-UninstallOrder `
            -ShortNames @(@($toUninstall) + @($hiddenUninstallEntries) | ForEach-Object { $_.ShortName }) `
            -Packages $Packages `
            -Manifest $Manifest `
            -InstallDir $InstallDir)

        foreach ($shortName in $orderedShortNames) {
            $hiddenEntry = $hiddenUninstallEntries | Where-Object { $_.ShortName -eq $shortName } | Select-Object -First 1
            if ($hiddenEntry) {
                $uninstallEntries += $hiddenEntry
                continue
            }
            $item = $toUninstall | Where-Object { $_.ShortName -eq $shortName } | Select-Object -First 1
            if (-not $item) { continue }
            $isLegacy = ([string]$Statuses[$shortName] -eq "Legacy")
            $uninstallEntries += New-ComponentChangeEntry -Action "Uninstall" -PackageConfig $item -IsLegacy:$isLegacy
        }
    }

    # 廃止した部品には定義がないため、名前にも記録にある ShortName を使います。
    $retireEntries = @(Get-RetiredComponentNames -Manifest $Manifest -Packages $Packages | ForEach-Object {
        New-ComponentChangeEntry -Action "Retire" -PackageConfig @{ ShortName = $_; Name = $_ }
    })

    $total = $retireEntries.Count + $installEntries.Count + $reinstallEntries.Count + $uninstallEntries.Count + $toForget.Count

    return [PSCustomObject]@{
        Success   = ($errors.Count -eq 0)
        Errors    = @($errors)
        Retire    = @($retireEntries)
        Install   = @($installEntries)
        Reinstall = @($reinstallEntries)
        Uninstall = @($uninstallEntries)
        Forget    = @($toForget)
        IsEmpty   = ($total -eq 0)
    }
}

# 計画で変更しない部品の記録にあるファイルだけを残した、導入の記録を返します。共有ファイルとして残すのは、このファイルだけです。
# 計画の中の部品どうしが共有するファイルは、先の部品の記録がなくなった後に、削除または上書きの対象になります。
function Get-ChangePlanKeptManifest {
    param(
        [PSCustomObject]$Plan,
        [hashtable]$Manifest
    )

    $changedNames = @(@($Plan.Retire) + @($Plan.Reinstall) + @($Plan.Uninstall) | Where-Object { $_ } | ForEach-Object { $_.ShortName })
    $keptManifest = @{ components = @{} }
    foreach ($shortName in @($Manifest.components.Keys)) {
        if ($changedNames -notcontains $shortName) {
            $keptManifest.components[$shortName] = $Manifest.components[$shortName]
        } elseif (Test-ComponentInProgress -Manifest $Manifest -ShortName $shortName) {
            # 途中で止まった部品は、削除の処理と同じく、記録にないファイルを対象に加えないよう、印だけを渡します。
            $keptManifest.components[$shortName] = @{ files = @(); inProgress = $true }
        }
    }
    return $keptManifest
}

# 計画の 1 つの項目 (廃止、再インストール、アンインストール) で削除するファイルとディレクトリの絶対パスを返します。
# npm で導入した部品は、npm が削除するパッケージのディレクトリを返します。
# 廃止した部品の削除の対象を求められない場合は、場所を示す例外を発生させます。
function Get-ChangePlanRemovalPaths {
    param(
        [PSCustomObject]$Entry,
        [array]$Packages,
        [string]$InstallDir,
        [hashtable]$Manifest,
        [hashtable]$KeptManifest
    )

    $componentData = $Manifest.components[$Entry.ShortName]
    $files = @(if ($componentData) { $componentData.files | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } })
    if ($Entry.Action -eq "Retire") {
        $keptPaths = ConvertTo-ComponentPathSet -Paths @((Get-OtherComponentFiles -Manifest $KeptManifest -ShortName "").Keys)
        return @(Get-RetiredRemovalPaths -Files $files -InstallDir $InstallDir -OtherPaths $keptPaths | ForEach-Object { Join-Path $InstallDir $_ })
    }
    $package = Get-PackageByShortName -ShortName $Entry.ShortName -Packages $Packages
    if (-not $package) { return }
    if ([string]$package.ExtractStrategy -eq "NpmInstall") {
        return @(Get-NpmRequestedPackageNames -PackageConfig $package | ForEach-Object { Join-Path $InstallDir (Join-Path "node_modules" ($_ -replace '/', '\')) })
    }
    return @(Get-ComponentRemovalTargets -ShortName $Entry.ShortName -PackageConfig $package -InstallDir $InstallDir -Manifest $KeptManifest -Files $files `
            -PathDirs @(if ($componentData) { $componentData.pathDirs }) | ForEach-Object { $_.Path })
}

# 操作計画で部品のファイルを消す場所または置く場所の途中にある、bin の中のリンクを返します (ShortName / Name / Item / Target)。
# リンクの先にある利用者のファイルを、部品のファイルとして消したり、書き換えたりしないためです。
# - 消す場所は、途中のリンクだけが対象です。消すもの自体がリンクの場合は、リンクだけが取り除かれるため、対象に含めません。
# - 置く場所は、置くファイル自体がリンクの場合も対象です。ただし、置く前に同じ計画で取り除かれるリンクは含めません。
# 置く場所は、定義から分かるものを先に調べます。置く場所の下にほかのリンクがある場合だけ、配布物の中を調べます。
# 配布物の中を調べられない部品は、ファイルを置く直前に確かめます (Assert-ComponentPlacementPaths)。
function Get-ChangePlanLinkedPaths {
    param(
        [PSCustomObject]$Plan,
        [array]$Packages,
        [string]$InstallDir,
        [string]$ScriptDir,
        [hashtable]$Manifest
    )

    $keptManifest = Get-ChangePlanKeptManifest -Plan $Plan -Manifest $Manifest
    $packagesDir = Get-PackagesDirectory -ScriptDir $ScriptDir
    $cache = @{}
    $linksByDirectory = @{}
    $retiredPaths = @()
    foreach ($entry in @(@($Plan.Retire) + @($Plan.Install) + @($Plan.Reinstall) + @($Plan.Uninstall) | Where-Object { $_ })) {
        $removalPaths = @()
        if ($entry.Action -ne "Install") {
            try {
                $removalPaths = @(Get-ChangePlanRemovalPaths -Entry $entry -Packages $Packages -InstallDir $InstallDir -Manifest $Manifest -KeptManifest $keptManifest)
            } catch {
                # 中を調べられない場所は、Get-ChangePlanFilesInUse が示します。
                Write-Verbose $_.Exception.Message
            }
        }
        $links = @(Get-PathLinks -RootPath $InstallDir -Paths $removalPaths -Cache $cache)

        $package = Get-PackageByShortName -ShortName $entry.ShortName -Packages $Packages
        if ($entry.Action -eq "Retire") {
            $retiredPaths += $removalPaths
        } elseif ($package -and $entry.Action -ne "Uninstall") {
            # npm は、既存のパッケージを先に取り除きません。
            $removedSet = ConvertTo-ComponentPathSet -Paths @($retiredPaths + @(if ([string]$package.ExtractStrategy -ne "NpmInstall") { $removalPaths }))
            $isRemaining = { -not (Test-ComponentPathCovered -Path $_ -PathSet $removedSet) }
            $placementPaths = @(Get-ComponentPlacementPaths -PackageConfig $package -Packages $Packages -InstallDir $InstallDir)
            $links += @(Get-PathLinks -RootPath $InstallDir -Paths $placementPaths -IncludeSelf -Cache $cache | Where-Object $isRemaining)
            # 対象と分かったリンクと、その先は、調べる必要がありません。
            $settledSet = ConvertTo-ComponentPathSet -Paths @(@($removedSet.Keys) + $links)

            $directory = (Get-ComponentPlacementDirectory -PackageConfig $package -Packages $Packages).Directory
            $directoryPath = if ($directory) { Join-Path $InstallDir $directory } else { $InstallDir }
            if ($placementPaths.Count -gt 0 -and -not (Test-ComponentPathCovered -Path $directoryPath -PathSet $settledSet)) {
                if (-not $linksByDirectory.ContainsKey($directoryPath)) { $linksByDirectory[$directoryPath] = @(Get-DirectoryLinks -Path $directoryPath) }
                if (@($linksByDirectory[$directoryPath] | Where-Object { -not (Test-ComponentPathCovered -Path $_ -PathSet $settledSet) }).Count -gt 0) {
                    $archivePaths = @(Get-ArchivePlacementPaths -PackageConfig $package -ArchiveFile (Find-ComponentArchiveFile -PackageConfig $package -PackagesDir $packagesDir) `
                            -BinDir $InstallDir -ScriptDir $ScriptDir)
                    $links += @(Get-PathLinks -RootPath $InstallDir -Paths $archivePaths -IncludeSelf -Cache $cache | Where-Object $isRemaining)
                }
            }
        }

        foreach ($link in @($links | Select-Object -Unique)) {
            $description = Get-LinkDescription -RootPath $InstallDir -Path $link
            [PSCustomObject]@{ ShortName = $entry.ShortName; Name = $entry.Name; Item = $description.Item; Target = $description.Target }
        }
    }
}

# 操作計画で削除するファイルのうち、使用中のものを返します (ShortName / Name / Item / Unchecked)。
# 中を調べられないフォルダーと、途中のファイルの範囲を確定できていない部品 (Resolve-InterruptedComponentFiles) は、Unchecked を $true にして返します。
# 途中のファイルの範囲を確定できていない部品は、計画になくても、計画の部品がそのフォルダーを変える場合は返します。後で範囲を求めると、新しく置かれたファイルまで含まれるためです。
# 導入の前に置く先のフォルダーを列挙する部品 (Get-ComponentPlacementDirectory の ListExisting) は、削除した後に失敗しないよう、置く先も調べます。
# npm で導入する部品は、npm が既存のものを置き換えるため対象に含めません。
function Get-ChangePlanFilesInUse {
    param(
        [PSCustomObject]$Plan,
        [array]$Packages,
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    $entries = @(@($Plan.Retire) + @($Plan.Reinstall) + @($Plan.Uninstall) | Where-Object { $_ })

    $changedNames = @($entries | ForEach-Object { $_.ShortName })
    $keptManifest = Get-ChangePlanKeptManifest -Plan $Plan -Manifest $Manifest
    $removalParameters = @{ Packages = $Packages; InstallDir = $InstallDir; Manifest = $Manifest; KeptManifest = $keptManifest }

    # ユーザーに登録されているフォントのファイルは、アプリが使っていなくても OS が開いたままにするため、確認の対象から除きます。
    # 登録を解除すると放されるため、削除の処理が、ファイルを削除する前に解除します。
    $fontPaths = ConvertTo-ComponentPathSet -Paths @(Get-UserFontRegistrations | ForEach-Object { $_.Path })

    $checkedPaths = @{}
    $uncheckedNames = @{}
    foreach ($entry in $entries) {
        $componentData = $Manifest.components[$entry.ShortName]
        if ($componentData -and $componentData.placementDirectory) {
            $uncheckedNames[$entry.ShortName] = $true
            [PSCustomObject]@{ ShortName = $entry.ShortName; Name = $entry.Name; Item = $componentData.placementDirectory; Unchecked = $true }
            continue
        }

        if ($entry.Action -eq "Retire") {
            if (Test-ComponentRecordNpmManaged -ComponentData $componentData) { continue }
            $rootDir = $InstallDir
            try {
                $targetPaths = @(Get-ChangePlanRemovalPaths -Entry $entry @removalParameters)
            } catch {
                $uncheckedNames[$entry.ShortName] = $true
                [PSCustomObject]@{ ShortName = $entry.ShortName; Name = $entry.Name; Item = $_.Exception.Message; Unchecked = $true }
                continue
            }
        } else {
            $package = Get-PackageByShortName -ShortName $entry.ShortName -Packages $Packages
            if (-not $package -or [string]$package.ExtractStrategy -eq "NpmInstall") { continue }
            $rootDir = Get-ComponentRootDirectory -InstallDir $InstallDir -PackageConfig $package
            $targetPaths = @(Get-ChangePlanRemovalPaths -Entry $entry @removalParameters)
        }

        foreach ($targetPath in $targetPaths) {
            try {
                $filePaths = if (Test-Path -LiteralPath $targetPath -PathType Container) { @(Get-DirectoryFilePaths -Path $targetPath) } else { @($targetPath) }
            } catch {
                $uncheckedNames[$entry.ShortName] = $true
                [PSCustomObject]@{ ShortName = $entry.ShortName; Name = $entry.Name; Item = $_.Exception.Message; Unchecked = $true }
                continue
            }
            foreach ($filePath in $filePaths) {
                $key = ConvertTo-ComponentPathKey -Path $filePath
                if ($checkedPaths.ContainsKey($key)) { continue }
                $checkedPaths[$key] = $true
                if ($fontPaths.ContainsKey($key)) { continue }
                if (Test-FileInUse -Path $filePath) {
                    [PSCustomObject]@{ ShortName = $entry.ShortName; Name = $entry.Name; Item = $filePath.Substring($rootDir.Length).TrimStart('\', '/'); Unchecked = $false }
                }
            }
        }
    }

    $changedPaths = @($entries | ForEach-Object { if ($Manifest.components[$_.ShortName]) { $Manifest.components[$_.ShortName].files } })
    $listingErrors = @{}
    foreach ($entry in @(@($Plan.Install) + @($Plan.Reinstall) + @($Plan.Uninstall) | Where-Object { $_ })) {
        $package = Get-PackageByShortName -ShortName $entry.ShortName -Packages $Packages
        if (-not $package) { continue }
        $placement = Get-ComponentPlacementDirectory -PackageConfig $package -Packages $Packages
        if (-not $placement.Directory) { continue }
        if ($placement.OwnsDirectory) { $changedPaths += $placement.Directory }
        if ($entry.Action -eq "Uninstall" -or -not $placement.ListExisting -or $uncheckedNames.ContainsKey($entry.ShortName)) { continue }

        $directoryPath = Join-Path $InstallDir $placement.Directory
        if (-not $listingErrors.ContainsKey($directoryPath)) {
            $listingErrors[$directoryPath] = ""
            try {
                if (Test-Path -LiteralPath $directoryPath -PathType Container) { Get-DirectoryFilePaths -Path $directoryPath | Out-Null }
            } catch {
                $listingErrors[$directoryPath] = $_.Exception.Message
            }
        }
        if ($listingErrors[$directoryPath]) {
            [PSCustomObject]@{ ShortName = $entry.ShortName; Name = $entry.Name; Item = $listingErrors[$directoryPath]; Unchecked = $true }
        }
    }

    $changedSet = ConvertTo-ComponentPathSet -Paths $changedPaths
    foreach ($shortName in @($Manifest.components.Keys | Where-Object { $changedNames -notcontains $_ } | Sort-Object)) {
        $directory = $Manifest.components[$shortName].placementDirectory
        if ($directory -and (Test-ComponentPathCovered -Path $directory -PathSet $changedSet)) {
            $package = Get-PackageByShortName -ShortName $shortName -Packages $Packages
            [PSCustomObject]@{ ShortName = $shortName; Name = $(if ($package) { [string]$package.Name } else { $shortName }); Item = $directory; Unchecked = $true }
        }
    }
}

# 操作計画を実行します。
# 戻り値: Success / Aborted / Results。変更を始める前の確認で止まった場合は、NotStarted = $true と、MissingSources、LinkedPaths、FilesInUse のどれかを返します。
# MissingSources の KeepNames は、その配布物なしで進めるために「今のまま」にする部品の名前です (部品自身を「今のまま」にすればよい場合は空)。
# ReplacesRetired と StillRequired のどちらかが $true の場合は、「今のまま」では進められず、配布物が要ります。
# 依存先の処理が失敗した場合、そのコンポーネントを必要とする後続処理はスキップします。
# マニフェストは各操作の完了ごとに保存し、保存に失敗した時点で処理を中断します。
# バッチ全体の自動ロールバックは行わず、完了済みの操作と失敗箇所を結果として返します。
# SkipRegistration を指定すると、インストールと再インストールで、ユーザーの環境変数、PATH、データの保存先を設定しません (Install-Component を参照)。
function Invoke-ComponentChangePlan {
    param(
        [PSCustomObject]$Plan,
        [array]$Packages,
        [string]$InstallDir,
        [string]$ScriptDir,
        [hashtable]$Manifest,
        [switch]$SkipRegistration
    )

    $results = @()
    $failed = @{}
    $aborted = $false
    $abortMessage = "マニフェストを保存できませんでした"
    $removalFailedMessage = "ファイルを削除できませんでした。このフォルダーのツールを終了してから、もう一度適用してください"

    # 新規インストールと再インストールを一括で依存順に整列します (修復前の依存先を用いた新規インストールを防止)。
    $deploymentEntries = @($Plan.Install) + @($Plan.Reinstall)
    $deploymentOrder = Resolve-DependencyOrder -ShortNames @($deploymentEntries | ForEach-Object { $_.ShortName }) -Packages $Packages
    if (-not $Plan.Success -or -not $deploymentOrder.Success) {
        return [PSCustomObject]@{ Success = $false; Aborted = $true; Results = @() }
    }

    # 古いファイルを削除してから配布物の不足や使用中のファイルが分かると、ツールを使えない状態で止まります。
    # それを防ぐため、ファイルと記録を変える前に、必要な配布物をすべてそろえ、部品のファイルの場所がリンクの先にならないことと、削除するファイルがどれも使用中でないことを確かめます。
    # Python が壊れている間は pip の部品も使えないため、一緒に再インストールする部品も、使えない部品として扱います。
    $pythonIsBroken = @($Plan.Reinstall | Where-Object { $_.ShortName -eq "python" -and $_.IsBroken }).Count -gt 0
    $missingSources = @(Get-ChangePlanMissingSources -ShortNames @($deploymentOrder.Order | Where-Object { @($deploymentEntries | ForEach-Object { $_.ShortName }) -contains $_ }) `
        -DeferrableShortNames @(@($Plan.Install) + @($Plan.Reinstall | Where-Object { $_.IsBroken -or $pythonIsBroken }) | Where-Object { $_ } | ForEach-Object { $_.ShortName }) -Packages $Packages -InstallDir $InstallDir -ScriptDir $ScriptDir)
    $linkedPaths = @()
    if ($missingSources.Count -eq 0) {
        $linkedPaths = @(Get-ChangePlanLinkedPaths -Plan $Plan -Packages $Packages -InstallDir $InstallDir -ScriptDir $ScriptDir -Manifest $Manifest)
    }
    $filesInUse = @()
    if ($missingSources.Count -eq 0 -and $linkedPaths.Count -eq 0) {
        $filesInUse = @(Get-ChangePlanFilesInUse -Plan $Plan -Packages $Packages -InstallDir $InstallDir -Manifest $Manifest)
    }
    $offline = Test-DevbinOfflineMode -PackagesDir (Get-PackagesDirectory -ScriptDir $ScriptDir)
    foreach ($source in $missingSources) {
        $entry = $deploymentEntries | Where-Object { $_.ShortName -eq $source.ShortName } | Select-Object -First 1
        $keepNames = @(if ($entry) { $entry.KeepNames } else {
            # 計画に入らない、packages のファイルを使う依存部品 (pip 本体など) は、計画の中の、それを使う部品を示します。
            $users = @(Get-HiddenComponentUsers -ShortName $source.ShortName -Packages $Packages)
            $deploymentEntries | Where-Object { $users -contains $_.ShortName } | ForEach-Object { $_.Name }
        })
        $source | Add-Member -NotePropertyName KeepNames -NotePropertyValue $keepNames
        $source | Add-Member -NotePropertyName ReplacesRetired -NotePropertyValue ([bool]$entry.ReplacesRetired)
        # 表示しない部品は、オンラインでは、使う部品が「今のまま」でも更新します。
        $package = Get-PackageByShortName -ShortName $source.ShortName -Packages $Packages
        $source | Add-Member -NotePropertyName StillRequired -NotePropertyValue ([bool]($entry -and $package.Hidden -and -not $offline))
    }
    if ($missingSources.Count -gt 0 -or $linkedPaths.Count -gt 0 -or $filesInUse.Count -gt 0) {
        return [PSCustomObject]@{
            Success        = $false
            Aborted        = $true
            NotStarted     = $true
            MissingSources = $missingSources
            LinkedPaths    = $linkedPaths
            FilesInUse     = $filesInUse
            Offline        = $offline
            Results        = @()
        }
    }

    # 廃止した部品を最初に削除します。新しい部品が同じファイルを置く場合に、後から削除すると新しいファイルまで失われるためです。
    # 削除できない場合は、以降の操作を行いません。古い部品と新しい部品が混ざることを防ぎ、記録を使って続きから適用し直せるようにするためです。
    foreach ($entry in @($Plan.Retire | Where-Object { $_ })) {
        $hasFileRecord = @($Manifest.components[$entry.ShortName].files | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count -gt 0
        $removalOutcome = @{}
        if (-not (Remove-RetiredComponent -ShortName $entry.ShortName -Packages $Packages -InstallDir $InstallDir -Manifest $Manifest -Outcome $removalOutcome)) {
            $results += New-ComponentChangeResult `
                -Status $(if ($removalOutcome.RecordFailed) { "Aborted" } else { "Failed" }) `
                -ShortName $entry.ShortName `
                -Message $(if ($removalOutcome.RecordFailed) { $abortMessage } else { $removalFailedMessage })
            return [PSCustomObject]@{ Success = $false; Aborted = $true; Results = @($results) }
        }
        if (-not (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest)) {
            $results += New-ComponentChangeResult -Status "Aborted" -ShortName $entry.ShortName -Message $abortMessage
            return [PSCustomObject]@{ Success = $false; Aborted = $true; Results = @($results) }
        }
        $results += New-ComponentChangeResult `
            -Status "Retired" `
            -ShortName $entry.ShortName `
            -Message $(if ($hasFileRecord) { "" } else { "登録だけを解除しました。ファイルの記録がないため、本体が残っている場合があります" })
    }

    foreach ($shortName in $deploymentOrder.Order) {
        $entry = $deploymentEntries | Where-Object { $_.ShortName -eq $shortName } | Select-Object -First 1
        if (-not $entry) { continue }
        $package = Get-PackageByShortName -ShortName $entry.ShortName -Packages $Packages
        $deps = if ($package -and $package.ContainsKey("DependsOn")) { @($package.DependsOn) } else { @() }
        $blockedBy = @($deps | Where-Object { $failed.ContainsKey($_) })
        if ($blockedBy.Count -gt 0) {
            $failed[$entry.ShortName] = $true
            $results += New-ComponentChangeResult `
                -Status "Skipped" `
                -ShortName $entry.ShortName `
                -Message "依存先の失敗によりスキップしました: $($blockedBy -join ', ')"
            continue
        }

        # 依存関係は計画側で展開済みのため、-SkipDeps を指定して実行します。
        $updateOutcome = @{}
        if ($entry.Action -eq "Reinstall") {
            $succeeded = Update-Component -ShortName $entry.ShortName -Packages $Packages `
                -InstallDir $InstallDir -ScriptDir $ScriptDir -Manifest $Manifest -SkipRegistration:$SkipRegistration -Outcome $updateOutcome
        } else {
            $succeeded = Install-Component `
                -ShortName $entry.ShortName `
                -Packages $Packages `
                -InstallDir $InstallDir `
                -ScriptDir $ScriptDir `
                -Manifest $Manifest `
                -SkipDeps `
                -SkipRegistration:$SkipRegistration `
                -Outcome $updateOutcome
        }

        # 既存のファイルを削除できない場合は、廃止した部品と同じく、記録を残したまま以降の操作を行いません。
        if ($updateOutcome.RemovalFailed) {
            $results += New-ComponentChangeResult -Status "Failed" -ShortName $entry.ShortName -Message $removalFailedMessage
            $aborted = $true
            break
        }

        # 成功した場合は「作業中」の印を消すため、失敗した場合は途中のファイルの記録を直すために保存します。
        if ($updateOutcome.RecordFailed -or -not (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest)) {
            $results += New-ComponentChangeResult -Status "Aborted" -ShortName $entry.ShortName -Message $abortMessage
            $aborted = $true
            break
        }
        if ($succeeded) {
            $resultStatus = if ($entry.Action -eq "Reinstall") { "Reinstalled" } else { "Installed" }
            $results += New-ComponentChangeResult -Status $resultStatus -ShortName $entry.ShortName
        } else {
            $failed[$entry.ShortName] = $true
            $results += New-ComponentChangeResult -Status "Failed" -ShortName $entry.ShortName `
                -Message $(if ($updateOutcome.FailureMessage) { $updateOutcome.FailureMessage } else { "インストールに失敗しました" }) `
                -SourceFailure $updateOutcome.SourceFailure
        }
    }

    if (-not $aborted) {
        foreach ($entry in $Plan.Uninstall) {
            # レガシーコンポーネントはマニフェストに記録されていないため、削除処理が早期復帰しないよう記録を作ります。
            $package = Get-PackageByShortName -ShortName $entry.ShortName -Packages $Packages
            if ($entry.IsLegacy -and $package) {
                Add-ComponentToManifest `
                    -Manifest $Manifest `
                    -ShortName $entry.ShortName `
                    -Version $(if ($package.ContainsKey("Version")) { [string]$package.Version } else { "" }) `
                    -ArchiveFile "(legacy)" `
                    -Files @() `
                    -PathDirs $(if ($package.ContainsKey("PathDirs")) { @($package.PathDirs) } else { @() }) `
                    -EnvVars $(if ($package.ContainsKey("EnvVars")) { $package.EnvVars } else { @{} })
            }

            $removalOutcome = @{}
            $succeeded = Uninstall-Component `
                -ShortName $entry.ShortName `
                -Packages $Packages `
                -InstallDir $InstallDir `
                -ScriptDir $ScriptDir `
                -Manifest $Manifest `
                -Force `
                -Outcome $removalOutcome

            if ($succeeded) {
                if (-not (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest)) {
                    $results += New-ComponentChangeResult -Status "Aborted" -ShortName $entry.ShortName -Message $abortMessage
                    $aborted = $true
                    break
                }
                $results += New-ComponentChangeResult -Status "Uninstalled" -ShortName $entry.ShortName
            } else {
                # 記録を保存できない場合は何も変えていないため、記録がなかった部品は、元の状態に戻します。
                if ($entry.IsLegacy -and $removalOutcome.RecordFailed) { Remove-ComponentFromManifest -Manifest $Manifest -ShortName $entry.ShortName }
                # 削除できない場合は、廃止した部品と同じく、記録を残して以降の操作を行いません。
                $results += New-ComponentChangeResult `
                    -Status $(if ($removalOutcome.RecordFailed) { "Aborted" } else { "Failed" }) `
                    -ShortName $entry.ShortName `
                    -Message $(if ($removalOutcome.RecordFailed) { $abortMessage } else { $removalFailedMessage })
                $aborted = $true
                break
            }
        }
    }

    # 選択が外された Broken の項目は、ファイルを変更せず、マニフェストの登録だけを解除します。
    $forgetEntries = @($Plan.Forget | Where-Object { $_ })
    if (-not $aborted -and $forgetEntries.Count -gt 0) {
        foreach ($entry in $forgetEntries) {
            Remove-ComponentFromManifest -Manifest $Manifest -ShortName $entry.ShortName
            if (-not (Write-Manifest -InstallDir $InstallDir -Manifest $Manifest)) {
                $results += New-ComponentChangeResult -Status "Aborted" -ShortName $entry.ShortName -Message $abortMessage
                $aborted = $true
                break
            }
            $results += New-ComponentChangeResult -Status "Forgotten" -ShortName $entry.ShortName -Message "登録を解除しました (ファイルは変更していません)"
        }
        # 登録を解除した項目の PATH を管理対象から外します。
        if (-not $SkipRegistration) { Sync-ComponentManagerPath -InstallDir $InstallDir -Packages $Packages -Manifest $Manifest }
    }

    $succeededAll = ($aborted -eq $false) -and (@($results | Where-Object { $_.Status -eq "Failed" -or $_.Status -eq "Skipped" }).Count -eq 0)

    return [PSCustomObject]@{
        Success = $succeededAll
        Aborted = $aborted
        Results = @($results)
    }
}

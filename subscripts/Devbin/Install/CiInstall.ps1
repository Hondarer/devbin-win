# CiInstall.ps1
# GitHub Actions のランナーへの、画面を出さない導入
#
# 道具の名前を検査し、画面での導入と同じ計画と処理で導入してから、後のステップの PATH と環境変数を GitHub Actions のファイルへ書きます。
# Windows のユーザーの環境変数は、同じジョブのほかのステップに届かないため、変更しません。
# see: https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands

# 指定された名前を調べ、依存する道具を加えて、導入の順に並べます。
# 名前は空白または改行で区切ります。重複は 1 つにまとめます。
# 戻り値: Success / Errors / ShortNames (依存先を優先する順序)
function Resolve-CiToolSelection {
    param(
        [string]$Tools,
        [array]$Packages
    )

    $names = @($Tools -split '\s+' | Where-Object { $_ } | Select-Object -Unique)
    if ($names.Count -eq 0) {
        return [PSCustomObject]@{ Success = $false; Errors = @("道具の名前が指定されていません"); ShortNames = @() }
    }

    $errors = @()
    $selected = @()
    foreach ($name in $names) {
        $package = Get-PackageByShortName -ShortName $name -Packages $Packages
        if ($package) {
            $selected += [string]$package.ShortName
        } else {
            $errors += "packages.psd1 に定義がない道具です: $name"
        }
    }
    if ($errors.Count -gt 0) {
        return [PSCustomObject]@{ Success = $false; Errors = $errors; ShortNames = @() }
    }

    $resolution = Resolve-DependencyOrder -ShortNames @($selected | Select-Object -Unique) -Packages $Packages
    return [PSCustomObject]@{ Success = $resolution.Success; Errors = @($resolution.Errors); ShortNames = @($resolution.Order) }
}

# 指定した道具と依存する道具だけの変更の計画を作ります。
# 導入済みで版が古いものと壊れているものは入れ直し、指定していない導入済みの道具は、削除も更新もしません。
# ランナーに同じコマンドがあっても導入するため、メニューの無効化の条件 (DisableIfCommand など) は使いません。
function New-CiChangePlan {
    param(
        [string[]]$ShortNames,
        [array]$Packages,
        [hashtable]$Manifest,
        [string]$InstallDir,
        [string]$PackagesDir
    )

    $statuses = @{}
    $checked = @{}
    $reinstall = @{}
    $items = @()
    foreach ($shortName in $ShortNames) {
        $package = Get-PackageByShortName -ShortName $shortName -Packages $Packages
        $status = Get-ComponentStatus -Manifest $Manifest -InstallDir $InstallDir -PackageConfig $package -PackagesDir $PackagesDir
        $statuses[$shortName] = $status
        $checked[$shortName] = $true
        $reinstall[$shortName] = (@("Updateable", "Broken", "Legacy") -contains $status)
        $items += $package
    }

    # 入れ直す道具のディレクトリの中にある、指定していない導入済みの道具 (python3 の中の pip の部品など) は、入れ直すと消えます。
    # 残すために、計画に加えて一緒に入れ直します (New-ComponentChangePlan が、依存先と一緒に消えるものを再インストールします)。
    $reinstalledItems = @($items | Where-Object { $reinstall[[string]$_.ShortName] })
    foreach ($package in $Packages) {
        $shortName = [string]$package.ShortName
        if ($statuses.ContainsKey($shortName) -or -not $Manifest.components.ContainsKey($shortName)) { continue }
        $parent = $reinstalledItems | Where-Object {
            @($package.DependsOn) -contains [string]$_.ShortName -and (Test-ComponentInsideTargetDirectory -PackageConfig $package -ParentConfig $_)
        } | Select-Object -First 1
        if (-not $parent) { continue }
        $statuses[$shortName] = Get-ComponentStatus -Manifest $Manifest -InstallDir $InstallDir -PackageConfig $package -PackagesDir $PackagesDir
        $checked[$shortName] = $true
        $items += $package
    }

    # 一覧のほかの道具を「廃止した部品」と判定しないよう、パッケージ定義は絞らずに渡します。
    $plan = New-ComponentChangePlan -Packages $Packages -Items $items -Checked $checked -Reinstall $reinstall -Statuses $statuses `
        -Manifest $Manifest -InstallDir $InstallDir -PackagesDir $PackagesDir

    # 計画には、指定した道具からは使われない表示しない部品 (Hidden) の削除も含まれます。指定していない道具は変えないため、除きます。
    $plan.Retire = @()
    $plan.Uninstall = @()
    $plan.Forget = @()
    $plan.IsEmpty = (@($plan.Install).Count + @($plan.Reinstall).Count -eq 0)
    return $plan
}

# 配布物を用意できない理由を、エラーの表示に変えます。Failure は New-PackageSourceFailure のオブジェクトです。
function Get-CiSourceErrorMessage {
    param(
        [string]$ShortName,
        [PSCustomObject]$Failure,
        [string]$Fallback = ""
    )

    if ($Failure -and $Failure.ExpectedSha256) {
        return "$ShortName の SHA-256 が一致しません (定義: $($Failure.ExpectedSha256)、実際: $($Failure.ActualSha256))"
    }
    return "$ShortName を取得できません: $(if ($Failure) { $Failure.Message } else { $Fallback })"
}

# 計画の実行の結果から、失敗した道具のエラーの表示をすべて求めます。
function Get-CiInstallErrors {
    param([PSCustomObject]$Outcome)

    $messages = @(
        foreach ($source in @($Outcome.MissingSources | Where-Object { $_ })) {
            Get-CiSourceErrorMessage -ShortName $source.ShortName -Failure $source.Failure -Fallback $source.Item
        }
        foreach ($item in @(@($Outcome.LinkedPaths) + @($Outcome.FilesInUse) | Where-Object { $_ })) {
            Write-Host "  $($item.ShortName): 変更できないファイルまたはフォルダーがあります: $($item.Item)" -ForegroundColor Red
            "$($item.ShortName) を導入できません"
        }
        foreach ($result in @($Outcome.Results | Where-Object { $_ -and @("Failed", "Skipped", "Aborted") -contains $_.Status })) {
            Write-Host "  $($result.Status): $($result.ShortName) - $($result.Message)" -ForegroundColor Red
            if ($result.SourceFailure) {
                Get-CiSourceErrorMessage -ShortName $result.ShortName -Failure $result.SourceFailure
            } else {
                "$($result.ShortName) を導入できません"
            }
        }
    )
    if ($messages.Count -eq 0) { $messages = @("道具を導入できません") }
    return @($messages | Select-Object -Unique)
}

# DetectFiles のファイルがすべてあるかを調べ、足りない道具のエラーの表示を返します。
# 画面での状態の判定は 1 つでもあれば導入済みとしますが、CI では、足りないまま後のステップへ進まないよう、すべてを確かめます。
function Get-CiMissingFileErrors {
    param(
        [string[]]$ShortNames,
        [array]$Packages,
        [string]$InstallDir
    )

    foreach ($shortName in $ShortNames) {
        $package = Get-PackageByShortName -ShortName $shortName -Packages $Packages
        $rootDir = Get-ComponentRootDirectory -InstallDir $InstallDir -PackageConfig $package
        $missing = @($package.DetectFiles | Where-Object { $_ -and -not (Test-Path -LiteralPath (Join-Path $rootDir $_) -PathType Leaf) })
        if ($missing.Count -gt 0) { "$shortName の導入後のファイルがありません: $($missing -join ', ')" }
    }
}

# GITHUB_PATH に書くディレクトリを、書く順に返します。
# 後に書いた行ほど PATH の前に来ます。画面で導入した場合と同じ PATH の順序にするため、その逆順に並べます。
# 順序は、PathPosition が Append の道具、ほかの道具 (定義の逆順)、導入先です。
# 同じジョブで 2 回目に呼ばれた場合も全体の順序を保つため、指定した道具だけでなく、導入済みのすべての道具を書きます。同じ行は、後のものが有効です。
# SkipIfCommand は使いません。ランナーには python や dotnet が入っているため、使うと devbin-win のものが PATH に加わりません。
# see: https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands#adding-a-system-path
# see: https://github.com/actions/runner/blob/main/src/Runner.Worker/Handlers/Handler.cs (AddPrependPathToEnvironment)
function Get-CiPathLines {
    param(
        [array]$Packages,
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    $pathPackages = @(foreach ($package in $Packages) {
        $copy = $package.Clone()
        $copy.Remove("SkipIfCommand")
        $copy
    })
    $installedShortNames = @($Manifest.components.Keys | Where-Object { -not (Test-ComponentInProgress -Manifest $Manifest -ShortName $_) })
    $value = Get-ManagedUserPathValue -CurrentPath "" -InstallDir $InstallDir -Packages $pathPackages -InstalledShortNames $installedShortNames -IncludeBaseDir

    $lines = @($value -split ';' | Where-Object { $_ })
    [array]::Reverse($lines)
    return $lines
}

# GITHUB_ENV に書く「名前=値」の行を返します。値は、導入の記録にある、道具の EnvVars から求めた値です。
function Get-CiEnvLines {
    param([hashtable]$Manifest)

    $values = @{}
    foreach ($shortName in $Manifest.components.Keys) {
        if (Test-ComponentInProgress -Manifest $Manifest -ShortName $shortName) { continue }
        $envVars = $Manifest.components[$shortName].envVars
        foreach ($name in @($envVars.Keys | Where-Object { $_ })) { $values[$name] = $envVars[$name] }
    }
    foreach ($name in @($values.Keys | Sort-Object)) { "$name=$($values[$name])" }
}

# GitHub Actions のファイルの末尾に行を加えます。
# Windows PowerShell 5.1 の既定の文字コードは UTF-8 ではなく、-Encoding UTF8 は BOM を付けるため、BOM なしの UTF-8 を明示します。
function Add-CiCommandLines {
    param(
        [string]$Path,
        [string[]]$Lines = @()
    )

    if ($Lines.Count -eq 0) { return }
    [System.IO.File]::AppendAllText($Path, ($Lines -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
}

# 指定した道具を導入し、PathFile (GITHUB_PATH) と EnvFile (GITHUB_ENV) へ書きます。
# 失敗した場合は、どちらのファイルにも何も書きません。
# 戻り値: Success / Errors (失敗の理由の配列)
function Invoke-CiToolInstall {
    param(
        [string]$Tools,
        [PSCustomObject]$Context,
        [string]$PathFile,
        [string]$EnvFile
    )

    $catalog = Import-PackageCatalog -Path $Context.ConfigPath
    if (-not $catalog.Success) {
        return [PSCustomObject]@{ Success = $false; Errors = @($catalog.Errors) }
    }
    $packages = $catalog.Packages

    $selection = Resolve-CiToolSelection -Tools $Tools -Packages $packages
    if (-not $selection.Success) {
        return [PSCustomObject]@{ Success = $false; Errors = @($selection.Errors) }
    }

    $installDir = $Context.InstallDir
    $initialized = Initialize-ComponentManifest -InstallDir $installDir -Packages $packages
    if (-not $initialized.Saved) {
        return [PSCustomObject]@{ Success = $false; Errors = @("導入の記録を保存できません: $(Get-ManifestPath $installDir)") }
    }
    $manifest = $initialized.Manifest

    $plan = New-CiChangePlan -ShortNames $selection.ShortNames -Packages $packages -Manifest $manifest `
        -InstallDir $installDir -PackagesDir $Context.PackagesDir
    if (-not $plan.Success) {
        return [PSCustomObject]@{ Success = $false; Errors = @($plan.Errors) }
    }

    if (-not $plan.IsEmpty) {
        # wheel は、計画にある pip の部品の分だけを取得します。
        $plannedNames = @(@($plan.Install) + @($plan.Reinstall) | Where-Object { $_ } | ForEach-Object { $_.ShortName })
        $outcome = Invoke-ComponentChangePlan -Plan $plan -Packages (Select-PackagesForPipAcquisition -Packages $packages -ShortNames $plannedNames) `
            -InstallDir $installDir -ScriptDir $Context.SubscriptsDir -Manifest $manifest -SkipRegistration
        if (-not $outcome.Success) {
            return [PSCustomObject]@{ Success = $false; Errors = @(Get-CiInstallErrors -Outcome $outcome) }
        }
    }

    $missingFileErrors = @(Get-CiMissingFileErrors -ShortNames $selection.ShortNames -Packages $packages -InstallDir $installDir)
    if ($missingFileErrors.Count -gt 0) {
        return [PSCustomObject]@{ Success = $false; Errors = $missingFileErrors }
    }

    # 途中で失敗して片方だけを書くことがないよう、内容をすべて求めてから書きます。
    $pathLines = @(Get-CiPathLines -Packages $packages -InstallDir $installDir -Manifest $manifest)
    $envLines = @(Get-CiEnvLines -Manifest $manifest)
    Add-CiCommandLines -Path $PathFile -Lines $pathLines
    Add-CiCommandLines -Path $EnvFile -Lines $envLines

    Write-Host ""
    Write-Host "導入した道具:"
    $width = ($selection.ShortNames | Measure-Object -Property Length -Maximum).Maximum
    foreach ($shortName in $selection.ShortNames) {
        Write-Host ("  $($shortName.PadRight($width))  $($manifest.components[$shortName].version)".TrimEnd())
    }
    return [PSCustomObject]@{ Success = $true; Errors = @() }
}

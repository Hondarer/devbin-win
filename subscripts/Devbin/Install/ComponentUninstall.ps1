# ComponentUninstall.ps1
# コンポーネントのアンインストールおよび孤立した依存コンポーネントのクリーンアップ

# 単一のコンポーネントをアンインストールします。
# ファイルを削除できない場合は、適用し直せるよう、環境変数を変えず、記録に「作業中」の印を残して $false を返します。
function Uninstall-Component {
    param(
        [string]$ShortName,
        [array]$Packages,
        [string]$InstallDir,
        [hashtable]$Manifest,
        [string]$ScriptDir = "",
        [switch]$Force,
        # 呼び出し元へ失敗の種類を返します (削除の失敗は RemovalFailed、記録の保存の失敗は RecordFailed)。
        [hashtable]$Outcome = @{}
    )

    $pkg = Get-PackageByShortName -ShortName $ShortName -Packages $Packages
    if (-not $pkg) {
        Write-Host "Error: Package '$ShortName' not found" -ForegroundColor Red
        return $false
    }

    if (-not (Test-ComponentInstalled -Manifest $Manifest -ShortName $ShortName -Packages $Packages -InstallDir $InstallDir)) {
        Write-Host "  '$ShortName' はインストールされていません" -ForegroundColor Cyan
        return $true
    }

    # 当該コンポーネントに依存している他のコンポーネントを確認します。
    if (-not $Force) {
        $dependents = Get-Dependents -ShortName $ShortName -Packages $Packages -Manifest $Manifest -InstallDir $InstallDir
        if ($dependents.Count -gt 0) {
            $depNames = $dependents | ForEach-Object {
                $d = Get-PackageByShortName -ShortName $_ -Packages $Packages
                if ($d) { $d.Name } else { $_ }
            }
            Write-Host ""
            Write-Host "警告: 次のコンポーネントが '$($pkg.Name)' に依存しています:" -ForegroundColor Yellow
            foreach ($dn in $depNames) {
                Write-Host "  - $dn" -ForegroundColor Yellow
            }
            if (-not (Read-ConfirmationKey -Prompt "アンインストールを続行しますか? [y/N/Esc] ")) {
                Write-Host "キャンセルしました"
                return $false
            }
        }
    }

    Write-Host ""
    Write-Host "=== $($pkg.Name) をアンインストール中 ==="
    Write-Host ""

    # 途中で止まった場合に見分けられるよう、先に「作業中」の印を保存します。
    $files = @(Get-ComponentRecordedFiles -ShortName $ShortName -PackageConfig $pkg -InstallDir $InstallDir -Manifest $Manifest)
    if (-not (Start-ComponentChange -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest -Files $files)) {
        $Outcome.RecordFailed = $true
        return $false
    }

    $componentData = $Manifest.components[$ShortName]
    if ($pkg.ExtractStrategy -eq "NpmInstall") {
        # 利用者の npm uninstall -g と同じ操作です。本体と NpmDependencies を削除し、依存関係の整理は npm に委ねます。
        $removed = Uninstall-NpmGlobalPackages `
            -NpmCommandPath (Join-Path $InstallDir "npm.cmd") `
            -BinDir $InstallDir `
            -PackageNames @(Get-NpmRequestedPackageNames -PackageConfig $pkg)
    } else {
        Write-Host "  ファイルを削除中..."

        $removed = Remove-ComponentInstalledFiles `
            -ShortName $ShortName `
            -PackageConfig $pkg `
            -InstallDir $InstallDir `
            -Manifest $Manifest `
            -Files $files
    }
    if (-not $removed) {
        $Outcome.RemovalFailed = $true
        return $false
    }

    # コンポーネントに関連する環境変数を削除します。
    $envVarsConfig = if ($pkg.ContainsKey("EnvVars")) { $pkg.EnvVars } else { @{} }
    $hasBrowserConfig = Test-ComponentUsesEdge -PackageConfig $pkg
    if ($envVarsConfig.Count -gt 0 -or $hasBrowserConfig) {
        Write-Host ""
        Write-Host "  環境変数を削除中..."
        $componentEnvVars = @{}
        if ($componentData.envVars) {
            $componentEnvVars = $componentData.envVars
        }
        $skipEnvironmentKeys = @()
        if ($hasBrowserConfig) {
            foreach ($otherShortName in $Manifest.components.Keys) {
                if ($otherShortName -eq $ShortName) {
                    continue
                }
                $otherPackage = Get-PackageByShortName -ShortName $otherShortName -Packages $Packages
                if ($otherPackage -and $otherPackage.ContainsKey("Browser") -and [string]$otherPackage.Browser -eq "Edge") {
                    $skipEnvironmentKeys += @("BROWSER_PATH", "PUPPETEER_EXECUTABLE_PATH")
                    break
                }
            }
        }
        Remove-ComponentEnvVars -InstallDir $InstallDir -PackageConfig $pkg -AppliedEnvVars $componentEnvVars -SkipKeys $skipEnvironmentKeys
    }

    # マニフェストからコンポーネントの登録を解除します。
    Remove-ComponentFromManifest -Manifest $Manifest -ShortName $ShortName

    # data 配下の保存先を指す環境変数を解除します。data 自体は完全アンインストールまで残します。
    try {
        $storageEnvNames = @(Remove-DevbinComponentStorage -ShortName $ShortName -InstalledShortNames @($Manifest.components.Keys))
        if ($ShortName -eq "vscode" -and (Remove-DevbinVSCodeData)) {
            $storageEnvNames += "VSCODE_PORTABLE"
        }
        if ($storageEnvNames.Count -gt 0) {
            Write-Host "  ユーザー データの保存先の設定を解除しました: $($storageEnvNames -join ', ')"
            Sync-EnvironmentVariables -VariableNames $storageEnvNames -Indent 4 | Out-Null
        }
    } catch {
        Write-Host "    Warning: ユーザー データの保存先を解除できません: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    Write-Host ""
    Write-Host "  PATH を更新中..."
    Sync-ComponentManagerPath -InstallDir $InstallDir -Packages $Packages -Manifest $Manifest

    if ($ScriptDir) {
        Invoke-PackageLifecycleScripts `
            -PackageConfig $pkg `
            -Phase "Uninstall" `
            -InstallDir $InstallDir `
            -ScriptDir $ScriptDir
    }

    # 参照元が存在しなくなった非表示の依存コンポーネントを自動的にアンインストールします。
    # この部品の登録を解除した記録が保存されるため、この部品の処理がすべて終わってから行います。
    Remove-OrphanDependencies -UninstalledShortName $ShortName -Packages $Packages -InstallDir $InstallDir -Manifest $Manifest

    Write-Host ""
    Write-Host "  $($pkg.Name) のアンインストールが完了しました"

    return $true
}

# 廃止した部品の記録から、削除するパスの一覧を求めます。
# ほかの部品の記録にもあるファイルは除きます。ディレクトリだけを記録した部品で、その配下にほかの部品のファイルがある場合は、
# ディレクトリごと削除できないため、残すファイルを除いた一覧に展開します。
function Get-RetiredRemovalPaths {
    param(
        [string[]]$Files,
        [string]$InstallDir,
        [hashtable]$OtherPaths
    )

    foreach ($file in $Files) {
        $key = ConvertTo-ComponentPathKey -Path $file
        if ($OtherPaths.ContainsKey($key)) { continue }

        $fullPath = Join-Path $InstallDir $file
        if (-not (Test-Path -LiteralPath $fullPath -PathType Container)) {
            $file
            continue
        }
        $nestedPaths = ConvertTo-ComponentPathSet -Paths @($OtherPaths.Keys | Where-Object { $_.StartsWith("$key\", [System.StringComparison]::Ordinal) })
        if ($nestedPaths.Count -eq 0) {
            $file
            continue
        }

        foreach ($filePath in @(Get-DirectoryFilePaths -Path $fullPath)) {
            $relativePath = $filePath.Substring($InstallDir.Length).TrimStart('\', '/')
            if (-not (Test-ComponentPathCovered -Path $relativePath -PathSet $nestedPaths)) {
                $relativePath
            }
        }
    }
}

# 廃止した部品 (パッケージ定義にない部品) を、導入の記録だけを使って削除します。
# 戻り値: 削除できれば $true。ファイルが残れば $false を返し、適用し直せるよう、「作業中」の印を付けた記録を残します。
function Remove-RetiredComponent {
    [CmdletBinding()]
    param(
        [string]$ShortName,
        [array]$Packages,
        [string]$InstallDir,
        [hashtable]$Manifest,
        # 呼び出し元へ失敗の種類を返します (削除の失敗は RemovalFailed、記録の保存の失敗は RecordFailed)。
        [hashtable]$Outcome = @{}
    )

    $componentData = $Manifest.components[$ShortName]
    $otherNames = @($Manifest.components.Keys | Where-Object { $_ -ne $ShortName })
    $files = @($componentData.files | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $otherPaths = ConvertTo-ComponentPathSet -Paths @((Get-OtherComponentFiles -Manifest $Manifest -ShortName $ShortName).Keys)

    Write-Host ""
    Write-Host "=== 廃止した部品 $ShortName を削除中 ==="
    Write-Host ""

    if (-not (Start-ComponentChange -ShortName $ShortName -InstallDir $InstallDir -Manifest $Manifest -Files $files)) {
        $Outcome.RecordFailed = $true
        return $false
    }

    try {
        $removalPaths = @(Get-RetiredRemovalPaths -Files $files -InstallDir $InstallDir -OtherPaths $otherPaths)
    } catch {
        Write-Host "    Error: フォルダーの中を調べられません: $($_.Exception.Message)" -ForegroundColor Red
        $Outcome.RemovalFailed = $true
        return $false
    }
    if (Test-ComponentRecordNpmManaged -ComponentData $componentData) {
        # npm で導入した部品は、パッケージのディレクトリ (node_modules\<名前>) を記録しています。
        $packageNames = @($removalPaths | ForEach-Object { ($_ -replace '\\', '/') -replace '^node_modules/', '' })
        if ($packageNames.Count -gt 0) {
            Uninstall-NpmGlobalPackages `
                -NpmCommandPath (Join-Path $InstallDir "npm.cmd") `
                -BinDir $InstallDir `
                -PackageNames $packageNames | Out-Null
        }
    } else {
        Remove-FontRegistrationsPointingToPath -Path @($removalPaths | ForEach-Object { Join-Path $InstallDir $_ })
        foreach ($path in $removalPaths) {
            Remove-ComponentPath -Path (Join-Path $InstallDir $path) -Name $path | Out-Null
        }
    }

    $remaining = @($removalPaths | Where-Object { Resolve-ExistingPath -Path (Join-Path $InstallDir $_) })
    if ($remaining.Count -gt 0) {
        $Outcome.RemovalFailed = $true
        return $false
    }

    Remove-ComponentEmptyDirectories -InstallDir $InstallDir -Directories $componentData.emptyDirectories
    Remove-EmptyRootDirectories -InstallDir $InstallDir -Paths $removalPaths

    # 値が記録のままで、ほかの部品の記録にない環境変数だけを削除します。
    $otherEnvNames = @($otherNames | ForEach-Object { if ($Manifest.components[$_].envVars) { $Manifest.components[$_].envVars.Keys } })
    if ($componentData.envVars) {
        foreach ($envName in @($componentData.envVars.Keys)) {
            if ($otherEnvNames -contains $envName) { continue }
            if ((Get-DevbinUserEnvironmentValue -Name $envName) -ne [string]$componentData.envVars[$envName]) { continue }
            Set-DevbinUserEnvironmentValue -Name $envName -Value $null
            Write-Host "    Removed $envName"
        }
    }

    # 定義にない部品のフォルダーは Sync-ComponentManagerPath の管理対象にならないため、記録を使って PATH から外します。
    $otherPathDirs = ConvertTo-ComponentPathSet -Paths @($otherNames | ForEach-Object { $Manifest.components[$_].pathDirs })
    $pathDirs = @($componentData.pathDirs | Where-Object {
        -not [string]::IsNullOrWhiteSpace($_) -and -not $otherPathDirs.ContainsKey((ConvertTo-ComponentPathKey -Path $_))
    } | ForEach-Object { Join-Path $InstallDir $_ })
    if ($pathDirs.Count -gt 0) {
        Remove-FromUserPath -Directories $pathDirs -Silent
    }

    Remove-ComponentFromManifest -Manifest $Manifest -ShortName $ShortName
    Sync-ComponentManagerPath -InstallDir $InstallDir -Packages $Packages -Manifest $Manifest
    return $true
}

# 参照元が存在しなくなった非表示の依存パッケージを削除します。
# [CmdletBinding()] により、引数名の不一致を実行時エラーとして検出します。
function Remove-OrphanDependencies {
    [CmdletBinding()]
    param(
        [string]$UninstalledShortName,
        [array]$Packages,
        [string]$InstallDir,
        [hashtable]$Manifest
    )

    # アンインストール対象パッケージの依存先を確認します。
    $pkg = Get-PackageByShortName -ShortName $UninstalledShortName -Packages $Packages
    if (-not $pkg) { return }

    $deps = if ($pkg.ContainsKey("DependsOn")) { @($pkg.DependsOn) } else { @() }

    foreach ($dep in $deps) {
        $depPkg = Get-PackageByShortName -ShortName $dep -Packages $Packages
        if (-not $depPkg) { continue }

        # 非表示 (Hidden) パッケージのみを自動削除の対象とします。
        $isHidden = $depPkg.ContainsKey("Hidden") -and $depPkg.Hidden
        if (-not $isHidden) { continue }

        # 依存先パッケージがインストール済みであるか確認します。
        if (-not (Test-ComponentInstalled -Manifest $Manifest -ShortName $dep -Packages $Packages -InstallDir $InstallDir)) { continue }

        # 当該依存先を参照している他のコンポーネントが存在しないか確認します。
        $remainingDependents = Get-Dependents -ShortName $dep -Packages $Packages -Manifest $Manifest -InstallDir $InstallDir
        if ($remainingDependents.Count -eq 0) {
            Write-Host ""
            Write-Host "  孤立した依存パッケージを削除: $($depPkg.Name)" -ForegroundColor Cyan
            Uninstall-Component `
                -ShortName $dep `
                -Packages $Packages `
                -InstallDir $InstallDir `
                -ScriptDir "" `
                -Manifest $Manifest `
                -Force | Out-Null
        }
    }
}

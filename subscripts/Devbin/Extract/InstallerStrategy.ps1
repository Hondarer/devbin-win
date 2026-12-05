# InstallerStrategy.ps1
# インストーラー形式 (公式インストーラー、自己解凍アーカイブ、Inno Setup、Visual Studio Build Tools) の抽出戦略

# NativeInstaller 戦略: 配布された実行ファイルを一時ディレクトリへ複製し、InstallArguments で公式の導入処理を実行
# 導入先は実行ファイル自身が HOME を基準に決めるため、bin には何も配置しません。
# 引数の <Version> はパッケージ定義の Version に置き換えます。
function Invoke-NativeInstallerExtract {
    param(
        [string]$ArchiveFile,
        [string]$TempDir,
        [hashtable]$Config
    )

    Unblock-ArchiveFile $ArchiveFile

    $installerName = if ($Config.TargetName) { [string]$Config.TargetName } else { Split-Path $ArchiveFile -Leaf }
    if (-not (Test-Path -LiteralPath $TempDir)) {
        New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
    }
    $installerPath = Join-Path $TempDir $installerName
    Copy-Item -LiteralPath $ArchiveFile -Destination $installerPath -Force

    $version = if ($Config.ContainsKey("Version")) { [string]$Config.Version } else { "" }
    $installArgs = @(@($Config.InstallArguments) | Where-Object { $null -ne $_ } | ForEach-Object { ([string]$_).Replace("<Version>", $version) })

    # Manage の開始時に設定した HOME が現在のプロセスへ反映されていない場合でも、devbin-win が検出する導入先へ導入させます。
    $homeDir = Get-DevbinHomeDirectory
    $previousHome = $env:HOME
    try {
        $env:HOME = $homeDir
        Write-Host "    Running: $installerName $($installArgs -join ' ') (HOME=$homeDir)"
        $process = Start-Process -FilePath $installerPath -ArgumentList $installArgs -Wait -PassThru -NoNewWindow
        if ($process.ExitCode -ne 0) {
            throw "Installer failed with exit code: $($process.ExitCode)"
        }
    } finally {
        $env:HOME = $previousHome
    }
}

# MsiExtract 戦略: MSI を管理者展開 (msiexec /a) し、インストールせずに必要なファイルだけを bin へ配置
# 管理者展開は MSI を実行せず、ファイルを指定ディレクトリへ書き出すだけです。
# レジストリ、ユーザー PATH、製品登録、ユーザー プロファイルには変更を加えません。
# ExtractPath は展開イメージの根からの相対パス (例: ユーザー単位の MSI なら "LocalApp\Kiro-Cli")、
# FilePattern は配置するファイル名の正規表現です。展開イメージには MSI 自身の複製も含まれるため、FilePattern で絞り込みます。
function Invoke-MsiExtractExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [hashtable]$Config
    )

    Unblock-ArchiveFile $ArchiveFile

    if (Test-Path -LiteralPath $TempDir) {
        Remove-Item -LiteralPath $TempDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $TempDir -Force | Out-Null

    $msiPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ArchiveFile)
    $imageDir = Join-Path ([System.IO.Path]::GetFullPath($TempDir)) "image"
    $logPath = Join-Path ([System.IO.Path]::GetFullPath($TempDir)) "msiexec.log"

    Invoke-MsiAdministrativeExtract -MsiPath $msiPath -ImageDir $imageDir -LogPath $logPath
    Copy-MsiImageFile -ImageDir $imageDir -BinDir $BinDir -Config $Config
}

# MSI を管理者展開 (msiexec /a) し、ImageDir へ書き出します。終了コードが 0 以外なら、ログのエラー行を添えて例外にします。
function Invoke-MsiAdministrativeExtract {
    param(
        [string]$MsiPath,
        [string]$ImageDir,
        [string]$LogPath
    )

    Write-Host "    Extracting MSI image with msiexec /a (no installation)..."
    Invoke-MsiexecCommand -ArgumentList "/a `"$MsiPath`" /qn TARGETDIR=`"$ImageDir`" /l*v `"$LogPath`"" -LogPath $LogPath | Out-Null
}

# msiexec を実行し、終了コードを返します。SuccessCodes 以外の終了コードは、ログのエラー行を添えて例外にします。
function Invoke-MsiexecCommand {
    param(
        [string]$ArgumentList,
        [string]$LogPath,
        [int[]]$SuccessCodes = @(0)
    )

    $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $ArgumentList -Wait -PassThru -NoNewWindow
    if ($SuccessCodes -contains $process.ExitCode) {
        return $process.ExitCode
    }

    $detail = ""
    if ($LogPath -and (Test-Path -LiteralPath $LogPath -PathType Leaf)) {
        $errorLines = @(Get-Content -LiteralPath $LogPath -ErrorAction SilentlyContinue |
            Where-Object { $_ -match 'Error \d+|Return value 3|CustomAction .* returned actual error' } |
            Select-Object -Last 10)
        if ($errorLines.Count -gt 0) {
            $detail = " (" + (($errorLines | ForEach-Object { $_.Trim() }) -join " / ") + ")"
        }
    }
    throw "msiexec failed with exit code: $($process.ExitCode)$detail"
}

# MsiInstall 戦略: 公式インストーラー (install.ps1) と同じく、MSI を msiexec /i で通常どおりインストール
# 導入先、製品登録、ユーザー PATH の追加は MSI の定義に従います (例: Kiro CLI は %LOCALAPPDATA%\Kiro-Cli)。
# 導入後にツール自身が MSI で自己更新する場合でも、製品登録と導入先が食い違わないようにするための戦略です。
# bin には何も配置しません。削除は Invoke-MsiProductUninstall (msiexec /x) で行います。
function Invoke-MsiInstallExtract {
    param(
        [string]$ArchiveFile,
        [string]$TempDir,
        [hashtable]$Config
    )

    Unblock-ArchiveFile $ArchiveFile

    if (-not (Test-Path -LiteralPath $TempDir)) {
        New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
    }
    $msiPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ArchiveFile)
    $logPath = Join-Path ([System.IO.Path]::GetFullPath($TempDir)) "msiexec-install.log"

    Write-Host "    Installing with msiexec /i (official installer)..."
    # 3010 / 1641 は、再起動を要する (または開始した) ものの導入自体は成功したことを示します。
    $exitCode = Invoke-MsiexecCommand -ArgumentList "/i `"$msiPath`" /quiet /norestart /l*v `"$logPath`"" -LogPath $logPath -SuccessCodes @(0, 3010, 1641)
    if ($exitCode -ne 0) {
        Write-Host "    Note: msiexec returned $exitCode (restart required)" -ForegroundColor Yellow
    }
}

# MSI の UpgradeCode に関連付けられた導入済み製品を返します (戻り値: ProductCode / ProductName / Version の配列)。
function Get-MsiRelatedProduct {
    param([string]$UpgradeCode)

    if ([string]::IsNullOrWhiteSpace($UpgradeCode)) { return @() }
    $installer = New-Object -ComObject WindowsInstaller.Installer
    $products = @()
    foreach ($productCode in @($installer.RelatedProducts($UpgradeCode))) {
        if (-not $productCode) { continue }
        $products += [PSCustomObject]@{
            ProductCode = [string]$productCode
            ProductName = [string]$installer.ProductInfo($productCode, "ProductName")
            Version     = [string]$installer.ProductInfo($productCode, "VersionString")
        }
    }
    return $products
}

# MsiInstall 戦略で導入した製品を msiexec /x でアンインストールします (戻り値: すべて成功した場合 $true)。
# UpgradeCode が流用されている場合に別の製品を削除しないよう、MsiProductName と製品名が一致するものだけを対象にします。
function Invoke-MsiProductUninstall {
    param([hashtable]$Config)

    $upgradeCode = if ($Config.ContainsKey("MsiUpgradeCode")) { [string]$Config.MsiUpgradeCode } else { "" }
    $productName = if ($Config.ContainsKey("MsiProductName")) { [string]$Config.MsiProductName } else { "" }
    if (-not $upgradeCode -or -not $productName) {
        Write-Host "    Warning: MsiUpgradeCode / MsiProductName is not specified; skipping msiexec /x" -ForegroundColor Yellow
        return $false
    }

    $succeeded = $true
    $products = @(Get-MsiRelatedProduct -UpgradeCode $upgradeCode | Where-Object { $_.ProductName -eq $productName })
    foreach ($product in $products) {
        Write-Host "    Uninstalling $($product.ProductName) $($product.Version) with msiexec /x..."
        $logPath = Join-Path ([System.IO.Path]::GetTempPath()) ("devbin-msiexec-uninstall-" + [Guid]::NewGuid().ToString("N") + ".log")
        try {
            # 1605 は対象の製品が既に存在しないことを示すため、成功として扱います。
            Invoke-MsiexecCommand -ArgumentList "/x $($product.ProductCode) /quiet /norestart /l*v `"$logPath`"" -LogPath $logPath -SuccessCodes @(0, 3010, 1641, 1605) | Out-Null
        } catch {
            $succeeded = $false
            Write-Host "    Warning: Failed to uninstall $($product.ProductName): $($_.Exception.Message)" -ForegroundColor Yellow
        } finally {
            Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
        }
    }
    return $succeeded
}

# MSI の展開イメージから、ExtractPath 配下で FilePattern に一致するファイルを bin へ複製します。
function Copy-MsiImageFile {
    param(
        [string]$ImageDir,
        [string]$BinDir,
        [hashtable]$Config
    )

    $extractPath = if ($Config.ContainsKey("ExtractPath")) { ([string]$Config.ExtractPath) -replace '/', '\' } else { "" }
    $sourceDir = if ([string]::IsNullOrWhiteSpace($extractPath)) { $ImageDir } else { Join-Path $ImageDir $extractPath }
    if (-not (Test-Path -LiteralPath $sourceDir -PathType Container)) {
        throw "Directory not found in MSI image: $extractPath"
    }
    $sourceDir = (Resolve-Path -LiteralPath $sourceDir).Path

    $filePattern = if ($Config.ContainsKey("FilePattern")) { [string]$Config.FilePattern } else { "" }
    $files = @(Get-ChildItem -LiteralPath $sourceDir -Recurse -File |
        Where-Object { [string]::IsNullOrEmpty($filePattern) -or $_.Name -match $filePattern })
    if ($files.Count -eq 0) {
        throw "No file matched in MSI image: $extractPath ($filePattern)"
    }

    foreach ($file in $files) {
        $relativePath = $file.FullName.Substring($sourceDir.Length).TrimStart('\', '/')
        $destinationPath = Join-Path $BinDir $relativePath
        $destinationDir = Split-Path $destinationPath -Parent
        if ($destinationDir -and -not (Test-Path -LiteralPath $destinationDir)) {
            New-Item -ItemType Directory -Path $destinationDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $file.FullName -Destination $destinationPath -Force
        Unblock-ArchiveFile $destinationPath
        Write-Host "    Copied $relativePath to bin directory"
    }
}

# BurnMsiExtract 戦略: WiX Burn 形式のインストーラー (例: VC_redist.x64.exe) に添付された MSI を取り出し、
# msiexec /a で展開して、インストールせずに必要なファイルだけを bin へ配置
# インストーラーを実行しないため、レジストリ、システム ディレクトリ、製品登録には変更を加えません。
# BurnPackages は取り出す MSI のパッケージ ID (Burn の定義ファイルの MsiPackage Id) の配列です。
# ExtractPath と FilePattern は MsiExtract 戦略と同じく、各 MSI の展開イメージから配置するファイルを選びます。
function Invoke-BurnMsiExtractExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [hashtable]$Config
    )

    $packageIds = if ($Config.ContainsKey("BurnPackages")) { @($Config.BurnPackages | Where-Object { $_ }) } else { @() }
    if ($packageIds.Count -eq 0) {
        throw "BurnPackages is not specified"
    }

    Unblock-ArchiveFile $ArchiveFile

    if (Test-Path -LiteralPath $TempDir) {
        Remove-Item -LiteralPath $TempDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
    $workDir = [System.IO.Path]::GetFullPath($TempDir)
    $bundlePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ArchiveFile)

    Write-Host "    Reading Burn bundle containers..."
    $containers = @(Get-BurnContainerLayout -BundlePath $bundlePath)

    # 先頭のコンテナー (UX コンテナー) には、ペイロードの一覧を記した定義ファイル (ファイル名 "0") が入っています。
    $uxDir = Join-Path $workDir "ux"
    Export-BurnContainer -BundlePath $bundlePath -Container $containers[0] -CabPath (Join-Path $workDir "ux.cab") -DestinationDir $uxDir
    $manifestPath = Join-Path $uxDir "0"
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "Burn manifest not found in bundle"
    }
    $manifest = New-Object System.Xml.XmlDocument
    $manifest.Load($manifestPath)

    $exportedContainers = @{}
    foreach ($packageId in $packageIds) {
        $packageNode = $manifest.SelectSingleNode("//*[local-name()='MsiPackage' and @Id='$packageId']")
        if (-not $packageNode) {
            throw "MsiPackage not found in Burn manifest: $packageId"
        }

        # パッケージの MSI と外部 CAB を、定義ファイルの FilePath どおりの相対位置へ並べます (msiexec が CAB を見つけられるようにするため)。
        $packageDir = Join-Path $workDir "payload\$packageId"
        $msiPath = $null
        foreach ($payloadRef in @($packageNode.SelectNodes("*[local-name()='PayloadRef']"))) {
            $payloadId = $payloadRef.GetAttribute("Id")
            $payload = $manifest.SelectSingleNode("//*[local-name()='Payload' and @Id='$payloadId']")
            if (-not $payload) {
                throw "Payload not found in Burn manifest: $payloadId"
            }

            $containerId = $payload.GetAttribute("Container")
            if (-not $exportedContainers.ContainsKey($containerId)) {
                $containerNode = $manifest.SelectSingleNode("//*[local-name()='Container' and @Id='$containerId']")
                $attachedIndex = if ($containerNode -and $containerNode.GetAttribute("Attached") -eq "yes") { [int]$containerNode.GetAttribute("AttachedIndex") } else { -1 }
                if ($attachedIndex -lt 1 -or $attachedIndex -ge $containers.Count) {
                    throw "Payload is not in an attached container: $payloadId"
                }
                $containerDir = Join-Path $workDir "container$attachedIndex"
                Export-BurnContainer -BundlePath $bundlePath -Container $containers[$attachedIndex] `
                    -CabPath (Join-Path $workDir "container$attachedIndex.cab") -DestinationDir $containerDir
                $exportedContainers[$containerId] = $containerDir
            }

            $sourcePath = Join-Path $exportedContainers[$containerId] $payload.GetAttribute("SourcePath")
            if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
                throw "Payload file not found in container: $payloadId"
            }
            $expectedHash = $payload.GetAttribute("Hash")
            if ($expectedHash) {
                $algorithm = if ($expectedHash.Length -eq 40) { "SHA1" } elseif ($expectedHash.Length -eq 64) { "SHA256" } else { "SHA512" }
                $actualHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm $algorithm).Hash
                if ($actualHash -ne $expectedHash) {
                    throw "Payload hash mismatch: $payloadId"
                }
            }

            $relativePath = $payload.GetAttribute("FilePath") -replace '/', '\'
            $destinationPath = Join-Path $packageDir $relativePath
            New-Item -ItemType Directory -Path (Split-Path $destinationPath -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Force
            if (-not $msiPath -and $relativePath -match '\.msi$') {
                $msiPath = $destinationPath
            }
        }
        if (-not $msiPath) {
            throw "MSI payload not found for package: $packageId"
        }

        $imageDir = Join-Path $workDir "image\$packageId"
        Invoke-MsiAdministrativeExtract -MsiPath $msiPath -ImageDir $imageDir -LogPath (Join-Path $workDir "msiexec-$packageId.log")
        Copy-MsiImageFile -ImageDir $imageDir -BinDir $BinDir -Config $Config
    }
}

# Burn 形式のインストーラーの .wixburn セクションを読み、添付コンテナーの位置とサイズを返します。
# 戻り値: @{ Offset; Size } の配列 (0 番目が UX コンテナー、1 番目以降が添付コンテナー)
# 添付コンテナーは exe 本体の直後に連結されますが、署名済みの exe 本体の場合は元の署名がコンテナーの間に残るため、
# 予定位置から先へ CAB の先頭 ("MSCF") を探し、CAB ヘッダーのサイズがセクションの記録と一致する位置を採用します。
function Get-BurnContainerLayout {
    param([string]$BundlePath)

    $stream = [System.IO.File]::OpenRead($BundlePath)
    $reader = New-Object System.IO.BinaryReader($stream)
    try {
        if ($stream.Length -lt 0x40) { throw "Not a Burn bundle: $BundlePath" }
        $stream.Position = 0x3C
        $peOffset = $reader.ReadInt32()
        $stream.Position = $peOffset
        if ($reader.ReadUInt32() -ne 0x00004550) { throw "Not a Burn bundle: $BundlePath" }
        $stream.Position = $peOffset + 6
        $sectionCount = $reader.ReadUInt16()
        $stream.Position = $peOffset + 20
        $optionalHeaderSize = $reader.ReadUInt16()
        $sectionTable = $peOffset + 24 + $optionalHeaderSize

        $burnOffset = -1
        for ($i = 0; $i -lt $sectionCount; $i++) {
            $stream.Position = $sectionTable + $i * 40
            $name = [System.Text.Encoding]::ASCII.GetString($reader.ReadBytes(8)).TrimEnd([char]0)
            if ($name -eq ".wixburn") {
                $stream.Position = $sectionTable + $i * 40 + 20
                $burnOffset = $reader.ReadUInt32()
                break
            }
        }
        if ($burnOffset -lt 0) { throw "Not a Burn bundle (.wixburn section not found): $BundlePath" }

        # .wixburn セクション: Magic, Version, BundleId (16 bytes), StubSize, OriginalChecksum,
        # OriginalSignatureOffset, OriginalSignatureSize, Format, ContainerCount, ContainerSizes[]
        $stream.Position = $burnOffset
        if ($reader.ReadUInt32() -ne 0x00F14300) { throw "Invalid .wixburn section: $BundlePath" }
        $stream.Position = $burnOffset + 24
        $stubSize = [long]$reader.ReadUInt32()
        $stream.Position = $burnOffset + 44
        $containerCount = $reader.ReadUInt32()
        if ($containerCount -lt 1 -or $containerCount -gt 16) { throw "Invalid container count in .wixburn section: $containerCount" }
        $sizes = @(for ($i = 0; $i -lt $containerCount; $i++) { [long]$reader.ReadUInt32() })

        $layout = @()
        $expected = $stubSize
        foreach ($size in $sizes) {
            $offset = Find-CabinetOffset -Stream $stream -Reader $reader -Start $expected -Size $size
            if ($offset -lt 0) { throw "Burn container not found at expected position: $BundlePath" }
            $layout += @{ Offset = $offset; Size = $size }
            $expected = $offset + $size
        }
        return $layout
    } finally {
        $reader.Close()
    }
}

# Start から最大 SearchLimit バイトの範囲で、サイズが Size の CAB の先頭位置を探します (見つからない場合は -1)。
function Find-CabinetOffset {
    param(
        [System.IO.Stream]$Stream,
        [System.IO.BinaryReader]$Reader,
        [long]$Start,
        [long]$Size,
        [int]$SearchLimit = 1048576
    )

    $end = [Math]::Min($Stream.Length - $Size, $Start + $SearchLimit)
    for ($position = $Start; $position -le $end; $position++) {
        $Stream.Position = $position
        if ($Reader.ReadUInt32() -ne 0x4643534D) { continue }   # "MSCF"
        if ($Reader.ReadUInt32() -ne 0) { continue }            # reserved1
        if ([long]$Reader.ReadUInt32() -eq $Size) { return $position }
    }
    return -1
}

# Burn のコンテナー (CAB) を CabPath へ書き出し、Windows 標準の extrac32.exe で DestinationDir へ展開します。
# expand.exe は CAB 内のファイルが 1 つだけの場合に CAB 自身の名前で書き出すため、CAB 内の名前を保つ extrac32.exe を使用します。
# PATH 上の同名のコマンドを避けるため、System32 の実行ファイルを直接指定します。
function Export-BurnContainer {
    param(
        [string]$BundlePath,
        [hashtable]$Container,
        [string]$CabPath,
        [string]$DestinationDir
    )

    $source = [System.IO.File]::OpenRead($BundlePath)
    try {
        $destination = [System.IO.File]::Create($CabPath)
        try {
            $source.Position = $Container.Offset
            $buffer = New-Object byte[] 1048576
            $remaining = [long]$Container.Size
            while ($remaining -gt 0) {
                $read = $source.Read($buffer, 0, [int][Math]::Min($buffer.Length, $remaining))
                if ($read -le 0) { throw "Unexpected end of Burn bundle" }
                $destination.Write($buffer, 0, $read)
                $remaining -= $read
            }
        } finally {
            $destination.Close()
        }
    } finally {
        $source.Close()
    }

    New-Item -ItemType Directory -Path $DestinationDir -Force | Out-Null
    $extractExe = Join-Path ([Environment]::SystemDirectory) "extrac32.exe"
    $argumentList = "/Y /E /L `"$DestinationDir`" `"$CabPath`""
    $process = Start-Process -FilePath $extractExe -ArgumentList $argumentList -Wait -PassThru -WindowStyle Hidden
    if ($process.ExitCode -ne 0) {
        throw "extrac32.exe failed with exit code: $($process.ExitCode)"
    }
}

# SelfExtractingArchive 戦略: 自己解凍実行ファイルを実行してターゲットディレクトリへ展開
function Invoke-SelfExtractingArchiveExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [hashtable]$Config,
        [string]$ScriptDir = ""
    )

    Unblock-ArchiveFile $ArchiveFile

    $targetDirectory = $Config.TargetDirectory
    $targetPath = Join-Path $BinDir $targetDirectory

    Write-Host "    Creating target directory: $targetDirectory"

    if (!(Test-Path $targetPath)) {
        New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
    }

    Write-Host "    Extracting (this may take a moment)..."

    $resolvedTargetPath = (Resolve-Path $targetPath).Path
    $extractArgs = @()

    foreach ($arg in $Config.ExtractArgs) {
        $processedArg = $arg -replace '\{TargetPath\}', "`"$resolvedTargetPath`""
        $extractArgs += $processedArg
    }

    $process = Start-Process -FilePath $ArchiveFile -ArgumentList $extractArgs -Wait -PassThru

    if ($process.ExitCode -eq 0) {
        Write-Host "    Extracted successfully to: $targetPath"

        # 抽出後処理 (PostExtract): 追加ファイルのコピー
        if ($Config.PostExtract -and $Config.PostExtract.CopyFiles) {
            Write-Host "    Copying additional files..."
            foreach ($fileEntry in $Config.PostExtract.CopyFiles) {
                $sourcePath = Resolve-PostExtractSourcePath `
                    -SourcePath ([string]$fileEntry.Source) `
                    -ScriptDir $ScriptDir
                $destPath = Join-Path $BinDir $fileEntry.Destination

                if (Test-Path -LiteralPath $sourcePath -PathType Leaf) {
                    Copy-Item -LiteralPath $sourcePath -Destination $destPath -Force
                    Write-Host "      Copied: $($fileEntry.Destination)"
                } else {
                    Write-Host "      Warning: File not found: $sourcePath" -ForegroundColor Yellow
                }
            }
        }

        return $targetPath
    } else {
        throw "Extraction failed with exit code: $($process.ExitCode)"
    }
}

# InnoSetup 戦略: innoextract を使用して Inno Setup インストーラーから指定サブディレクトリを展開
function Invoke-InnoSetupExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [hashtable]$Config
    )

    # innoextract.exe の存在確認
    $innoextractPath = Join-Path $BinDir "innoextract.exe"
    if (-not (Test-Path $innoextractPath)) {
        throw "innoextract.exe not found at: $innoextractPath. Please ensure innoextract is extracted first."
    }

    # 一時ディレクトリの初期化
    if (Test-Path $TempDir) {
        Remove-Item $TempDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $TempDir -Force | Out-Null

    # innoextract によるアーカイブ展開
    Write-Host "    Extracting with innoextract..."
    $innoextractArgs = @("-d", "`"$TempDir`"", "`"$ArchiveFile`"")
    $process = Start-Process -FilePath $innoextractPath -ArgumentList $innoextractArgs -Wait -PassThru -NoNewWindow

    if ($process.ExitCode -ne 0) {
        throw "innoextract failed with exit code: $($process.ExitCode)"
    }

    # ExtractPath で指定された展開先サブディレクトリを TargetDirectory へ配置
    $sourcePath = Join-Path $TempDir $Config.ExtractPath
    if (-not (Test-Path $sourcePath)) {
        throw "Source path not found: $sourcePath"
    }

    $targetPath = Join-Path $BinDir $Config.TargetDirectory

    # 既存のターゲットディレクトリが存在する場合は削除
    if (Test-Path $targetPath) {
        Remove-Item $targetPath -Recurse -Force
    }

    # 展開済みサブディレクトリを配置先へ移動
    Move-Item -Path $sourcePath -Destination $targetPath -Force
    Write-Host "    Extracted to: $targetPath"

    # 一時ディレクトリの削除
    if (Test-Path $TempDir) {
        Remove-Item $TempDir -Recurse -Force
    }

    return $targetPath
}

# VSBuildTools 戦略: Setup-VSBT.ps1 を呼び出して MSVC および Windows SDK をセットアップ
function Invoke-VSBuildToolsExtract {
    param(
        [string]$BinDir,
        [string]$ScriptDir,
        [hashtable]$Config
    )

    Write-Host "    Processing: $($Config.DisplayName)"

    $vsbtScript = Join-Path $ScriptDir "Setup-VSBT.ps1"

    if (-not (Test-Path $vsbtScript)) {
        Write-Host "    Error: Setup-VSBT.ps1 not found at: $vsbtScript" -ForegroundColor Red
        return $false
    }

    $vsbtConfig = $Config.VSBTConfig
    $outputPath = Join-Path $BinDir $Config.ExtractedName
    $downloadsPath = Join-Path (Split-Path -Parent $ScriptDir) "packages\vsbt"

    $params = @{
        MSVCVersion = $vsbtConfig.MSVCVersion
        SDKVersion = $vsbtConfig.SDKVersion
        Target = $vsbtConfig.Target
        HostArch = $vsbtConfig.HostArch
        OutputPath = $outputPath
        DownloadsPath = $downloadsPath
        AcceptLicense = $true
        SkipDevbinModuleImport = $true
    }

    $packagesDir = Split-Path -Parent $downloadsPath
    if (Test-DevbinOfflineMode -PackagesDir $packagesDir) {
        $params["OfflineMode"] = $true
    }

    Write-Host "    Executing Setup-VSBT.ps1..."
    Write-Host "      MSVC: $($params.MSVCVersion)"
    Write-Host "      SDK: $($params.SDKVersion)"
    Write-Host "      Target: $($params.Target)"
    Write-Host "      Output: $outputPath`n"

    try {
        & $vsbtScript @params

        if ($LASTEXITCODE -eq 0 -or $null -eq $LASTEXITCODE) {
            Write-Host "    $($Config.DisplayName) setup completed" -ForegroundColor Green
            return $true
        } else {
            Write-Host "    Setup-VSBT.ps1 exited with code $LASTEXITCODE" -ForegroundColor Yellow
            return $false
        }
    } catch {
        Write-Host "    Error executing Setup-VSBT.ps1: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

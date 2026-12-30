@{
    Packages = @(
        # PowerShell 7 - TargetDirectory extraction
        @{
            Name = "PowerShell 7"
            ShortName = "pwsh"
            MenuGroup = "基盤・ランタイム"
            Version = "7.6.11"
            ArchivePattern = "^PowerShell-\d+\.\d+\.\d+-win-x64\.zip$"
            ExtractStrategy = "TargetDirectory"
            TargetDirectory = "pwsh"
            PostSetupScript = "pwsh-setup.ps1"
            DownloadUrl = "https://github.com/PowerShell/PowerShell/releases/download/v7.6.11/PowerShell-7.6.11-win-x64.zip"
            Sha256 = "6be9b24d7675e053209e4c7a388f01524d95c8eb083523b45ee40523d91a463a"
            DependsOn = @()
            PathDirs = @("pwsh")
            EnvVars = @{ "POWERSHELL_TELEMETRY_OPTOUT" = "1" }
            EnvVarIsLiteral = @("POWERSHELL_TELEMETRY_OPTOUT")
            DetectFiles = @("pwsh\pwsh.exe")
            SkipIfCommand = "pwsh"
            DisableIfCommand = "pwsh"
            # devbin-win 外部に導入済みの場合の版表示に使用します (ストア版の pwsh.exe には版情報がありません)。
            VersionArgs = @("--version")
            DefaultChecked = $true
        },

        # Git - SelfExtractingArchive extraction (PortableGit archive)
        @{
            Name = "Git"
            ShortName = "git"
            MenuGroup = "基盤・ランタイム"
            Version = "2.56.1.2"
            # 版は同じで、一緒に置くファイルや定義だけを変えたときに 1 増やします。版を上げたら消します。
            Revision = 1
            ArchivePattern = "PortableGit-.*-64-bit\.7z\.exe$"
            ExtractStrategy = "SelfExtractingArchive"
            TargetDirectory = "git"
            ExtractArgs = @("-y", "-o{TargetPath}")
            DownloadUrl = "https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/PortableGit-2.56.1.2-64-bit.7z.exe"
            Sha256 = "61c3b2828a05e801c8b0f70abfd6df3d8af8c25dfd117d96aadb28f6f326f391"
            PostExtract = @{
                CopyFiles = @(
                    @{ Source = "subscripts\Add-MinGW-Path.cmd"; Destination = "Add-MinGW-Path.cmd" },
                    @{ Source = "subscripts\Add-MinGW-Path.ps1"; Destination = "Add-MinGW-Path.ps1" },
                    @{ Source = "subscripts\Remove-MinGW-Path.cmd"; Destination = "Remove-MinGW-Path.cmd" },
                    @{ Source = "subscripts\Remove-MinGW-Path.ps1"; Destination = "Remove-MinGW-Path.ps1" }
                )
            }
            DependsOn = @()
            PathDirs = @("git", "git\bin", "git\cmd")
            # GNU の tar、find、sort などが Windows 標準より先に呼ばれないよう、既存の PATH に残っている場合は取り除きます。
            # 必要な場合は Add-MinGW-Path で、セッションごとに PATH の末尾へ追加します。
            RemovePathDirs = @("git\usr\bin")
            EnvVars = @{}
            PostInstallScripts = @(
                @{
                    Path = "Update-GitBash-Profile.ps1"
                    Arguments = @("-Install", "-Force", "-InstallDir", "<InstallDir>")
                },
                @{
                    Path = "Update-MinGW-Profile.ps1"
                    Arguments = @("-Install", "-Force")
                },
                # core.editor は VS Code を先に導入している場合のみ設定されます。
                # 同時に導入する場合に備えて、VS Code 側の後処理からも同じスクリプトを実行します。
                @{
                    Path = "Update-Git-Config.ps1"
                    Arguments = @("-Install", "-InstallDir", "<InstallDir>")
                }
            )
            PostUninstallScripts = @(
                @{
                    Path = "Update-GitBash-Profile.ps1"
                    Arguments = @("-Uninstall")
                },
                @{
                    Path = "Update-MinGW-Profile.ps1"
                    Arguments = @("-Uninstall")
                }
            )
            DetectFiles = @("git\bin\git.exe")
            SkipIfCommand = "git"
            DisableIfCommand = "git"
            # 版情報の "2.56.0.windows.3" を、Version と同じ "2.56.0.3" の形式で表示します。
            VersionOutputPattern = '(\d+(?:\.\d+)+)(?:\.windows\.(\d+))?'
            DefaultChecked = $true
        },

        # VS Code - TargetDirectory extraction
        @{
            Name = "VS Code"
            ShortName = "vscode"
            MenuGroup = "基盤・ランタイム"
            Version = "1.151.1"
            ArchivePattern = "VSCode-win32-x64-.*\.zip$"
            ExtractStrategy = "TargetDirectory"
            TargetDirectory = "vscode"
            DownloadUrl = "https://update.code.visualstudio.com/1.151.1/win32-x64-archive/stable"
            Sha256 = "4e6ab3d7468ea9c0aeb743c81a38af44031605be9e410f62d6f830ed5e46d75a"
            DownloadFileName = "VSCode-win32-x64-1.151.1.zip"
            PostSetupScript = "vscode-setup.ps1"
            DependsOn = @()
            PathDirs = @("vscode\bin")
            EnvVars = @{}
            # Git を先に導入している場合に、未設定の core.editor を設定します。
            PostInstallScripts = @(
                @{
                    Path = "Update-Git-Config.ps1"
                    Arguments = @("-Install", "-InstallDir", "<InstallDir>")
                }
            )
            DetectFiles = @("vscode\Code.exe")
            SkipIfCommand = "code"
            DisableIfCommand = "code"
            # devbin-win 外部に導入済みの場合の版表示に使用します (code.cmd には版情報がありません)。
            VersionArgs = @("--version")
            DefaultChecked = $false
        },

        # Node.js - Standard extraction
        @{
            Name = "Node.js"
            ShortName = "nodejs"
            MenuGroup = "基盤・ランタイム"
            Version = "26.15.1"
            ArchivePattern = "node-v.*-win-x64\.zip$"
            ExtractStrategy = "Standard"
            DownloadUrl = "https://nodejs.org/dist/v26.15.1/node-v26.15.1-win-x64.zip"
            Sha256 = "d2547f11d5f9b9d227c73ae32ce7c47ea9acfdf1fe77421268909c5e0c37de1e"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("node.exe")
            DefaultChecked = $true
        },

        # pip ソースアーカイブ (Python ランタイムとは独立して取得・配置)
        @{
            Name = "pip source tarball"
            ShortName = "get-pip"
            MenuGroup = "基盤・ランタイム"
            Version = "26.3.1"
            ArchivePattern = "^pip-\d+\.\d+\.\d+\.tar\.gz$"
            ExtractStrategy = "CopyToPackages"
            DownloadUrl = "https://files.pythonhosted.org/packages/a0/8b/08f444d34df3d628402a0ab6ba23de930808fe69f56f4a6cd25aecbf7609/pip-26.3.1.tar.gz"
            Sha256 = "ee241985dd691cdaad474d27452e5014a546fb24b174c8b6419f8b77792c6a79"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @()
            Hidden = $true
        },

        # Python - TargetDirectory extraction with PostSetupScript
        @{
            Name = "Python"
            ShortName = "python"
            MenuGroup = "基盤・ランタイム"
            Version = "3.14.11"
            ArchivePattern = "python-(\d+\.\d+)\.\d+-embed-amd64\.zip$"
            ExtractStrategy = "TargetDirectory"
            TargetDirectory = "python3"
            PostSetupScript = "python-setup.ps1"
            DownloadUrl = "https://www.python.org/ftp/python/3.14.11/python-3.14.11-embed-amd64.zip"
            Sha256 = "52b9775fe08eb7344068fb2ea161482cd78fdccbbe921603271cd60aaaec5964"
            DependsOn = @("get-pip")
            PathDirs = @("python3", "python3\Scripts")
            EnvVars = @{}
            DetectFiles = @("python3\python.exe")
            SkipIfCommand = "python"
            DefaultChecked = $true
        },

        # Microsoft JDK - VersionNormalized extraction
        @{
            Name = "Microsoft JDK"
            ShortName = "jdk"
            MenuGroup = "基盤・ランタイム"
            Version = "25.0.5.1"
            ArchivePattern = "microsoft-jdk-.*-windows-x64\.zip$"
            ExtractStrategy = "VersionNormalized"
            VersionPattern = "^jdk-(\d+)"
            TargetDirectory = "jdk-{0}"
            DownloadUrl = "https://aka.ms/download-jdk/microsoft-jdk-25.0.5.1-windows-x64.zip"
            Sha256 = "82ce06e0d21a65f9ea3e76f3a5adb07078505bdb364e38e184c15e0e3100609b"
            DependsOn = @()
            PathDirs = @("jdk-25\bin")
            EnvVars = @{}
            DetectFiles = @("jdk-25\bin\java.exe")
            SkipIfCommand = "java"
            DefaultChecked = $true
        },

        # .NET SDK - TargetDirectory extraction
        @{
            Name = ".NET SDK"
            ShortName = "dotnet10sdk"
            MenuGroup = "基盤・ランタイム"
            Version = "10.0.405"
            ArchivePattern = "dotnet-sdk-.*-win-x64\.zip$"
            ExtractStrategy = "TargetDirectory"
            TargetDirectory = "dotnet10sdk"
            DownloadUrl = "https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.405/dotnet-sdk-10.0.405-win-x64.zip"
            Sha256 = "d88229e853e254122027af63a802d62bbc70e3e83779b1a7adfebb00def9c794"
            DependsOn = @()
            PathDirs = @("dotnet10sdk")
            EnvVars = @{ "DOTNET_HOME" = "dotnet10sdk"; "DOTNET_CLI_TELEMETRY_OPTOUT" = "1" }
            EnvVarIsLiteral = @("DOTNET_CLI_TELEMETRY_OPTOUT")
            DetectFiles = @("dotnet10sdk\dotnet.exe")
            SkipIfCommand = "dotnet"
            DefaultChecked = $true
        },

        # Go - SubdirectoryToTarget extraction (公式 ZIP の go フォルダーを bin\go へ配置)
        # go.exe は自身の場所から GOROOT を判定するため、GOROOT は設定しません。
        @{
            Name = "Go"
            ShortName = "go"
            MenuGroup = "基盤・ランタイム"
            Version = "1.27.5"
            ArchivePattern = "^go\d+(?:\.\d+)+\.windows-amd64\.zip$"
            ExtractStrategy = "SubdirectoryToTarget"
            ExtractPath = ""
            TargetDirectory = "go"
            DownloadUrl = "https://go.dev/dl/go1.27.5.windows-amd64.zip"
            Sha256 = "d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847"
            DependsOn = @()
            PathDirs = @("go\bin")
            # go.mod が導入済みの版より新しい版を要求しても、ツールチェーンを自動でダウンロードせず、エラーで停止します。
            EnvVars = @{ "GOTOOLCHAIN" = "local" }
            EnvVarIsLiteral = @("GOTOOLCHAIN")
            DetectFiles = @("go\bin\go.exe")
            SkipIfCommand = "go"
            DisableIfCommand = "go"
            # devbin-win 外部に導入済みの場合の版表示に使用します (go.exe には版情報がありません)。
            VersionArgs = @("version")
            DefaultChecked = $true
        },

        # Visual C++ Runtime - BurnMsiExtract extraction
        # VC_redist.x64.exe はシステムへ導入するインストーラーのため実行せず、添付された vc_runtimeMinimum_x64.msi を
        # msiexec /a で展開し、DLL だけを bin へ配置します。bin 直下の実行ファイル (例: kiro-cli.exe) は同じフォルダーの DLL を読み込みます。
        @{
            Name = "Visual C++ Runtime"
            ShortName = "vc-runtime"
            MenuGroup = "基盤・ランタイム"
            Version = "14.52.37029"
            ArchivePattern = "^VC_redist\.x64-\d+(\.\d+)+\.exe$"
            ExtractStrategy = "BurnMsiExtract"
            BurnPackages = @("vcRuntimeMinimum_x64")
            ExtractPath = "System64"
            FilePattern = "\.dll$"
            # winget の定義 (Microsoft.VCRedist.2015+.x64) と同じ、版ごとに固定された URL です。最新版の転送先 (aka.ms/vc14/vc_redist.x64.exe) とは版が異なることがあります。
            DownloadUrl = "https://download.visualstudio.microsoft.com/download/pr/78d061c5-9ef3-42ab-98ed-3309d1095dc4/9C02C9ED120F671B900E6B9471D890E3B2414117A7E53F4AE2E855466FA2B7C9/VC_redist.x64.exe"
            Sha256 = "9c02c9ed120f671b900e6b9471d890e3b2414117a7e53f4ae2e855466fa2b7c9"
            DownloadFileName = "VC_redist.x64-14.52.37029.exe"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")
            # システムに VC++ 再頒布可能パッケージが導入済み (System32 に DLL がある) の場合は External とし、bin へ配置しません。
            DisableIfSystemFiles = @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")
            DefaultChecked = $false
        },

        # pnpm - npm global install
        @{
            Name = "pnpm"
            ShortName = "pnpm"
            MenuGroup = "パッケージ管理"
            Version = "12.30.1"
            ArchivePattern = "^pnpm-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "pnpm"
            # pnpm 12 は導入時のスクリプト (install.js) でネイティブの実行ファイルを配置します。
            # スクリプトを止めると、Windows では起動できない仮のファイルが残るため、スクリプトを許可します。
            NpmIgnoreScripts = $false
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("pnpm.cmd", "pnpx.cmd")
            DefaultChecked = $true
        },

        # @antfu/ni - npm global install
        @{
            Name = "@antfu/ni"
            ShortName = "antfu-ni"
            MenuGroup = "パッケージ管理"
            Version = "30.6.0"
            ArchivePattern = "^antfu-ni-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "@antfu/ni"
            NpmDependencies = @("fzf@^0.5.2", "package-manager-detector@^1.6.0", "tinyexec@^1.0.4", "tinyglobby@^0.2.15", "fdir@^6.5.0", "picomatch@^4.0.3")
            DependsOn = @("pnpm")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("ni.cmd", "nr.cmd")
            DefaultChecked = $true
        },

        # NuGet - SingleExecutable extraction
        @{
            Name = "NuGet"
            ShortName = "nuget"
            MenuGroup = "パッケージ管理"
            Version = "8.0.1"
            ArchivePattern = "nuget-.*\.exe$"
            ExtractStrategy = "SingleExecutable"
            TargetName = "nuget.exe"
            DownloadUrl = "https://dist.nuget.org/win-x86-commandline/v8.0.1/nuget.exe"
            Sha256 = "9d5477e6945035f9200391f20e42446590f8eab173a0fef5dd34c00e6f2e67b7"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("nuget.exe")
            DefaultChecked = $true
        },

        # vswhere - SingleExecutable extraction
        @{
            Name = "vswhere"
            ShortName = "vswhere"
            MenuGroup = "C/C++・ビルド"
            Version = "3.1.7"
            ArchivePattern = "vswhere-.*\.exe$"
            ExtractStrategy = "SingleExecutable"
            TargetName = "vswhere.exe"
            DownloadUrl = "https://github.com/microsoft/vswhere/releases/download/3.1.7/vswhere.exe"
            Sha256 = "c54f3b7c9164ea9a0db8641e81ecdda80c2664ef5a47c4191406f848cc07c662"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("vswhere.exe")
            DefaultChecked = $true
        },

        # Visual Studio Build Tools - VSBuildTools extraction
        @{
            Name = "Visual Studio Build Tools"
            DisplayName = "VS 2022 C++ toolset 14.44 & Windows SDK v26100"
            ShortName = "vsbt"
            MenuGroup = "C/C++・ビルド"
            Version = "14.44"
            # 版は同じで、環境設定スクリプトのひな形や定義だけを変えたときに 1 増やします。版を上げたら消します。
            Revision = 1
            ArchivePattern = "^vsbt$"
            ExtractStrategy = "VSBuildTools"
            ExtractedName = "vsbt"
            VSBTConfig = @{
                MSVCVersion = "14.44"
                SDKVersion = "26100"
                Target = "x64"
                HostArch = "x64"
            }
            DependsOn = @("vswhere")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("vsbt")
            DefaultChecked = $false
        },

        # CMake - SubdirectoryToTarget extraction (share のモジュールを使うため、配布物の全体を配置)
        @{
            Name = "CMake"
            ShortName = "cmake"
            MenuGroup = "C/C++・ビルド"
            Version = "4.5.2"
            ArchivePattern = "cmake-.*-windows-x86_64\.zip$"
            ExtractStrategy = "SubdirectoryToTarget"
            ExtractPath = ""
            TargetDirectory = "cmake"
            DownloadUrl = "https://github.com/Kitware/CMake/releases/download/v4.5.2/cmake-4.5.2-windows-x86_64.zip"
            Sha256 = "146cb18047db605762c0ac1297fc52236d6d03ac0b866a40bbd680534d96d01d"
            DependsOn = @()
            PathDirs = @("cmake\bin")
            EnvVars = @{}
            DetectFiles = @("cmake\bin\cmake.exe")
            DefaultChecked = $true
        },

        # MSYS2 の gcc-libs は 16.2.0-4 以降で DLL ごとのパッケージに分かれ、gcc-libs 自体は DLL を含まないため、個別に定義します。
        # mingw-w64-x86_64-libwinpthread - サブディレクトリ抽出 (MinGW パッケージ、スレッド処理の DLL。GCC ランタイム DLL が使用)
        @{
            Name = "mingw-w64-x86_64-libwinpthread"
            ShortName = "mingw64-libwinpthread"
            MenuGroup = "C/C++・ビルド"
            Version = "14.0.0.r777.g38da246f8-2"
            ArchivePattern = "^mingw-w64-x86_64-libwinpthread-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libwinpthread-14.0.0.r777.g38da246f8-2-any.pkg.tar.zst"
            Sha256 = "d91352e827624a80a91a11bc164453156ff51ef5628098c33ddb4d5316134d07"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libwinpthread-1.dll")
            Hidden = $true
        },

        # mingw-w64-x86_64-libgcc - サブディレクトリ抽出 (MinGW パッケージ、GCC ランタイム DLL)
        @{
            Name = "mingw-w64-x86_64-libgcc"
            ShortName = "mingw64-libgcc"
            MenuGroup = "C/C++・ビルド"
            Version = "16.2.0-7"
            ArchivePattern = "^mingw-w64-x86_64-libgcc-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libgcc-16.2.0-7-any.pkg.tar.zst"
            Sha256 = "6d1311b397ba33be542fd46bae3de60338bfd967e95e221847f01269e98983b8"
            DependsOn = @("mingw64-libwinpthread")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libgcc_s_seh-1.dll")
            Hidden = $true
        },

        # mingw-w64-x86_64-libstdc++ - サブディレクトリ抽出 (MinGW パッケージ、GCC ランタイム DLL)
        @{
            Name = "mingw-w64-x86_64-libstdc++"
            ShortName = "mingw64-libstdcxx"
            MenuGroup = "C/C++・ビルド"
            Version = "16.2.0-7"
            ArchivePattern = "^mingw-w64-x86_64-libstdc\+\+-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libstdc++-16.2.0-7-any.pkg.tar.zst"
            Sha256 = "578db695632bdb5bafd716958c4caa62560f3de2633680b258ae6f684201276d"
            DependsOn = @("mingw64-libgcc", "mingw64-libwinpthread")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libstdc++-6.dll")
            Hidden = $true
        },

        # mingw-w64-x86_64-libgomp - サブディレクトリ抽出 (MinGW パッケージ、GCC ランタイム DLL)
        @{
            Name = "mingw-w64-x86_64-libgomp"
            ShortName = "mingw64-libgomp"
            MenuGroup = "C/C++・ビルド"
            Version = "16.2.0-7"
            ArchivePattern = "^mingw-w64-x86_64-libgomp-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libgomp-16.2.0-7-any.pkg.tar.zst"
            Sha256 = "4c5b9fdf1bb8ca44d7563498b90680af113de0682c54d6817b37aac083d30eaf"
            DependsOn = @("mingw64-libwinpthread")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libgomp-1.dll")
            Hidden = $true
        },

        # mingw-w64-x86_64-libatomic - サブディレクトリ抽出 (MinGW パッケージ、GCC ランタイム DLL)
        @{
            Name = "mingw-w64-x86_64-libatomic"
            ShortName = "mingw64-libatomic"
            MenuGroup = "C/C++・ビルド"
            Version = "16.2.0-7"
            ArchivePattern = "^mingw-w64-x86_64-libatomic-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libatomic-16.2.0-7-any.pkg.tar.zst"
            Sha256 = "37ddeea679df874f667c96d5f94b0bc616ad1bc71bd00f07a193df88bd9b130b"
            DependsOn = @("mingw64-libwinpthread")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libatomic-1.dll")
            Hidden = $true
        },

        # mingw-w64-x86_64-libquadmath - サブディレクトリ抽出 (MinGW パッケージ、GCC ランタイム DLL)
        @{
            Name = "mingw-w64-x86_64-libquadmath"
            ShortName = "mingw64-libquadmath"
            MenuGroup = "C/C++・ビルド"
            Version = "16.2.0-7"
            ArchivePattern = "^mingw-w64-x86_64-libquadmath-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libquadmath-16.2.0-7-any.pkg.tar.zst"
            Sha256 = "3f01a34d40f535a38164660b93feeed7acbd5b481ad9246b85a9af28c5e11a81"
            DependsOn = @("mingw64-libgcc")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libquadmath-0.dll")
            Hidden = $true
        },

        # mingw-w64-x86_64-libiconv - サブディレクトリ抽出 (MinGW パッケージ、make と iconv の依存コンポーネント)
        @{
            Name = "mingw-w64-x86_64-libiconv"
            ShortName = "mingw64-libiconv"
            MenuGroup = "C/C++・ビルド"
            Version = "1.19.1-1"
            ArchivePattern = "^mingw-w64-x86_64-libiconv-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libiconv-1.19.1-1-any.pkg.tar.zst"
            Sha256 = "50e915aa36fdbe6c84acc8954e939275609ba051cdb4eeeff3884453c28efde0"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libiconv-2.dll")
            Hidden = $true
        },

        # mingw-w64-x86_64-gettext-runtime - サブディレクトリ抽出 (MinGW パッケージ、make と iconv の依存コンポーネント)
        @{
            Name = "mingw-w64-x86_64-gettext-runtime"
            ShortName = "mingw64-gettext-runtime"
            MenuGroup = "C/C++・ビルド"
            Version = "1.0-1"
            ArchivePattern = "^mingw-w64-x86_64-gettext-runtime-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "\.dll$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-gettext-runtime-1.0-1-any.pkg.tar.zst"
            Sha256 = "be68d7f260633284b910c588c6d82ee304a81c8817a686d2cd9df83f872c27af"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("libintl-8.dll")
            Hidden = $true
        },

        # GNU Make - Subdirectory extraction (MinGW package)
        @{
            Name = "GNU Make"
            ShortName = "make"
            MenuGroup = "C/C++・ビルド"
            Version = "4.4.1-7"
            ArchivePattern = "^mingw-w64-x86_64-make-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "^mingw32-make\.exe$"
            RenameFiles = @{ "mingw32-make.exe" = "make.exe" }
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-make-4.4.1-7-any.pkg.tar.zst"
            Sha256 = "f8a6252ab47eb953c4802f39a1b416faaf166654e97d6e79bf1fa4db1925f98a"
            DependsOn = @("mingw64-libwinpthread", "mingw64-libgcc", "mingw64-libstdcxx", "mingw64-libgomp", "mingw64-libatomic", "mingw64-libquadmath", "mingw64-libiconv", "mingw64-gettext-runtime")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("make.exe")
            DefaultChecked = $true
        },

        # NASM - Subdirectory extraction (公式 win64 ZIP から nasm.exe と ndisasm.exe)
        @{
            Name = "NASM"
            ShortName = "nasm"
            MenuGroup = "C/C++・ビルド"
            Version = "3.02"
            ArchivePattern = "^nasm-.*-win64\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^(nasm|ndisasm)\.exe$"
            DownloadUrl = "https://www.nasm.us/pub/nasm/releasebuilds/3.02/win64/nasm-3.02-win64.zip"
            Sha256 = "161d0bfaff53c2f9e9f3e69fd0672323ebabafd1268976a5cec11be92a19aee7"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("nasm.exe", "ndisasm.exe")
            DefaultChecked = $true
        },

        # Strawberry Perl - TargetDirectory extraction (portable ZIP)
        # perl.exe を strawberry-perl.exe に改名し、perl\bin を PATH の後段へ追加します。
        # Git 付属の Perl (msys) を前提とするシェル スクリプトが perl で起動するものを変えないためです。
        # 同梱の gcc や make がある c\bin は、PATH に追加しません。
        @{
            Name = "Strawberry Perl"
            ShortName = "strawberry-perl"
            MenuGroup = "C/C++・ビルド"
            Version = "5.42.3.2"
            ArchivePattern = "^strawberry-perl-.*-64bit-portable\.zip$"
            ExtractStrategy = "TargetDirectory"
            TargetDirectory = "strawberry-perl"
            ArchiveIncludePaths = @("perl/bin", "perl/lib", "licenses", "win32", "README.txt", "DISTRIBUTIONS.txt")
            PostSetupScript = "strawberry-perl-setup.ps1"
            DownloadUrl = "https://github.com/StrawberryPerl/Perl-Dist-Strawberry/releases/download/SP_54232_64bit/strawberry-perl-5.42.3.2-64bit-portable.zip"
            Sha256 = "102f1c85d0b12e3e03931e07bf755a12d556726fac2f1a5f18f64f09f74f1cca"
            DependsOn = @()
            PathDirs = @("strawberry-perl\perl\bin")
            PathPosition = "Append"
            EnvVars = @{}
            DetectFiles = @("strawberry-perl\perl\bin\strawberry-perl.exe")
            DefaultChecked = $true
        },

        # WinFlexBison - TargetDirectory extraction with flex/bison aliases
        @{
            Name = "WinFlexBison"
            ShortName = "winflexbison"
            MenuGroup = "C/C++・ビルド"
            Version = "2.5.26"
            ArchivePattern = "^win_flex_bison-.*\.zip$"
            ExtractStrategy = "TargetDirectory"
            TargetDirectory = "winflexbison"
            PostSetupScript = "winflexbison-setup.ps1"
            DownloadUrl = "https://github.com/lexxmark/winflexbison/releases/download/v2.5.26/win_flex_bison-2.5.26.zip"
            Sha256 = "d6b348e63ef2a1101298ace92f70db4ce917af9ac85afd4e822bea9aa7f9e18a"
            DependsOn = @()
            PathDirs = @("winflexbison")
            EnvVars = @{}
            DetectFiles = @(
                "winflexbison\win_flex.exe",
                "winflexbison\win_bison.exe",
                "winflexbison\flex.exe",
                "winflexbison\bison.exe"
            )
            DefaultChecked = $true
        },

        # clang-format - Subdirectory extraction (LLVM release package)
        @{
            Name = "clang-format"
            ShortName = "clang-format"
            MenuGroup = "C/C++・ビルド"
            Version = "23.1.7"
            ArchivePattern = "^clang\+llvm-.*-x86_64-pc-windows-msvc\.tar\.xz$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "^(clang-format\.exe|git-clang-format|git-clang-format\.bat)$"
            PostSetupScript = "clang-format-setup.ps1"
            DownloadUrl = "https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.7/clang+llvm-23.1.7-x86_64-pc-windows-msvc.tar.xz"
            Sha256 = "3e54d03209f260e806a303304766ce1c8451b931f846fbfb94938416c632eac0"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("clang-format.exe")
            DefaultChecked = $true
        },

        # libclang - pip install (Clang Python Bindings と libclang.dll)
        @{
            Name = "libclang"
            ShortName = "libclang"
            MenuGroup = "C/C++・ビルド"
            Version = "18.1.1"
            ArchivePattern = "^$"
            ExtractStrategy = "PipInstall"
            PipPackage = "libclang"
            DependsOn = @("python")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("python3\Lib\site-packages\clang\native\libclang.dll")
            DefaultChecked = $true
        },

        # editorconfig-checker - Subdirectory extraction
        @{
            Name = "editorconfig-checker"
            ShortName = "editorconfig-checker"
            MenuGroup = "品質・計測"
            Version = "4.1.0"
            ArchivePattern = "^editorconfig-checker-windows-amd64-.*\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^editorconfig-checker\.exe$"
            DownloadUrl = "https://github.com/editorconfig-checker/editorconfig-checker/releases/download/v4.1.0/editorconfig-checker-windows-amd64.zip"
            Sha256 = "cbc1a782f7061f06cf58e8667c0b8e6c3e8f502760567e5b4d4198398478f5a3"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("editorconfig-checker.exe")
            DefaultChecked = $true
        },

        # yamllint - pip install
        @{
            Name = "yamllint"
            ShortName = "yamllint"
            MenuGroup = "品質・計測"
            Version = "1.38.0"
            ArchivePattern = "^$"
            ExtractStrategy = "PipInstall"
            PipPackage = "yamllint"
            PipDependencies = @("pathspec", "pyyaml")
            DependsOn = @("python")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("python3\Scripts\yamllint.exe")
            DefaultChecked = $true
        },

        # textlint - npm global install
        @{
            Name = "textlint"
            ShortName = "textlint"
            MenuGroup = "品質・計測"
            Version = "16.1.4"
            ArchivePattern = "^textlint-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "textlint"
            NpmDependencies = @("textlint-rule-preset-ja-technical-writing@^12.1.0", "textlint-rule-preset-ja-spacing@^3.1.0")
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("textlint.cmd")
            DefaultChecked = $true
        },

        # ripgrep - Subdirectory extraction (rg.exe only)
        @{
            Name = "ripgrep"
            ShortName = "rg"
            MenuGroup = "品質・計測"
            Version = "16.0.0"
            ArchivePattern = "^ripgrep-.*-x86_64-pc-windows-msvc\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^rg\.exe$"
            DownloadUrl = "https://github.com/BurntSushi/ripgrep/releases/download/16.0.0/ripgrep-16.0.0-x86_64-pc-windows-msvc.zip"
            Sha256 = "f418ae83e63046a94a7b5f3a44bf3a169f66e689164856ecee02547131c73931"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("rg.exe")
            DefaultChecked = $true
        },

        # cloc - SingleExecutable extraction
        @{
            Name = "cloc"
            ShortName = "cloc"
            MenuGroup = "品質・計測"
            Version = "2.12"
            ArchivePattern = "^cloc-\d+\.\d+\.exe$"
            ExtractStrategy = "SingleExecutable"
            TargetName = "cloc.exe"
            DownloadUrl = "https://github.com/AlDanial/cloc/releases/download/v2.12/cloc-2.12.exe"
            Sha256 = "b800034063ae3e3733ce34579d5d74cacd4dc4b842534d3f4b910d5a03ef63b1"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("cloc.exe")
            DefaultChecked = $true
        },

        # innoextract - Subdirectory extraction
        @{
            Name = "innoextract"
            ShortName = "innoextract"
            MenuGroup = "品質・計測"
            Version = "1.9"
            ArchivePattern = "innoextract-.*-windows\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^innoextract\.exe$"
            DownloadUrl = "https://github.com/dscharrer/innoextract/releases/download/1.9/innoextract-1.9-windows.zip"
            Sha256 = "6989342c9b026a00a72a38f23b62a8e6a22cc5de69805cf47d68ac2fec993065"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("innoextract.exe")
            DefaultChecked = $true
        },

        # OpenCppCoverage - InnoSetup extraction (requires innoextract)
        @{
            Name = "OpenCppCoverage"
            ShortName = "opencppcoverage"
            MenuGroup = "品質・計測"
            Version = "0.9.9.0"
            # 版は同じで、配置の処理や定義だけを変えたときに 1 増やします。版を上げたら消します。
            Revision = 1
            ArchivePattern = "OpenCppCoverageSetup-x64-.*\.exe$"
            ExtractStrategy = "InnoSetup"
            ExtractPath = "app"
            TargetDirectory = "OpenCppCoverage"
            DownloadUrl = "https://github.com/OpenCppCoverage/OpenCppCoverage/releases/download/release-0.9.9.0/OpenCppCoverageSetup-x64-0.9.9.0.exe"
            Sha256 = "2295a733da39412c61e4f478677519dd0bb1893d88313ce56b468c9e50517888"
            DependsOn = @("innoextract")
            PathDirs = @("OpenCppCoverage")
            EnvVars = @{}
            DetectFiles = @("OpenCppCoverage\OpenCppCoverage.exe")
            DefaultChecked = $true
        },

        # ReportGenerator - SubdirectoryToTarget extraction
        @{
            Name = "ReportGenerator"
            ShortName = "reportgenerator"
            MenuGroup = "品質・計測"
            Version = "5.6.3"
            ArchivePattern = "ReportGenerator_.*\.zip$"
            ExtractStrategy = "SubdirectoryToTarget"
            ExtractPath = "net47"
            TargetDirectory = "ReportGenerator"
            DownloadUrl = "https://github.com/danielpalme/ReportGenerator/releases/download/v5.6.3/ReportGenerator_5.6.3.zip"
            Sha256 = "f5f7c00d0051b6434276558a779dc86590564cdab0ad586c23d220c36736868f"
            DependsOn = @()
            PathDirs = @("ReportGenerator")
            EnvVars = @{}
            DetectFiles = @("ReportGenerator\ReportGenerator.exe")
            DefaultChecked = $true
        },

        # Pandoc - Standard extraction
        @{
            Name = "Pandoc"
            ShortName = "pandoc"
            MenuGroup = "ドキュメント変換・生成"
            Version = "3.15"
            ArchivePattern = "pandoc-.*-windows-x86_64\.zip$"
            ExtractStrategy = "Standard"
            DownloadUrl = "https://github.com/jgm/pandoc/releases/download/3.15/pandoc-3.15-windows-x86_64.zip"
            Sha256 = "e2a4ef90759932b574f4e4afcf624b7f8b9b14cbba8744e86266a9096d351247"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("pandoc.exe")
            DefaultChecked = $true
        },

        # pandoc-crossref - Standard extraction
        @{
            Name = "pandoc-crossref"
            ShortName = "pandoc-crossref"
            MenuGroup = "ドキュメント変換・生成"
            Version = "0.3.27"
            ArchivePattern = "pandoc-crossref-Windows-X64-.*\.7z$"
            ExtractStrategy = "Standard"
            DownloadUrl = "https://github.com/lierdakil/pandoc-crossref/releases/download/v0.3.27/pandoc-crossref-Windows-X64.7z"
            Sha256 = "a44cff2a5e8ce124cde1b92e9598641398b0cf44a187c786a116dbd56404db8e"
            DependsOn = @("pandoc")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("pandoc-crossref.exe")
            DefaultChecked = $true
        },

        # Doxygen - Standard extraction
        # 1.18.0 は C 関数を自己参照と誤判定する回帰があるため使用しない (doxygen/doxygen#12385)。
        # 1.19.0 以降がリリースされるまで 1.17.0 に固定する。
        @{
            Name = "Doxygen"
            ShortName = "doxygen"
            MenuGroup = "ドキュメント変換・生成"
            Version = "1.17.0"
            ArchivePattern = "doxygen-.*\.windows\.x64\.bin\.zip$"
            ExtractStrategy = "Standard"
            DownloadUrl = "https://github.com/doxygen/doxygen/releases/download/Release_1_17_0/doxygen-1.17.0.windows.x64.bin.zip"
            Sha256 = "94594407c4cbca3049d76aacbb05d4a6f7d0f4e93c0de410b825d25ca5621c83"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("doxygen.exe")
            DefaultChecked = $true
        },

        # doxybook2 - Subdirectory extraction
        @{
            Name = "doxybook2"
            ShortName = "doxybook2"
            MenuGroup = "ドキュメント変換・生成"
            Version = "1.6.1"
            ArchivePattern = "doxybook2-windows-win64-v.*\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            DownloadUrl = "https://github.com/Antonz0/doxybook2/releases/download/v1.6.1/doxybook2-windows-win64-v1.6.1.zip"
            Sha256 = "f422cce9d1952b22431e0c9fb1652797cea90d8076c48a4ea8e2670faefbf1cc"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("doxybook2.exe")
            DefaultChecked = $true
        },

        # Widdershins - npm global install with full dependency tree
        @{
            Name = "Widdershins"
            ShortName = "widdershins"
            MenuGroup = "ドキュメント変換・生成"
            Version = "4.0.1"
            ArchivePattern = "^widdershins-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "widdershins"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("widdershins.cmd")
            DefaultChecked = $true
        },

        # MarkItDown - pip install (all extras)
        @{
            Name = "MarkItDown"
            ShortName = "markitdown"
            MenuGroup = "ドキュメント変換・生成"
            Version = "0.1.10"
            ArchivePattern = "^$"
            ExtractStrategy = "PipInstall"
            PipPackage = "markitdown[all]"
            DependsOn = @("python")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("python3\Scripts\markitdown.exe")
            DefaultChecked = $true
        },

        # MkDocs - pip install
        @{
            Name = "MkDocs"
            ShortName = "mkdocs"
            MenuGroup = "MkDocs"
            Version = "1.6.1"
            ArchivePattern = "^$"
            ExtractStrategy = "PipInstall"
            PipPackage = "mkdocs"
            DependsOn = @("python")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("python3\Scripts\mkdocs.exe")
            DefaultChecked = $true
        },

        # MkDocs Material - pip install
        @{
            Name = "MkDocs Material"
            ShortName = "mkdocs-material"
            MenuGroup = "MkDocs"
            Version = "9.8.3"
            ArchivePattern = "^$"
            ExtractStrategy = "PipInstall"
            PipPackage = "mkdocs-material"
            DependsOn = @("python", "mkdocs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("python3\Lib\site-packages\material\__init__.py")
            DefaultChecked = $true
        },

        # Markdown Callouts - pip install
        @{
            Name = "Markdown Callouts"
            ShortName = "markdown-callouts"
            MenuGroup = "MkDocs"
            Version = "0.4.0"
            ArchivePattern = "^$"
            ExtractStrategy = "PipInstall"
            PipPackage = "markdown-callouts"
            DependsOn = @("python")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("python3\Lib\site-packages\markdown_callouts\__init__.py")
            DefaultChecked = $true
        },

        # MkDocs Awesome Nav - pip install
        @{
            Name = "MkDocs Awesome Nav"
            ShortName = "mkdocs-awesome-nav"
            MenuGroup = "MkDocs"
            Version = "3.3.0"
            ArchivePattern = "^$"
            ExtractStrategy = "PipInstall"
            PipPackage = "mkdocs-awesome-nav"
            DependsOn = @("python", "mkdocs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("python3\Lib\site-packages\mkdocs_awesome_nav\__init__.py")
            DefaultChecked = $true
        },

        # Marp CLI - npm global install with full dependency tree
        @{
            Name = "Marp CLI"
            ShortName = "marp-cli"
            MenuGroup = "スライド・図版・メディア"
            Version = "4.5.1"
            ArchivePattern = "^marp-team-marp-cli-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "@marp-team/marp-cli"
            Browser = "Edge"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("marp.cmd")
            DefaultChecked = $true
        },

        # Mermaid CLI - npm global install with full dependency tree
        @{
            Name = "Mermaid CLI"
            ShortName = "mermaid-cli"
            MenuGroup = "スライド・図版・メディア"
            Version = "12.2.0"
            ArchivePattern = "^mermaid-js-mermaid-cli-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "@mermaid-js/mermaid-cli"
            Browser = "Edge"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("mmdc.cmd")
            DefaultChecked = $true
        },

        # Graphviz - SubdirectoryToTarget extraction
        @{
            Name = "Graphviz"
            ShortName = "graphviz"
            MenuGroup = "スライド・図版・メディア"
            Version = "16.1.3"
            ArchivePattern = "windows_10_cmake_Release_Graphviz-.*-win64\.zip$"
            ExtractStrategy = "SubdirectoryToTarget"
            ExtractPath = "bin"
            TargetDirectory = "graphviz"
            DownloadUrl = "https://gitlab.com/api/v4/projects/4207231/packages/generic/graphviz-releases/16.1.3/windows_10_cmake_Release_Graphviz-16.1.3-win64.zip"
            Sha256 = "8713d2d0f19294c163d56650b8bf53f41030fc4308ce2389efd075d818428573"
            DependsOn = @()
            PathDirs = @("graphviz")
            EnvVars = @{}
            DetectFiles = @("graphviz\dot.exe")
            DefaultChecked = $true
        },

        # PlantUML - JarWithWrapper extraction
        @{
            Name = "PlantUML"
            ShortName = "plantuml"
            MenuGroup = "スライド・図版・メディア"
            Version = "1.2026.10"
            ArchivePattern = "plantuml-.*\.jar$"
            ExtractStrategy = "JarWithWrapper"
            JarName = "plantuml.jar"
            WrapperName = "plantuml.cmd"
            WrapperContent = @"
@echo off
setlocal

set "SCRIPT_DIR=%~dp0"
set "JAVA_HOME=%SCRIPT_DIR%jdk-25"
"%JAVA_HOME%\bin\java.exe" -jar "%SCRIPT_DIR%plantuml.jar" %*

endlocal
"@
            DownloadUrl = "https://github.com/plantuml/plantuml/releases/download/v1.2026.10/plantuml-1.2026.10.jar"
            Sha256 = "e9bc9e6b2eb715e8c0c929f3dcb5fc1923be13f37599b09c293c66d354e88686"
            DependsOn = @("jdk")
            PathDirs = @()
            EnvVars = @{ "PLANTUML_HOME" = "" }
            DetectFiles = @("plantuml.jar", "plantuml.cmd")
            DefaultChecked = $true
        },

        # Inkscape - SubdirectoryToTarget extraction
        @{
            Name = "Inkscape"
            ShortName = "inkscape"
            MenuGroup = "スライド・図版・メディア"
            Version = "1.4.4"
            ArchivePattern = "^inkscape-.*-x64\.7z$"
            ExtractStrategy = "SubdirectoryToTarget"
            ExtractPath = ""
            TargetDirectory = "inkscape"
            DownloadUrl = "https://inkscape.org/gallery/item/59503/inkscape-1.4.4_2026-05-05_dcaf3e7-x64_mHK170m.7z"
            Sha256 = "c4dbd64a92628abe7d7316c43f9325396e4d48417866027ee3d993d4f5b54c6a"
            DownloadFileName = "inkscape-1.4.4-x64.7z"
            DownloadHeaders = @{
                "User-Agent" = "Mozilla/5.0"
                "Referer" = "https://inkscape.org/release/inkscape-1.4.4/windows/64-bit/compressed-7z/dl/"
            }
            DependsOn = @()
            PathDirs = @("inkscape\bin")
            PathPosition = "Append"
            EnvVars = @{}
            DetectFiles = @("inkscape\bin\inkscape.exe")
            SkipIfCommand = "inkscape"
            DisableIfCommand = "inkscape"
            DefaultChecked = $true
        },

        # FFmpeg - SubdirectoryToTarget extraction
        @{
            Name = "FFmpeg"
            ShortName = "ffmpeg"
            MenuGroup = "スライド・図版・メディア"
            Version = "9.1"
            ArchivePattern = "^ffmpeg-.*-essentials_build\.zip$"
            ExtractStrategy = "SubdirectoryToTarget"
            ExtractPath = "bin"
            TargetDirectory = "ffmpeg"
            DownloadUrl = "https://github.com/GyanD/codexffmpeg/releases/download/9.1/ffmpeg-9.1-essentials_build.zip"
            Sha256 = "b9bbbb3acece000cbeec994f856649354e52c773807841e78908374b24d658fd"
            DownloadFileName = "ffmpeg-9.1-essentials_build.zip"
            DependsOn = @()
            PathDirs = @("ffmpeg")
            EnvVars = @{}
            DetectFiles = @("ffmpeg\ffmpeg.exe", "ffmpeg\ffprobe.exe", "ffmpeg\ffplay.exe")
            SkipIfCommand = "ffmpeg"
            DisableIfCommand = "ffmpeg"
            # 出力の 2 行目以降にあるコンパイラーの版を拾わないよう、先頭行の版 (リリース版の番号または開発版の日付) だけを抜き出します。
            VersionArgs = @("-version")
            VersionOutputPattern = 'ffmpeg version (\d+(?:\.\d+)+|\d{4}-\d{2}-\d{2})'
            DefaultChecked = $true
        },

        # UDEV Gothic HSRF JPDOC EM - Font package
        @{
            Name = "UDEV Gothic HSRF JPDOC EM"
            ShortName = "udev-gothic-hsrf-jpdoc-em"
            MenuGroup = "スライド・図版・メディア"
            Version = "2.2.0.2"
            ArchivePattern = "^UDEVGothic_HSRF_EM_v\d+(?:\.\d+)+\.zip$"
            ExtractStrategy = "TargetDirectory"
            FilePattern = "^UDEVGothicHSRFJPDOCEM-(Regular|Bold|Italic|BoldItalic)\.ttf$"
            Flatten = $true
            TargetDirectory = "fonts\UDEVGothicHSRFJPDOCEM"
            PostSetupScript = "font-setup.ps1"
            DownloadUrl = "https://github.com/Hondarer/udev-gothic-rf/releases/download/v2.2.0.2/UDEVGothic_HSRF_EM_v2.2.0.2.zip"
            Sha256 = "6244438eccc2bfe4d854719a4868bed7d7237f22eb3215ce37fa3120ca566eff"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("fonts\UDEVGothicHSRFJPDOCEM\UDEVGothicHSRFJPDOCEM-Regular.ttf")
            DisableIfFont = "UDEV Gothic HSRFJPDOCEM"
            DefaultChecked = $true
        },

        # Puppeteer - npm global install with full dependency tree
        @{
            Name = "Puppeteer"
            ShortName = "puppeteer"
            MenuGroup = "文書処理用ライブラリ"
            Version = "25.19.0"
            ArchivePattern = "^puppeteer-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "puppeteer"
            Browser = "Edge"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{
                "PUPPETEER_SKIP_DOWNLOAD" = "1"
            }
            EnvVarIsLiteral = @("PUPPETEER_SKIP_DOWNLOAD")
            DetectFiles = @("node_modules\puppeteer\package.json")
            DefaultChecked = $true
        },

        # MiniSearch - npm global install
        @{
            Name = "MiniSearch"
            ShortName = "minisearch"
            MenuGroup = "文書処理用ライブラリ"
            Version = "7.2.0"
            ArchivePattern = "^minisearch-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "minisearch"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("node_modules\minisearch\package.json")
            DefaultChecked = $true
        },

        # @plantuml/core - npm global install
        @{
            Name = "@plantuml/core"
            ShortName = "plantuml-core"
            MenuGroup = "文書処理用ライブラリ"
            Version = "1.2026.10"
            ArchivePattern = "^plantuml-core-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "@plantuml/core"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("node_modules\@plantuml\core\package.json")
            DefaultChecked = $true
        },

        # sharp - npm global install with platform optional packages
        @{
            Name = "sharp"
            ShortName = "sharp"
            MenuGroup = "文書処理用ライブラリ"
            Version = "0.35.6"
            ArchivePattern = "^sharp-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "sharp"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("node_modules\sharp\package.json")
            DefaultChecked = $true
        },

        # minimist - npm global install
        @{
            Name = "minimist"
            ShortName = "minimist"
            MenuGroup = "文書処理用ライブラリ"
            Version = "1.2.8"
            ArchivePattern = "^minimist-\d+\.\d+\.\d+\.tgz$"
            ExtractStrategy = "NpmInstall"
            NpmPackage = "minimist"
            DependsOn = @("nodejs")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("node_modules\minimist\package.json")
            DefaultChecked = $true
        },

        # gh - Subdirectory extraction (GitHub CLI)
        @{
            Name = "GitHub CLI"
            ShortName = "gh"
            MenuGroup = "Git ホスティング・AI"
            Version = "2.108.0"
            ArchivePattern = "^gh_.*_windows_amd64\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^gh\.exe$"
            DownloadUrl = "https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_windows_amd64.zip"
            Sha256 = "fbf16c540c4c167fd0b55da15e52cd62ee47a36bdb54e3092583699eff301ef7"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{ "GH_TELEMETRY" = "false" }
            EnvVarIsLiteral = @("GH_TELEMETRY")
            DetectFiles = @("gh.exe")
            DefaultChecked = $true
        },

        # glab - Subdirectory extraction (GitLab CLI)
        @{
            Name = "GitLab CLI"
            ShortName = "glab"
            MenuGroup = "Git ホスティング・AI"
            Version = "1.140.0"
            ArchivePattern = "^glab_.*_windows_amd64\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^glab\.exe$"
            DownloadUrl = "https://gitlab.com/gitlab-org/cli/-/releases/v1.140.0/downloads/glab_1.140.0_windows_amd64.zip"
            Sha256 = "fbe54cfde07d8552f02b424412b91325442a3d95faa719227cd7012b626d8bf1"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{ "GLAB_SEND_TELEMETRY" = "false" }
            EnvVarIsLiteral = @("GLAB_SEND_TELEMETRY")
            DetectFiles = @("glab.exe")
            DefaultChecked = $true
        },

        # GitHub Copilot CLI - Subdirectory extraction
        @{
            Name = "GitHub Copilot CLI"
            ShortName = "copilot"
            MenuGroup = "Git ホスティング・AI"
            Version = "1.0.129"
            ArchivePattern = "^copilot-win32-x64-.*\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^copilot\.exe$"
            DownloadUrl = "https://github.com/github/copilot-cli/releases/download/v1.0.129/copilot-win32-x64.zip"
            Sha256 = "28efe3638a107a8046ac2ca6ee93d05f1e9fa65051748d2fc0b2d62df94b3eae"
            DownloadFileName = "copilot-win32-x64-1.0.129.zip"
            DependsOn = @("pwsh")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("copilot.exe")
            DisableIfCommand = "copilot"
            # 導入後は copilot.exe 自身が自己更新するため、Version は初回導入および明示的な再インストールで使用する版を示します。
            SelfUpdating = $true
            # 実行ファイルの版情報が無い場合に、メニューでの版表示のために実行する引数です。
            VersionArgs = @("--version")
            # 自己更新時に旧版を copilot.exe.old-<数値>-<数値> へ退避するため、アンインストールおよび再インストール時に削除します。
            CleanupPatterns = @("copilot.exe.old-*")
            DefaultChecked = $false
        },

        # Antigravity CLI - Subdirectory extraction
        @{
            Name = "Antigravity CLI"
            ShortName = "agy"
            MenuGroup = "Git ホスティング・AI"
            Version = "1.6.4"
            ArchivePattern = "^agy_cli_windows_x64-.*\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^antigravity\.exe$"
            # 公式インストーラーと同じく agy.exe の名前で配置します。
            RenameFiles = @{ "antigravity.exe" = "agy.exe" }
            DownloadUrl = "https://github.com/google-antigravity/antigravity-cli/releases/download/1.6.4/agy_cli_windows_x64.zip"
            Sha256 = "a8b1416142140342d262122c5047fc48a34d7dd8f9f0eb13f7454a5f528b1883"
            DownloadFileName = "agy_cli_windows_x64-1.6.4.zip"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("agy.exe")
            DisableIfCommand = "agy"
            # 導入後は agy.exe 自身が自己更新するため、Version は初回導入および明示的な再インストールで使用する版を示します。
            SelfUpdating = $true
            # agy.exe には版情報が無いため、メニューでの版表示のために実行する引数です。
            VersionArgs = @("--version")
            # 自己更新時に旧版を agy.exe.<数値>.old へ退避するため、アンインストールおよび再インストール時に削除します。
            CleanupPatterns = @("agy.exe.*.old")
            DefaultChecked = $false
        },

        # Claude Code CLI - NativeInstaller extraction
        @{
            Name = "Claude Code CLI"
            ShortName = "claude"
            MenuGroup = "Git ホスティング・AI"
            Version = "2.1.353"
            ArchivePattern = "^claude-.*-win32-x64\.exe$"
            # 公式インストーラー (install.ps1) と同じく、取得した claude.exe の install コマンドで導入します。
            # 導入先は公式の既定どおり HOME 配下 (.local\bin と .local\share\claude) で、bin には配置しません。
            ExtractStrategy = "NativeInstaller"
            TargetName = "claude.exe"
            InstallArguments = @("install", "<Version>")
            InstallRoot = "Home"
            # 公式インストーラーと同じ配布元です。stable チャネルの転送先ではなく、版を固定した URL を使用します。
            DownloadUrl = "https://downloads.claude.ai/claude-code-releases/2.1.353/win32-x64/claude.exe"
            Sha256 = "133e0a0bcd1da2ce0184474e050d8976e76b8697e499b46b537adb4af905c9db"
            DownloadFileName = "claude-2.1.353-win32-x64.exe"
            DependsOn = @()
            # InstallRoot = "Home" のため、PathDirs、DetectFiles、CleanupPatterns は HOME からの相対パスです。
            PathDirs = @(".local\bin")
            EnvVars = @{}
            DetectFiles = @(".local\bin\claude.exe")
            DisableIfCommand = "claude"
            # 導入後は claude.exe 自身が .local\bin\claude.exe を更新するため、Version は初回導入および明示的な再インストールで使用する版を示します。
            SelfUpdating = $true
            # claude.exe の版情報を読み取れない場合に、メニューでの版表示のために実行する引数です。
            VersionArgs = @("--version")
            # 公式のアンインストール手順と同じく、本体の各版 (.local\share\claude\versions) も削除します。設定 (.claude、.claude.json) は残します。
            CleanupPatterns = @(".local\share\claude\versions\*")
            DefaultChecked = $false
        },

        # Kiro CLI - MsiInstall extraction
        @{
            Name = "Kiro CLI"
            ShortName = "kiro-cli"
            MenuGroup = "Git ホスティング・AI"
            Version = "3.13.0"
            # Windows 向けの単体の実行ファイルは配布されておらず、MSI のみです。-system.msi (全ユーザー向け) は対象外です。
            ArchivePattern = "^kiro-cli-\d+(\.\d+)+-x86_64-pc-windows-msvc\.msi$"
            # 公式インストーラー (install.ps1) と同じく msiexec /i でユーザー単位にインストールします (管理者権限は不要)。
            # 導入先は MSI の既定の %LOCALAPPDATA%\Kiro-Cli で、製品登録とユーザー PATH の追加は MSI が行います。
            # kiro-cli update による自己更新も同じ MSI を同じ導入先へインストールするため、bin には配置しません。
            ExtractStrategy = "MsiInstall"
            InstallRoot = "LocalAppData"
            # アンインストール時に msiexec /x の対象を特定します。UpgradeCode は見本の値が流用されているため、製品名も照合します。
            MsiUpgradeCode = "{A1B2C3D4-E5F6-7890-ABCD-EF1234567890}"
            MsiProductName = "Kiro CLI"
            # 公式インストーラー (install.ps1) と同じ配布元です。latest ではなく版を固定した URL を使用します。
            DownloadUrl = "https://prod.download.cli.kiro.dev/stable/3.13.0/kiro-cli-x86_64-pc-windows-msvc.msi"
            Sha256 = "9ec186de126f9fca469835fc01079e0b3e361c5ae12ab21d6737dbdf138dd185"
            DownloadFileName = "kiro-cli-3.13.0-x86_64-pc-windows-msvc.msi"
            # kiro-cli.exe は VC++ ランタイム (MSVCP140.dll、VCRUNTIME140.dll など) を必要とし、MSI と install.ps1 のどちらも導入しません。
            # %LOCALAPPDATA%\Kiro-Cli の kiro-cli.exe は、PATH 上の bin に置いた DLL を読み込みます。
            DependsOn = @("vc-runtime")
            # InstallRoot = "LocalAppData" のため、PathDirs と DetectFiles は %LOCALAPPDATA% からの相対パスです。
            PathDirs = @("Kiro-Cli")
            EnvVars = @{}
            DetectFiles = @("Kiro-Cli\kiro-cli.exe")
            DisableIfCommand = "kiro-cli"
            # 導入後は kiro-cli.exe 自身が更新するため、Version は初回導入および明示的な再インストールで使用する版を示します。
            SelfUpdating = $true
            VersionArgs = @("--version")
            DefaultChecked = $false
        },

        # PsTools - TargetDirectory extraction
        @{
            Name = "PsTools"
            ShortName = "pstools"
            MenuGroup = "システム・文字コード"
            Version = ""
            DownloadVersion = "2.56"
            ArchivePattern = "^PSTools-.*\.zip$"
            ExtractStrategy = "TargetDirectory"
            TargetDirectory = "pstools"
            DownloadUrl = "https://download.sysinternals.com/files/PSTools.zip"
            Sha256Exempt = "取得元の URL に版がなく、中身が予告なく変わるため"
            DownloadFileName = "PSTools-2.56.zip"
            VersionSource = @{
                Type = "ZipEntry"
                Path = "psversion.txt"
                Pattern = "\d+(?:\.\d+)+"
            }
            DependsOn = @()
            PathDirs = @("pstools")
            EnvVars = @{}
            PostInstallScripts = @(
                @{
                    Path = "config\templates\pstools-accept-eula.ps1"
                    Arguments = @("-InstallDir", "<InstallDir>")
                }
            )
            DetectFiles = @("pstools\PsExec.exe", "pstools\PsPing.exe")
            DefaultChecked = $true
        },

        # nkf - Subdirectory extraction
        @{
            Name = "nkf"
            ShortName = "nkf"
            MenuGroup = "システム・文字コード"
            Version = "2.1.5"
            ArchivePattern = "nkf-bin-.*-windows\.zip$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = ""
            FilePattern = "^nkf\.exe$"
            DownloadUrl = "https://github.com/Hondarer/nkf-bin/releases/download/v2_1_5/nkf-bin-v2_1_5-windows.zip"
            Sha256 = "c77dfe3ba9dd81f14dc97ed2820ba8a5863e1169946df4e49182b49b9b115312"
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("nkf.exe")
            DefaultChecked = $true
        },

        # iconv - サブディレクトリ抽出 (mingw-w64-x86_64-iconv パッケージから iconv.exe を抽出)
        @{
            Name = "iconv"
            ShortName = "iconv"
            MenuGroup = "システム・文字コード"
            Version = "1.19.1-1"
            ArchivePattern = "^mingw-w64-x86_64-iconv-.*\.pkg\.tar\.zst$"
            ExtractStrategy = "Subdirectory"
            ExtractPath = "bin"
            FilePattern = "^iconv\.exe$"
            DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-iconv-1.19.1-1-any.pkg.tar.zst"
            Sha256 = "9a18a6a62ec313d9f3c044ad33cc3e0788bbf9a984eb4495c377e849ecf30b29"
            DependsOn = @("mingw64-libiconv", "mingw64-gettext-runtime")
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("iconv.exe")
            DefaultChecked = $true
        }
    )
}

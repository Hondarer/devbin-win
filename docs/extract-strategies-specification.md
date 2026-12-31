# Extract Strategies 仕様書

## 概要

Extract Strategies (抽出戦略) は、パッケージのアーカイブ ファイルを展開し、bin ディレクトリに配置する際の処理パターンを定義したものです。
各戦略は `subscripts/Devbin/Extract` に実装されており、`packages.psd1` の `ExtractStrategy` プロパティで指定されます。

定義駆動アーキテクチャの中核を担い、新しい戦略を追加することで、複数のパッケージに適用可能な処理パターンを標準化できます。

## 実装の場所

```text
subscripts/Devbin/Extract/
+- ArchiveExtraction.ps1        (共通の展開処理)
+- StandardStrategy.ps1         (Standard)
+- SubdirectoryStrategy.ps1     (Subdirectory, SubdirectoryToTarget)
+- TargetDirectoryStrategy.ps1  (VersionNormalized, TargetDirectory)
+- ExecutableStrategy.ps1       (JarWithWrapper, SingleExecutable)
+- InstallerStrategy.ps1        (SelfExtractingArchive, InnoSetup, VSBuildTools)
+- PackageManagerStrategy.ps1   (PipInstall, NpmInstall)
+- ExtractStrategy.ps1          (戦略の呼び分け)
```

## 戦略一覧

| 戦略名 | 説明 | 主な用途 |
|--------|------|---------|
| Standard | ZIP を展開し、すべてを bin に配置 | Node.js, Pandoc, Doxygen |
| Subdirectory | 特定のサブディレクトリのみ抽出 | nkf, GNU Make, innoextract, iconv, clang-format, ripgrep |
| SubdirectoryToTarget | サブディレクトリをターゲットディレクトリに抽出 | Graphviz, FFmpeg, Inkscape, Go, CMake |
| VersionNormalized | バージョン番号を正規化 | JDK, Python |
| TargetDirectory | 指定ディレクトリに展開 | .NET SDK, VS Code, WinFlexBison, Strawberry Perl |
| JarWithWrapper | JAR + cmd ラッパー生成 | PlantUML |
| SingleExecutable | 単一実行ファイルをコピー | NuGet, cloc, vswhere |
| NativeInstaller | 実行ファイル自身の導入コマンドで公式の手順どおりに導入 | Claude Code CLI |
| MsiExtract | MSI を msiexec /a で展開 (インストールなし) し、必要なファイルだけを bin へ配置 | (なし) |
| MsiInstall | MSI を msiexec /i で通常どおりインストール (製品登録と PATH の追加は MSI が行う)。bin には配置しない | Kiro CLI |
| BurnMsiExtract | WiX Burn 形式のインストーラーに添付された MSI を取り出し、msiexec /a で展開 (インストールなし) して必要なファイルだけを bin へ配置 | Visual C++ Runtime |
| SelfExtractingArchive | 自己解凍実行ファイルを実行 | Git (ポータブル版) |
| InnoSetup | innoextract で Inno Setup インストーラーを解凍 | OpenCppCoverage |
| VSBuildTools | Visual Studio Build Tools のセットアップ | VSBT |
| PipInstall | python -m pip install でパッケージをインストール | yamllint |
| NpmInstall | 保存した npm キャッシュから bin へ npm install -g --offline | pnpm, @antfu/ni |

## 導入の失敗とする条件

どの戦略でも、次の場合は導入の失敗とします。使えない部品を、導入済みと記録しないためです。

- 配布物の SHA-256 が、定義の `Sha256` と一致しない。どの戦略でも、展開や実行の直前に照合します。
- 配置先のファイルが使用中の場合など、コピーまたは移動できないファイルが 1 つでもある。
- 配置するファイルが 1 つもない。`FilePattern` に一致するファイルがない場合も含みます。
- `PostSetupScript` が 0 以外の終了コードを返した。
- `ArchiveIncludePaths` に書いたパスのファイルが、配布物に 1 つもない。
- `PostExtract` の `CopyFiles` で指定したファイルがない、またはコピーできない。
- PipInstall と NpmInstall で、コマンドが成功で終わっても、`DetectFiles` のファイルがない。

失敗した後の扱いは、[Setup-Bin.ps1 設計書](./setup-bin-design.md#導入の失敗) を参照してください。

## 空のフォルダーの扱い

アーカイブやインストーラーを展開して bin へ写す戦略では、`FilePattern` と `Flatten` のどちらも指定しない場合に、配布物の構成をそのまま写します。
ファイルが 1 つも入っていないフォルダーも、入れ子を含めて配置先に作ります。OpenCppCoverage の `Plugins\Exporter` のように、空のフォルダーがないと起動できない部品があるためです。

`FilePattern` か `Flatten` を指定した場合は、選んだファイルだけを配置し、空のフォルダーは作りません。
Standard 戦略で、アーカイブの直下が 1 つのフォルダーにまとまっていない場合も、ファイルを bin の直下へ集めるため、空のフォルダーは作りません。

作ったフォルダーは、ファイルと分けてマニフェストに記録します。詳細は [Setup-Bin.ps1 設計書](./setup-bin-design.md#マニフェストの構造) を参照してください。

## 共通関数

`ArchiveExtraction.ps1` では、複数の戦略で共有される共通関数を提供しています。

### Unblock-ArchiveFile

アーカイブ ファイルのブロックを解除します。
ダウンロードしたファイルに付加される Zone.Identifier 代替データ ストリームを削除します。

```powershell
function Unblock-ArchiveFile {
    param([string]$ArchiveFile)
    # ...
}
```

### Expand-ArchiveToTemp

アーカイブを一時ディレクトリに展開します。
ZIP、7z、zstd 圧縮 tar (.pkg.tar.zst)、および xz 圧縮 tar (.tar.xz) 形式に対応しています。

```powershell
function Expand-ArchiveToTemp {
    param(
        [string]$ArchiveFile,
        [string]$TempDir,
        [string[]]$IncludePaths = @()
    )
    # ...
}
```

`IncludePaths` を指定すると、そのパスのファイルだけを取り出します。ZIP だけに対応し、ほかの形式ではエラーにします。

### Get-ExtractedSourcePath

展開されたアーカイブの実際のソース パスを取得します。
単一フォルダーの場合はそのフォルダー パスを返し、複数フォルダーまたはファイルのみで構成される場合は TempDir を返します。

```powershell
function Get-ExtractedSourcePath {
    param([string]$TempDir)
    # ...
}
```

## 各戦略の詳細

### Standard 戦略

ZIP を展開し、すべてのファイルを bin ディレクトリに配置します。

#### パラメーター

なし (共通プロパティのみ)

#### 処理フロー

1. アーカイブをブロック解除
2. 一時ディレクトリに展開
3. ソースパスを特定
4. ソースに `node_modules\<パッケージ>` がある場合は、配置先の同名ディレクトリを削除してからコピーする (Node.js 付属 npm の旧ファイルが残らないようにする)
5. すべてのファイルを bin ディレクトリにコピー

#### 使用例

```powershell
@{
    Name = "Node.js"
    ShortName = "nodejs"
    ArchivePattern = "node-v.*-win-x64\.zip$"
    ExtractStrategy = "Standard"
    DownloadUrl = "https://nodejs.org/dist/v26.15.1/node-v26.15.1-win-x64.zip"
}
```

#### 適用パッケージ

Node.js, Pandoc, pandoc-crossref, Doxygen

### Subdirectory 戦略

アーカイブの展開後、指定されたサブディレクトリの内容のみを bin ディレクトリに配置します。
ZIP に加え、MSYS2 パッケージ形式 (.pkg.tar.zst) や tar.xz 形式にも対応しています。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| ExtractPath | 抽出するサブディレクトリのパス | string | ✅ |
| FilePattern | 抽出するファイル名のパターン (正規表現) | string | ❌ |
| RenameFiles | コピー時にファイル名を変更するマッピング | hashtable | ❌ |
| PostSetupScript | 抽出後に実行するスクリプトのファイル名 (BinDir を TargetPath として渡す) | string | ❌ |

#### 処理フロー

1. アーカイブをブロック解除
2. 一時ディレクトリに展開
3. ソースパスを特定
4. ExtractPath で指定されたサブディレクトリを検索
5. FilePattern が指定されている場合、パターンに一致するファイルのみをフィルタリング
6. RenameFiles が指定されている場合、ファイル名がキーに一致するファイルを値の名前に変更
7. サブディレクトリの内容を bin ディレクトリにコピー

#### 使用例

```powershell
@{
    Name = "nkf"
    ShortName = "nkf"
    ArchivePattern = "^nkf-bin-v2_1_5-windows\.zip$"
    ExtractStrategy = "Subdirectory"
    ExtractPath = ""
    FilePattern = "^nkf\.exe$"
    DownloadUrl = "https://github.com/Hondarer/nkf-bin/releases/download/v2_1_5/nkf-bin-v2_1_5-windows.zip"
}
```

ファイルパターンを使用した例:

```powershell
@{
    Name = "innoextract"
    ShortName = "innoextract"
    ArchivePattern = "innoextract-.*-windows\.zip$"
    ExtractStrategy = "Subdirectory"
    ExtractPath = "bin"
    FilePattern = "^innoextract\.exe$"
    DownloadUrl = "https://github.com/dscharrer/innoextract/releases/download/v1.9-beta1/innoextract-1.9-beta1-windows.zip"
}
```

MSYS2 パッケージ (.pkg.tar.zst) を使用した例:

`iconv.exe` は `mingw-w64-x86_64-libiconv` パッケージに含まれます。同じアーカイブから DLL のみを抽出する `mingw-w64-x86_64-libiconv` エントリとは別に、`iconv.exe` だけを抽出するエントリを定義します。

```powershell
@{
    Name = "iconv"
    ShortName = "iconv"
    ArchivePattern = "^mingw-w64-x86_64-libiconv-.*\.pkg\.tar\.zst$"
    ExtractStrategy = "Subdirectory"
    ExtractPath = "bin"
    FilePattern = "^iconv\.exe$"
    DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libiconv-1.19.1-1-any.pkg.tar.zst"
}
```

RenameFiles を使用してファイル名を変更する例:

```powershell
@{
    Name = "GNU Make"
    ShortName = "make"
    ArchivePattern = "^mingw-w64-x86_64-make-.*\.pkg\.tar\.zst$"
    ExtractStrategy = "Subdirectory"
    ExtractPath = "bin"
    FilePattern = "^mingw32-make\.exe$"
    RenameFiles = @{ "mingw32-make.exe" = "make.exe" }
    DownloadUrl = "https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-make-4.4.1-7-any.pkg.tar.zst"
}
```

この例では、`mingw32-make.exe` のファイル名を `make.exe` に変更して bin ディレクトリに配置します。

MSYS2 パッケージは展開すると `mingw64/` をルートとするディレクトリ構造になります。
`Get-ExtractedSourcePath` が `mingw64` を単一フォルダーとして認識するため、`ExtractPath` には `mingw64` を含めず、その配下のパス (例: `"bin"`) を指定します。

tar.xz アーカイブと PostSetupScript を使用した例:

```powershell
@{
    Name = "clang-format"
    ShortName = "clang-format"
    ArchivePattern = "^clang\+llvm-.*-x86_64-pc-windows-msvc\.tar\.xz$"
    ExtractStrategy = "Subdirectory"
    ExtractPath = "bin"
    FilePattern = "^(clang-format\.exe|git-clang-format|git-clang-format\.cmd)$"
    PostSetupScript = "clang-format-setup.ps1"
    DownloadUrl = "https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.7/clang+llvm-23.1.7-x86_64-pc-windows-msvc.tar.xz"
}
```

この例では、大規模な LLVM アーカイブから 3 ファイルのみを抽出し、`clang-format-setup.ps1` で `git-clang-format.bat` 内の `py` コマンドを `python3` に置換します。

#### 適用パッケージ

nkf, GNU Make, NASM, doxybook2, innoextract, iconv, mingw-w64-x86_64-libwinpthread, mingw-w64-x86_64-libgcc, mingw-w64-x86_64-libstdc++, mingw-w64-x86_64-libgomp, mingw-w64-x86_64-libatomic, mingw-w64-x86_64-libquadmath, mingw-w64-x86_64-libiconv, mingw-w64-x86_64-gettext-runtime, clang-format, ripgrep, GitHub CLI, GitLab CLI, GitHub Copilot CLI, Antigravity CLI

### SubdirectoryToTarget 戦略

ZIP を展開後、指定されたサブディレクトリの内容を指定のターゲット ディレクトリに配置します。
Subdirectory 戦略との違いは、抽出先が bin 直下ではなく、bin 内の特定のサブディレクトリになる点です。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| ExtractPath | 抽出するサブディレクトリのパス | string | ✅ |
| TargetDirectory | 配置先のディレクトリ名 (bin からの相対パス) | string | ✅ |

#### 処理フロー

1. アーカイブをブロック解除
2. 一時ディレクトリに展開
3. ソースパスを特定
4. ExtractPath で指定されたサブディレクトリを検索
5. bin 内に TargetDirectory を作成
6. サブディレクトリの内容を TargetDirectory にコピー

#### 使用例

```powershell
@{
    Name = "Graphviz"
    ShortName = "graphviz"
    ArchivePattern = "windows_10_cmake_Release_Graphviz-.*-win64\.zip$"
    ExtractStrategy = "SubdirectoryToTarget"
    ExtractPath = "bin"
    TargetDirectory = "graphviz"
    DownloadUrl = "https://gitlab.com/api/v4/projects/4207231/packages/generic/graphviz-releases/16.1.3/windows_10_cmake_Release_Graphviz-16.1.3-win64.zip"
}
```

この例では、アーカイブ内の `bin` フォルダーが `bin/graphviz` に配置されます。
FFmpeg も同一の戦略により、アーカイブ内の `bin` フォルダーを `bin/ffmpeg` に配置します。
`ExtractPath` に空文字列を指定すると、アーカイブのルート フォルダーの内容全体を配置します。
Go は、アーカイブ内の `go` フォルダーの内容全体を `bin/go` に配置します。  
CMake も、アーカイブの内容全体を `bin/cmake` に配置します。`cmake.exe` は、実行時に `share` フォルダーのモジュールを使用するためです。


```powershell
@{
    Name = "CMake"
    ShortName = "cmake"
    ArchivePattern = "cmake-.*-windows-x86_64\.zip$"
    ExtractStrategy = "SubdirectoryToTarget"
    ExtractPath = ""
    TargetDirectory = "cmake"
    DownloadUrl = "https://github.com/Kitware/CMake/releases/download/v4.5.2/cmake-4.5.2-windows-x86_64.zip"
}
```

#### 適用パッケージ

Graphviz, FFmpeg, Inkscape, Go, CMake

### VersionNormalized 戦略

ZIP を展開後、バージョン番号を含むディレクトリ名を正規化します。
パッケージのバージョンが更新された場合でも、一貫したディレクトリ名を維持できます。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| VersionPattern | バージョン番号を抽出する正規表現 | string | ✅ |
| TargetDirectory | ターゲットディレクトリ名 (プレースホルダー `{0}` にバージョンが埋め込まれる) | string | ✅ |

#### 処理フロー

1. アーカイブをブロック解除
2. 一時ディレクトリに展開
3. ソースパスを特定
4. VersionPattern でバージョン番号を抽出
5. TargetDirectory のプレースホルダー `{0}` をバージョンで置換
6. 正規化されたディレクトリ名で bin に配置

#### 使用例

```powershell
@{
    Name = "Microsoft JDK"
    ShortName = "jdk"
    ArchivePattern = "microsoft-jdk-.*-windows-x64\.zip$"
    ExtractStrategy = "VersionNormalized"
    VersionPattern = "^jdk-(\d+)"
    TargetDirectory = "jdk-{0}"
    DownloadUrl = "https://aka.ms/download-jdk/microsoft-jdk-25.0.5.1-windows-x64.zip"
}
```

この例では、`jdk-25.0.5.1+2` が `jdk-25` に正規化されます。

#### 適用パッケージ

Microsoft JDK

### TargetDirectory 戦略

ZIP を展開後、指定されたディレクトリ名で配置します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| TargetDirectory | ターゲットディレクトリ名 | string | ✅ |
| ArchiveIncludePaths | ZIP から取り出すパスの配列。省略時はすべてを展開 | string[] | ❌ |
| FilePattern | 配置するファイル名の正規表現。省略時はすべてのファイル | string | ❌ |
| Flatten | サブディレクトリのファイルも TargetDirectory の直下へ配置 | bool | ❌ |
| UseLongPathSupport | 長いパス対応を有効化 | bool | ❌ |
| PostSetupScript | 後処理スクリプトのファイル名 | string | ❌ |
| PostExtract | 後処理の定義 | hashtable | ❌ |

#### 処理フロー

1. アーカイブをブロック解除
2. 一時ディレクトリに展開。ArchiveIncludePaths が指定されている場合は、そのパスのファイルだけを展開
3. ソースパスを特定
4. TargetDirectory で指定された名前のディレクトリを bin に作成
5. ファイルをそのディレクトリにコピー。FilePattern が指定されている場合は、一致するファイルだけをコピー
6. PostSetupScript を実行 (指定されている場合)
7. PostExtract 処理を実行 (指定されている場合)

#### パスを指定した展開

配布物のうち、一部のファイルだけを使う場合は、`ArchiveIncludePaths` に取り出すパスを書きます。
使わないファイルを書き出さないため、大きな配布物を短い時間で導入できます。

```powershell
@{
    Name = "Strawberry Perl"
    ShortName = "strawberry-perl"
    ArchivePattern = "^strawberry-perl-.*-64bit-portable\.zip$"
    ExtractStrategy = "TargetDirectory"
    TargetDirectory = "strawberry-perl"
    ArchiveIncludePaths = @("perl/bin", "perl/lib", "licenses", "win32", "README.txt", "DISTRIBUTIONS.txt")
    PostSetupScript = "strawberry-perl-setup.ps1"
    DownloadUrl = "https://github.com/StrawberryPerl/Perl-Dist-Strawberry/releases/download/SP_54232_64bit/strawberry-perl-5.42.3.2-64bit-portable.zip"
}
```

- パスは、ZIP のルートからの相対パスです。ディレクトリを書くと、その配下のファイルをすべて取り出します。大文字と小文字は区別しません。
- 書いたパスのうち、該当するファイルが 1 つもないものがあれば、導入の失敗とします。配布物の構成が変わったことに気付くためです。
- 空のディレクトリは作りません。
- ZIP だけに対応しています。

#### PostExtract サポート

PostExtract では次の後処理をサポートしています。

- `CreateDirectories`: ディレクトリ作成
  ```powershell
  CreateDirectories = @("dir1", "dir2")
  ```

- `CopyFiles`: 追加ファイルのコピー
  ```powershell
  CopyFiles = @(
      @{
          Source = "source.txt"
          Destination = "dest.txt"
      }
  )
  ```

`CopyFiles.Source` の相対パスは、まずリポジトリ ルートを基準に解決されます。
ファイルが検出されない場合は、既存定義との互換性を保つため、現在の作業ディレクトリを基準に解決します。
Portable Git の MinGW PATH スクリプトなど、リポジトリで管理する追加ファイルは `subscripts` を正本として指定します。

#### 使用例

基本的な使用例:

```powershell
@{
    Name = ".NET SDK"
    ShortName = "dotnet10sdk"
    ArchivePattern = "dotnet-sdk-.*-win-x64\.zip$"
    ExtractStrategy = "TargetDirectory"
    TargetDirectory = "dotnet10sdk"
    DownloadUrl = "https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.405/dotnet-sdk-10.0.405-win-x64.zip"
}
```

PostSetupScript を使用した例:

```powershell
@{
    Name = "Python"
    ShortName = "python"
    ArchivePattern = "python-(\d+\.\d+)\.\d+-embed-amd64\.zip$"
    ExtractStrategy = "TargetDirectory"
    TargetDirectory = "python3"
    PostSetupScript = "python-setup.ps1"
    DownloadUrl = "https://www.python.org/ftp/python/3.14.11/python-3.14.11-embed-amd64.zip"
}
```

長いパス対応を有効にした例:

```powershell
@{
    Name = "VS Code"
    ShortName = "vscode"
    ArchivePattern = "VSCode-win32-x64-.*\.zip$"
    ExtractStrategy = "TargetDirectory"
    TargetDirectory = "vscode"
    UseLongPathSupport = $true
    DownloadUrl = "https://update.code.visualstudio.com/latest/win32-x64-archive/stable"
}
```

#### 適用パッケージ

.NET SDK, Python, VS Code, ReportGenerator, WinFlexBison, Strawberry Perl

### JarWithWrapper 戦略

JAR ファイルをコピーし、実行用の cmd ラッパースクリプトを生成します。Java アプリケーションの実行を簡素化します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| JarName | JAR ファイル名 | string | ✅ |
| WrapperName | ラッパースクリプト名 | string | ✅ |
| WrapperContent | ラッパースクリプトの内容 | string | ✅ |

#### 処理フロー

1. JAR ファイルをブロック解除
2. JAR ファイルを bin ディレクトリに JarName でコピー
3. WrapperContent の内容で WrapperName のラッパースクリプトを生成

#### 使用例

```powershell
@{
    Name = "PlantUML"
    ShortName = "plantuml"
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
}
```

#### 適用パッケージ

PlantUML

### SingleExecutable 戦略

実行ファイルを直接 bin ディレクトリにコピーします。アーカイブではなく、単一の実行ファイルをダウンロードする場合に使用します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| TargetName | コピー先のファイル名 | string | ❌ |

#### 処理フロー

1. 実行ファイルをブロック解除
2. TargetName が指定されている場合はその名前で、指定されていない場合は元のファイル名で bin ディレクトリにコピー

#### 使用例

```powershell
@{
    Name = "NuGet"
    ShortName = "nuget"
    ArchivePattern = "nuget\.exe$"
    ExtractStrategy = "SingleExecutable"
    TargetName = "nuget.exe"
    DownloadUrl = "https://dist.nuget.org/win-x86-commandline/v8.0.1/nuget.exe"
}
```

#### 適用パッケージ

NuGet, cloc, vswhere

### NativeInstaller 戦略

配布された実行ファイル自身が持つ導入コマンドを実行し、公式インストーラーと同じ導入先へ導入します。bin には何も配置しません。導入先は実行ファイルが HOME を基準に決めるため、`InstallRoot = "Home"` と組み合わせて使用します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| InstallArguments | 導入コマンドの引数。`<Version>` は `Version` に置き換える | string[] | ✅ |
| TargetName | 一時フォルダーへ複製するときのファイル名 | string | ❌ |

#### 処理フロー

1. 実行ファイルをブロック解除
2. 一時ディレクトリへ `TargetName` (未指定時は元のファイル名) で複製
3. プロセスの HOME を devbin-win が検出する HOME に合わせ、`InstallArguments` を付けて実行
4. 終了コードが 0 以外なら失敗とする

#### 使用例

```powershell
@{
    Name = "Claude Code CLI"
    ShortName = "claude"
    ArchivePattern = "^claude-.*-win32-x64\.exe$"
    ExtractStrategy = "NativeInstaller"
    TargetName = "claude.exe"
    InstallArguments = @("install", "<Version>")
    InstallRoot = "Home"
    PathDirs = @(".local\bin")
    DetectFiles = @(".local\bin\claude.exe")
}
```

#### 適用パッケージ

Claude Code CLI

### MsiExtract 戦略

MSI を `msiexec /a` (管理者展開) でインストールせずに一時フォルダーへ展開し、必要なファイルだけを bin へ配置します。
MSI を実行すると製品登録とユーザー PATH の変更が入りますが、この戦略はそれらを行いません。管理者権限も不要です。
展開イメージの容量 (MSI の展開後の容量) が一時フォルダーに必要で、展開後の一時フォルダーは削除します。
導入後に MSI で自己更新するツールは、自己更新の導入先と食い違うため、この戦略ではなく MsiInstall 戦略を使います。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| ExtractPath | 展開イメージの根からの相対パス (例: `LocalApp\Example`)。省略時は展開イメージ全体 | string | ❌ |
| FilePattern | 配置するファイル名の正規表現。省略時は ExtractPath 以下のすべてのファイル | string | ❌ |

#### 処理フロー

1. MSI のブロックを解除する
2. `msiexec /a <msi> /qn TARGETDIR=<一時フォルダー>\image /l*v <一時フォルダー>\msiexec.log` を実行する
3. 終了コードが 0 以外なら失敗とする (ログ中のエラー行を例外メッセージに含める)
4. `ExtractPath` 以下から `FilePattern` に一致するファイルを探す。ディレクトリや一致するファイルが無ければ失敗とする
5. 一致したファイルを相対パスを保ったまま bin へコピーし、ブロックを解除する

#### 使用例

```powershell
@{
    Name = "Example Tool"
    ShortName = "example"
    ArchivePattern = "^example-\d+(\.\d+)+-x64\.msi$"
    ExtractStrategy = "MsiExtract"
    ExtractPath = "LocalApp\Example"
    FilePattern = "^example\.exe$"
    DetectFiles = @("example.exe")
}
```

#### 適用パッケージ

なし (汎用の戦略として残しています)

### MsiInstall 戦略

公式インストーラーと同じく、MSI を `msiexec /i` で通常どおりインストールします。bin には何も配置しません。
導入先、製品登録 (「インストールされているアプリ」への登録)、ユーザー PATH の追加は MSI の定義に従います。ユーザー単位の MSI であれば管理者権限は不要です。
ツール自身が MSI で自己更新する場合でも、自己更新と devbin-win の導入先が同じになります。
`InstallRoot` と組み合わせ、`PathDirs` と `DetectFiles` を MSI の導入先に合わせます。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| MsiUpgradeCode | MSI の UpgradeCode。アンインストール対象の製品を特定する | string | ✅ |
| MsiProductName | MSI の製品名。UpgradeCode が他の製品と重複している場合に、別の製品を削除しないよう照合する | string | ✅ |

#### 処理フロー

1. MSI のブロックを解除する
2. `msiexec /i <msi> /quiet /norestart /l*v <一時フォルダー>\msiexec-install.log` を実行する
3. 終了コード 0、3010 (再起動が必要)、1641 (再起動を開始) を成功とし、それ以外は失敗とする (ログ中のエラー行を例外メッセージに含める)

アンインストールと再インストールでは、`MsiUpgradeCode` に関連付けられた導入済みの製品のうち製品名が `MsiProductName` と一致するものを、`msiexec /x <ProductCode> /quiet /norestart` で削除します。
終了コード 1605 (製品が既に無い) も成功とし、削除に失敗した場合は警告にとどめます。
MSI が PATH を追加・削除するため、devbin-win はこのパッケージの PATH を変更しません。

#### 使用例

```powershell
@{
    Name = "Kiro CLI"
    ShortName = "kiro-cli"
    ArchivePattern = "^kiro-cli-\d+(\.\d+)+-x86_64-pc-windows-msvc\.msi$"
    ExtractStrategy = "MsiInstall"
    InstallRoot = "LocalAppData"
    MsiUpgradeCode = "{A1B2C3D4-E5F6-7890-ABCD-EF1234567890}"
    MsiProductName = "Kiro CLI"
    PathDirs = @("Kiro-Cli")
    DetectFiles = @("Kiro-Cli\kiro-cli.exe")
}
```

#### 適用パッケージ

Kiro CLI

### BurnMsiExtract 戦略

WiX Burn 形式のインストーラー (複数の MSI を 1 つの exe にまとめた形式。例: `VC_redist.x64.exe`) を実行せずに、添付された MSI を取り出して `msiexec /a` で展開し、必要なファイルだけを bin へ配置します。
インストーラーを実行しないため、システム ディレクトリ、レジストリ、製品登録には変更を加えません。管理者権限も不要です。

Burn 形式の exe には、exe 本体の後ろに CAB 形式のコンテナーが連結されています。
先頭の UX コンテナーにはペイロード (同梱ファイル) の一覧を記した定義ファイル (BurnManifest、CAB 内の名前は `0`) が、2 つ目以降の添付コンテナーには MSI とその CAB が入っています。
`/layout` オプションは添付コンテナー内のファイルを書き出さないため、この戦略はコンテナーを直接読み出します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| BurnPackages | 取り出す MSI のパッケージ ID (BurnManifest の `MsiPackage` の `Id`) の配列 | string[] | ✅ |
| ExtractPath | 各 MSI の展開イメージの根からの相対パス (例: `System64`)。省略時は展開イメージ全体 | string | ❌ |
| FilePattern | 配置するファイル名の正規表現。省略時は ExtractPath 以下のすべてのファイル | string | ❌ |

#### 処理フロー

1. インストーラーのブロックを解除する
2. PE ヘッダーから `.wixburn` セクションを探し、exe 本体のサイズと各コンテナーのサイズを読む。セクションが無ければ失敗とする
3. 各コンテナーの位置を決める。exe 本体の直後から順に並ぶが、署名済みの exe 本体では元の署名がコンテナーの間に残るため、予定位置から先で CAB の先頭 (`MSCF`) とヘッダーのサイズが一致する位置を採用する
4. UX コンテナーを書き出し、System32 の `extrac32.exe` で展開して BurnManifest を読む (`expand.exe` は CAB 内のファイルが 1 つの場合に CAB の名前で書き出すため使用しない)
5. `BurnPackages` の各パッケージについて、`PayloadRef` が指すペイロードを添付コンテナーから取り出す。BurnManifest の `Hash` と一致しなければ失敗とする
6. ペイロードを BurnManifest の `FilePath` どおりの相対位置に並べ (msiexec が MSI の外部 CAB を見つけられるようにするため)、MSI を `msiexec /a` で展開する
7. MsiExtract 戦略と同じく、`ExtractPath` 以下から `FilePattern` に一致するファイルを bin へコピーし、ブロックを解除する

#### 使用例

```powershell
@{
    Name = "Visual C++ Runtime"
    ShortName = "vc-runtime"
    ArchivePattern = "^VC_redist\.x64-\d+(\.\d+)+\.exe$"
    ExtractStrategy = "BurnMsiExtract"
    BurnPackages = @("vcRuntimeMinimum_x64")
    ExtractPath = "System64"
    FilePattern = "\.dll$"
    DetectFiles = @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")
}
```

#### 適用パッケージ

Visual C++ Runtime

### SelfExtractingArchive 戦略

自己解凍実行ファイルを実行して展開します。7z.exe や Setup.exe などの自己解凍アーカイブに対応します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| TargetDirectory | 展開先ディレクトリ名 | string | ✅ |
| ExtractArgs | 実行時の引数 | string | ✅ |
| PostExtract | 後処理の定義 | hashtable | ❌ |

#### 処理フロー

1. アーカイブをブロック解除
2. TargetDirectory で指定された名前のディレクトリを bin に作成
3. 自己解凍実行ファイルを ExtractArgs の引数で実行
4. PostExtract 処理を実行 (指定されている場合)

#### 使用例

```powershell
@{
    Name = "Git"
    ShortName = "git"
    ArchivePattern = "PortableGit-.*-64-bit\.7z\.exe$"
    ExtractStrategy = "SelfExtractingArchive"
    TargetDirectory = "git"
    ExtractArgs = "-y"
    PostExtract = @{
        CreateDirectories = @("etc")
        CopyFiles = @(
            @{
                Source = "post-install.bat"
                Destination = "post-install.bat"
            }
        )
    }
    DownloadUrl = "https://github.com/git-for-windows/git/releases/download/v2.47.1.windows.1/PortableGit-2.47.1-64-bit.7z.exe"
    SkipIfCommand = "git"
    DisableIfCommand = "git"
}
```

#### 適用パッケージ

Git (ポータブル版)

### InnoSetup 戦略

`innoextract` を使用して Inno Setup インストーラーを展開します。
Inno Setup で作成されたインストーラーからファイルを抽出します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| ExtractPath | 展開後に抽出するサブディレクトリのパス | string | ✅ |
| TargetDirectory | 配置先のディレクトリ名 (bin からの相対パス) | string | ✅ |

#### 処理フロー

1. bin ディレクトリ内の innoextract.exe を使用してインストーラーを一時ディレクトリに展開
2. ExtractPath で指定されたサブディレクトリを特定
3. TargetDirectory で指定された名前のディレクトリへ、内容をコピー。すでにあるディレクトリの中のファイルは、消さずに重ねる

#### 依存関係

`innoextract` パッケージが事前にインストールされている必要があります。
`packages.psd1` における定義順序により、この依存関係は自動的に満たされます。

#### 使用例

```powershell
@{
    Name = "OpenCppCoverage"
    ShortName = "opencppcoverage"
    ArchivePattern = "OpenCppCoverageSetup-x64-.*\.exe$"
    ExtractStrategy = "InnoSetup"
    ExtractPath = "app"
    TargetDirectory = "OpenCppCoverage"
    DownloadUrl = "https://github.com/OpenCppCoverage/OpenCppCoverage/releases/download/release-0.9.9.0/OpenCppCoverageSetup-x64-0.9.9.0.exe"
}
```

この例では、Inno Setup インストーラーから `app` フォルダーが抽出され、`bin/OpenCppCoverage` に配置されます。

#### 適用パッケージ

OpenCppCoverage

### VSBuildTools 戦略

`Setup-VSBT.ps1` を呼び出して Visual Studio Build Tools をセットアップします。
MSVC と Windows SDK をポータブル形式でダウンロードおよび展開します。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| DisplayName | 表示名 | string | ✅ |
| ExtractedName | 展開先ディレクトリ名 | string | ✅ |
| VSBTConfig | VSBT の設定 | hashtable | ✅ |

VSBTConfig の詳細:

| プロパティ | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| MSVCVersion | MSVC バージョン (空文字列の場合は最新) | string | ✅ |
| SDKVersion | Windows SDK バージョン (空文字列の場合は最新) | string | ✅ |
| Target | ターゲットアーキテクチャ (カンマ区切りで複数指定可) | string | ✅ |
| HostArch | ホストアーキテクチャ | string | ✅ |

#### 処理フロー

1. Setup-VSBT.ps1 を実行
2. VSBTConfig で指定されたバージョンの MSVC と SDK をダウンロード
3. bin/vsbt に展開
4. 環境変数設定スクリプトを生成

#### 使用例

```powershell
@{
    Name = "Visual Studio Build Tools"
    ShortName = "vsbt"
    ArchivePattern = "^$"
    ExtractStrategy = "VSBuildTools"
    DisplayName = "Visual Studio Build Tools"
    ExtractedName = "vsbt"
    VSBTConfig = @{
        MSVCVersion = ""
        SDKVersion = ""
        Target = "x64"
        HostArch = "x64"
    }
    DownloadUrl = ""
}
```

#### 適用パッケージ

Visual Studio Build Tools

### PipInstall 戦略

`python -m pip install` を実行して Python パッケージをインストールします。
アーカイブ ファイルを使用せず、`packages/pip-packages/` の wheel を正本として読み込みます。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| PipPackage | pip パッケージ名 | string | ✅ |
| PipDependencies | オフライン用に一緒に取得・確認する pip 依存パッケージ名 | string[] | ❌ |
| Version | インストールするバージョン (指定時は `==Version` として渡す) | string | ❌ |

#### 処理フロー

1. Python の `TargetDirectory` (現行は `python3`) 配下の `python.exe` を特定
2. `packages\pip-packages\` に `PipPackage` と `PipDependencies` の wheel が揃っていることを確認
3. wheel が不足している場合は PyPI へ直接フォールバックせずエラー終了
4. `Lib\site-packages` の `.dist-info` のうち、ファイルが 1 つもないものを削除 (pip は、名前だけで導入済みと判断し、導入を省くため)
5. `--no-index --find-links` でオフラインインストール
6. `PipPackage` と `PipDependencies` の `.dist-info` に `RECORD` があることと、`DetectFiles` のファイルがあることを確認

#### オフライン対応

`Get-Packages.ps1` 実行時に Python が利用可能であれば、`PipPackage` と `PipDependencies` の wheel が `packages/pip-packages/` に保存されます。
インストール時に不足している場合は `Get-Packages.ps1` による取得を試行し、取得後も不足する場合はエラーで停止します。
`PipInstall` は PyPI への直接フォールバックを行いません。

#### 使用例

```powershell
@{
    Name = "yamllint"
    ShortName = "yamllint"
    Version = "1.38.0"
    ArchivePattern = "^$"
    ExtractStrategy = "PipInstall"
    PipPackage = "yamllint"
    PipDependencies = @("pathspec", "pyyaml")
    DependsOn = @("python")
    DetectFiles = @("python3\Scripts\yamllint.exe")
}
```

#### 適用パッケージ

yamllint

### NpmInstall 戦略

devbin-win のインストール先 (`$BinDir`) を npm のグローバル prefix として、`npm install -g --offline` を実行します。
パッケージは ShortName ごとに保存した npm 自身のキャッシュから、常にオフラインで導入します。
配置、コマンド shim、依存関係の解決はすべて npm が行うため、利用者が同じ prefix で `npm -g` を実行した結果と違いはありません。

#### パラメーター

| パラメーター | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| NpmPackage | npm パッケージ名 | string | ✅ |
| Version | インストールするバージョン (指定時は `@Version` として渡す) | string | ❌ |
| NpmDependencies | 本体と一緒に `npm install -g` で明示的に導入する npm package spec | string[] | ❌ |
| NpmIgnoreScripts | npm lifecycle scripts を無効化するか。未指定時は `$true` (`--ignore-scripts`)。`$false` の場合は、本体と `NpmDependencies` のスクリプトだけを `--allow-scripts` で許可する | bool | ❌ |
| Browser | `Edge` の場合、既存 Microsoft Edge を検出してブラウザ関連環境変数を設定 | string | ❌ |

#### 処理フロー

1. `$BinDir\npm.cmd` を特定
2. `packages\npm-packages\<ShortName>` のマニフェストが定義 (本体、版、`NpmDependencies`) と一致し、npm のキャッシュがそろっていることを確認
3. npm のキャッシュを一時ディレクトリへ複製 (npm はオフラインでもキャッシュへ書き込むため)
4. `npm install -g --prefix $BinDir --offline --cache <複製> <package spec>` を実行
5. `$BinDir\node_modules\<NpmPackage>` の版が定義と一致することと、`DetectFiles` のファイルがあることを確認
6. 要求したパッケージのディレクトリ (`node_modules\<パッケージ>`) を所有パスとしてマニフェストへ記録

アンインストールは `npm uninstall -g --prefix $BinDir` で、本体と `NpmDependencies` のパッケージを削除します。
npm を実行できない場合は、パッケージのディレクトリと、そのパッケージを指すコマンド shim を直接削除します。
再インストールは npm が既存のパッケージを置き換えるため、先にファイルを削除しません。

npm のグローバル ツリーでは、最上位のパッケージがそれぞれ独立しています。
依存関係は peer 依存も含めて各パッケージの配下に入れ子で置かれ、パッケージ間では共有されません。
グローバル ツリーにはロックファイルもないため、状態は `$BinDir\node_modules` の実物だけで決まります。

#### npm -g との相互運用

利用者が devbin-win の npm で `npm install -g`、`npm uninstall -g`、`npm update -g` を実行した結果は、Manage-Bin のメニューの表示へ反映されます。
対象は、`packages.psd1` に `NpmInstall` として定義したパッケージだけです。

マニフェストは、devbin が最後に操作した結果です。
`NpmInstall` コンポーネントの状態は、マニフェストではなく `$BinDir\node_modules` の実物からそのつど求めます (`Get-ComponentStatus`)。改訂番号だけは実物から分からないため、マニフェストの記録を使います。
導入、アンインストール、依存元の確認で導入済みかを判定する場合も、同じく実物で判定します (`Test-ComponentInstalled`、`Get-Dependents`)。

| グローバル ツリーの状態 | Manage-Bin の表示 |
|---|---|
| 導入されていない | 未導入 (マニフェストに記録があっても) |
| 定義より古い版が導入されている | 更新可能 |
| 定義と同じ版が導入されていて、定義の改訂番号 (`Revision`) がマニフェストの記録より大きい | 更新可能 |
| 上記以外で、定義と同じか新しい版が導入されている | 導入済み |

Manage-Bin の操作が途中で止まり、マニフェストに「作業中」の印がある場合は、グローバル ツリーの状態によらず `Broken` と表示します。

利用者の `npm -g` の結果によって、マニフェスト、環境変数、PATH、ユーザー データの保存先を変更することはありません。
`npm -g` も環境変数を変更しないため、この表示は `npm -g` の結果と同じ状態を指します。
`bin` に PATH が通っていれば、`npm -g` で導入したコマンドはそのまま使用できます。
Manage-Bin で導入時に設定する環境変数 (Puppeteer の `PUPPETEER_SKIP_DOWNLOAD` など) が必要な場合は、Manage-Bin から再インストールしてください。
`npm -g` で導入したパッケージも Manage-Bin からアンインストールでき、`npm -g` で削除したパッケージは、マニフェストに記録が残っていても Manage-Bin から導入できます。
`packages` のキャッシュは、`Get-Packages.ps1` と、Manage-Bin の導入時における自動取得でのみ更新します。`npm -g` で導入した版はキャッシュへ取り込みません。

#### オフライン対応

`Get-Packages.ps1` は、一時 prefix に対して、ShortName ごとのキャッシュ ディレクトリを指定して `npm install -g` を実行します。
続けて、同じキャッシュだけを使って別の一時 prefix へ `npm install -g --offline` を実行し、オフラインで導入を再現できることを確認します。
検証済みのキャッシュ (パッケージのメタデータと tarball) と `npm-cache-manifest.json` を `packages\npm-packages\<ShortName>\` に保存します。
tarball の整合性は、npm がキャッシュから読み出すときに SHA-512 で検証します。
キャッシュ不足時は `Get-Packages.ps1 -PackageShortNames <ShortName>` の自動実行を試行し、取得後も不足する場合はエラーで停止します。

#### 使用例

```powershell
@{
    Name = "@antfu/ni"
    ShortName = "antfu-ni"
    Version = "30.6.0"
    ArchivePattern = "^antfu-ni-\d+\.\d+\.\d+\.tgz$"
    ExtractStrategy = "NpmInstall"
    NpmPackage = "@antfu/ni"
    NpmDependencies = @("fzf@^0.5.2", "package-manager-detector@^1.6.0", "tinyexec@^1.0.4", "tinyglobby@^0.2.15", "fdir@^6.5.0", "picomatch@^4.0.3")
    DependsOn = @("pnpm")
    DetectFiles = @("ni.cmd", "nr.cmd")
}
```

`Get-Packages.ps1` は一時 prefix に対して、専用のキャッシュ ディレクトリを指定した `npm install -g` を実行し、同じキャッシュからのオフライン導入を確認してからマニフェストを書き込みます。
作業中のキャッシュは `packages\npm-packages\.staging` に作成し、確認が済んでから既存のキャッシュと置き換えるため、未完了のキャッシュは有効と判定されません。
定義と一致する既存キャッシュは `-Force` 指定時のみ再生成します。

#### 適用パッケージ

pnpm, @antfu/ni, Marp CLI, Mermaid CLI, Widdershins, Puppeteer, MiniSearch, @plantuml/core, sharp, minimist

#### 注意事項

PowerShell の `ni` は、標準エイリアス `New-Item` と衝突します。
devbin-win はプロファイルを自動変更しないため、PowerShell で `ni` コマンドを優先したい場合は、セッション内で `Remove-Item Alias:ni -Force` を実行してください。

## 新しい戦略の追加

新しい抽出パターンが必要な場合、次の手順で新しい戦略を追加できます。

### 1. Devbin/Extract に戦略関数を追加

```powershell
# NewStrategy 戦略: 新しい抽出パターン
function Invoke-NewStrategyExtract {
    param(
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$TempDir,
        [hashtable]$Config
    )

    # 処理を実装
    # ...

    return $true
}
```

### 2. Invoke-ExtractStrategy の switch 文に case を追加

```powershell
function Invoke-ExtractStrategy {
    param(
        [hashtable]$PackageConfig,
        [string]$ArchiveFile,
        [string]$BinDir,
        [string]$ScriptDir
    )

    switch ($PackageConfig.ExtractStrategy) {
        # 既存の戦略...

        "NewStrategy" {
            return Invoke-NewStrategyExtract `
                -ArchiveFile $ArchiveFile `
                -BinDir $BinDir `
                -TempDir $tempDir `
                -Config $PackageConfig
        }

        default {
            throw "Unknown extract strategy: $($PackageConfig.ExtractStrategy)"
        }
    }
}
```

### 3. packages.psd1 に定義を追加

```powershell
@{
    Name = "New Tool"
    ShortName = "newtool"
    ArchivePattern = "newtool-.*\.zip$"
    ExtractStrategy = "NewStrategy"
    # 新しい戦略のパラメーター
    CustomParam = "value"
    DownloadUrl = "https://example.com/newtool.zip"
}
```

## 関連ドキュメント

- [packages-psd1-specification.md](./packages-psd1-specification.md) - packages.psd1 の仕様
- [setup-bin-design.md](./setup-bin-design.md) - Setup-Bin.ps1 の設計書
- [Install-Bin.md](./Install-Bin.md) - インストール・アンインストール手順

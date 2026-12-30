# devbin-win

Windows 用開発バイナリの自動配置ツールです。

開発環境のバイナリ配置・更新には `Manage-Bin.cmd`、環境変数の確認・編集には `Manage-Env.cmd` を利用できます。
詳しくは [Development Tools Installation Guide](docs/Install-Bin.md) および [環境変数マネージャー](docs/Manage-Env.md) を参照してください。

## 導入済みの環境の更新

新しい版を展開して `Manage-Bin.cmd` を起動し、Enter で変更を確認して適用してください。完全アンインストールは要りません。
新しい版の一覧から除いた部品の削除と、メニューに表示しない依存部品の更新も、あわせて行います。
導入の記録 (`bin\.devbin-manifest.json`) がない環境だけは、完全アンインストールをしてから導入し直してください。
手順は、[導入済みの環境の更新](docs/Install-Bin.md#導入済みの環境の更新) を参照してください。

## GitHub Actions での利用

このリポジトリは、GitHub Actions の部品 (アクション) としても使えます。Windows のランナーに、指定した道具を `packages.psd1` で決めた版で導入します。

```yaml
- uses: Hondarer/devbin-win@<タグ>
  with:
    tools: nasm pandoc-crossref doxygen
```

| 入力 | 必須 | 説明 |
| --- | --- | --- |
| `tools` | ✅ | 道具の短い名前 (`packages.psd1` の `ShortName`)。空白または改行で区切る |
| `github-token` | ❌ | GitHub の API から配布物を取得するときに使うトークン。省略時は、ジョブのトークン (`github.token`) |

- 必要とする道具は、書かなくても導入します。上の例では、pandoc-crossref が必要とする pandoc も入ります。
- 導入した道具は、後のステップの PATH に加わります。ランナーに同じ名前のコマンドがあっても、devbin-win のものが先に見つかります。
- 1 つでも導入できない道具があれば、ステップが失敗します。
- 同じジョブで 2 回以上使うと、道具が追加されます。

開発者の PC では使えません。`Manage-Bin.cmd` を使ってください。
仕組みは、[Setup-Bin.ps1 設計書](docs/setup-bin-design.md#github-actions-での導入) を参照してください。

## インストールされるパッケージ

### Node.js

from [https://nodejs.org/en](https://nodejs.org/en)

- [https://nodejs.org/en/download/](https://nodejs.org/en/download/)
    - [node-v26.15.1-win-x64.zip](https://nodejs.org/dist/v26.15.1/node-v26.15.1-win-x64.zip)

### Marp CLI

from [marp-team/marp-cli](https://github.com/marp-team/marp-cli)

- [v4.5.1](https://www.npmjs.com/package/@marp-team/marp-cli/v/4.5.1)
    - `@marp-team/marp-cli@4.5.1` を検証済みの依存関係ツリーから `npm install --offline` で配置します。
      依存関係ツリーは `packages/npm-packages/marp-cli/` に lock/manifest 付きで保存し、既存の Microsoft Edge を使用します。

### Mermaid CLI

from [mermaid-js/mermaid-cli](https://github.com/mermaid-js/mermaid-cli)

- [v12.2.0](https://www.npmjs.com/package/@mermaid-js/mermaid-cli/v/12.2.0)
    - `@mermaid-js/mermaid-cli@12.2.0` (`mmdc`) を配置します。
      依存関係ツリーは `packages/npm-packages/mermaid-cli/` に保存し、既存の Microsoft Edge を使用します。

### Widdershins

from [Mermade/widdershins](https://github.com/Mermade/widdershins)

- [v4.0.1](https://www.npmjs.com/package/widdershins/v/4.0.1)

### Puppeteer

from [puppeteer/puppeteer](https://github.com/puppeteer/puppeteer)

- [v25.19.0](https://www.npmjs.com/package/puppeteer/v/25.19.0)
    - Google Chrome はダウンロードしません。Windows では Microsoft Edge を使用します。

### MiniSearch / @plantuml/core / sharp / minimist
 
npm グローバル配置パッケージです。
バージョンは `subscripts/config/packages.psd1` を参照してください。

### textlint

from [textlint/textlint](https://github.com/textlint/textlint)

- [v16.1.4](https://www.npmjs.com/package/textlint/v/16.1.4)
    - `textlint-rule-preset-ja-technical-writing`、`textlint-rule-preset-ja-spacing` を依存パッケージとして同梱します。

### MkDocs / MkDocs Material / Markdown Callouts / MkDocs Awesome Nav

Python の共有環境 (`bin/python3`) に、次のパッケージを指定バージョンで配置します。

- `mkdocs==1.6.1`
- `mkdocs-material==9.8.3`
- `markdown-callouts==0.4.0`
- `mkdocs-awesome-nav==3.3.0`

`pymdown-extensions` と `watchdog` は推移的依存として取得・導入します。
`Get-Packages.ps1` で依存込み wheel を `packages/pip-packages/` に準備し、`Manage-Bin.cmd` からオフラインで導入します。

### MarkItDown

- `markitdown[all]==0.1.10`
    - 全 extras の依存パッケージとともに共有 Python (`bin/python3`) へ配置します。
    - wheel は `Get-Packages.ps1` で `packages/pip-packages/` に準備します。

## npm パッケージのオフライン準備

オンライン環境で Node.js/npm を使用して、npm のキャッシュを準備します。

```powershell
.\subscripts\Get-Packages.ps1
```

`packages/npm-packages/<ShortName>/` に、`npm install -g` で作成した npm のキャッシュ (`cache`) と `npm-cache-manifest.json` が生成されます。
生成後は `packages` フォルダーを含めてリポジトリ全体をオフライン環境へコピーし、`Manage-Bin.cmd` を実行してください。
導入は `bin` を npm のグローバル prefix とした `npm install -g --offline` で行うため、devbin-win の npm で利用者が直接実行する `npm -g` 操作と、Manage-Bin による操作結果は同じ状態になります。
利用者が `npm -g` で追加、削除、更新したパッケージも、次回の Manage-Bin 起動時にメニューの表示へ反映されます (環境変数などは変更されません)。

### pandoc

from [https://github.com/jgm/pandoc](https://github.com/jgm/pandoc)

- [/releases/tag/3.15](https://github.com/jgm/pandoc/releases/tag/3.15)
    - [pandoc-3.15-windows-x86_64.zip](https://github.com/jgm/pandoc/releases/download/3.15/pandoc-3.15-windows-x86_64.zip)

### pandoc-crossref

from [lierdakil/pandoc-crossref](https://github.com/lierdakil/pandoc-crossref)

- [/releases/tag/v0.3.27](https://github.com/lierdakil/pandoc-crossref/releases/tag/v0.3.27)
    - [pandoc-crossref-Windows-X64.7z](https://github.com/lierdakil/pandoc-crossref/releases/download/v0.3.27/pandoc-crossref-Windows-X64.7z)

### doxygen

from [https://doxygen.nl/](https://doxygen.nl/)

- [doxygen-1.17.0.windows.x64.bin.zip](https://github.com/doxygen/doxygen/releases/download/Release_1_17_0/doxygen-1.17.0.windows.x64.bin.zip)

> [!WARNING]
> Doxygen は 1.17.0 に固定しています。最新版へ更新するときも 1.18.0 にしないでください。
>
> Doxygen 1.18.0 には、再帰呼び出しのない C 関数が自身の `References` と `Referenced by` に表示され、コールグラフにも自己ループが描かれる回帰があります ([doxygen/doxygen#12385](https://github.com/doxygen/doxygen/issues/12385))。
> この不具合は [doxygen/doxygen#12304](https://github.com/doxygen/doxygen/pull/12304) で修正済みです。ただし、修正は 1.19.0 開発版の `master` に入っているだけで、リリース版にはまだ含まれていません (Issue には `fixed but not released` ラベルが付いています)。
> 1.19.0 以降がリリースされたら、この制約は解消されます。その時点で最新版へ更新してください。

### doxybook2

from [Antonz0/doxybook2](https://github.com/Antonz0/doxybook2)

- [/releases/tag/v1.6.1](https://github.com/Antonz0/doxybook2/releases/tag/v1.6.1)
    - [doxybook2-windows-win64-v1.6.1.zip](https://github.com/Antonz0/doxybook2/releases/download/v1.6.1/doxybook2-windows-win64-v1.6.1.zip)

### Microsoft Build of OpenJDK

from [Download the Microsoft Build of OpenJDK](https://learn.microsoft.com/en-us/java/openjdk/download)

- [OpenJDK 25.0.5.1 LTS](https://learn.microsoft.com/en-us/java/openjdk/download#openjdk-25)
    - [microsoft-jdk-25.0.5.1-windows-x64.zip](https://aka.ms/download-jdk/microsoft-jdk-25.0.5.1-windows-x64.zip)

### Graphviz

from [Graphviz](https://graphviz.org/)

- [Download](https://graphviz.org/download/)
    - [graphviz-16.1.3 (64-bit) ZIP archive](https://gitlab.com/api/v4/projects/4207231/packages/generic/graphviz-releases/16.1.3/windows_10_cmake_Release_Graphviz-16.1.3-win64.zip)

16.0.0 以降、`diffimg` ユーティリティは含まれません。

### PlantUML

from [plantuml](https://github.com/plantuml/plantuml)

- [/releases/tag/v1.2026.10](https://github.com/plantuml/plantuml/releases/tag/v1.2026.10)
    - [plantuml-1.2026.10.jar](https://github.com/plantuml/plantuml/releases/download/v1.2026.10/plantuml-1.2026.10.jar)

### Python

from [python.org](https://www.python.org/)

- [Python Releases for Windows](https://www.python.org/downloads/windows/)
    - [Python 3.14.11](https://www.python.org/downloads/release/python-31411/)
        - [Windows embeddable package (64-bit)](https://www.python.org/ftp/python/3.14.11/python-3.14.11-embed-amd64.zip)

- [pip 26.3.1](https://pypi.org/project/pip/26.3.1/)
    - [pip-26.3.1.tar.gz](https://files.pythonhosted.org/packages/a0/8b/08f444d34df3d628402a0ab6ba23de930808fe69f56f4a6cd25aecbf7609/pip-26.3.1.tar.gz)

完全オフライン環境での pip インストールに対応しています。
pip のソース tarball は Get-Packages.ps1 の実行により `packages` フォルダーへ保存され、pip wheel ファイルは `packages/pip-packages` に自動ダウンロードされます。
詳細は [offline-pip-design.md](./docs/offline-pip-design.md) を参照してください。

### .NET SDK

from [.NET のダウンロード](https://dotnet.microsoft.com/ja-jp/download/dotnet)

- [.NET 10.0 のダウンロード](https://dotnet.microsoft.com/ja-jp/download/dotnet/10.0)
    - [dotnet-sdk-10.0.405-win-x64.zip](https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.405/dotnet-sdk-10.0.405-win-x64.zip)

### Go

from [All releases - The Go Programming Language](https://go.dev/dl/)

- [go1.27.5](https://go.dev/doc/devel/release#go1.27.0)
    - [go1.27.5.windows-amd64.zip](https://go.dev/dl/go1.27.5.windows-amd64.zip)

ZIP アーカイブを `bin\go` に展開して `go` コマンドと `gofmt` コマンドを提供します。
ユーザー環境変数 `GOTOOLCHAIN=local` を設定するため、`go.mod` が新しい版を要求しても、ツールチェーンを自動でダウンロードしません。
C コンパイラー (gcc) は含まないため、cgo と `go test -race` は使用できません。
外部モジュールを使うプロジェクトをオフラインでビルドする手順は、[Install-Bin.md](./docs/Install-Bin.md) を参照してください。

### PowerShell 7

from [PowerShell 7 installation on Windows](https://learn.microsoft.com/ja-jp/powershell/scripting/install/install-powershell-on-windows)

- [PowerShell 7.6.11 x64 ZIP](https://github.com/PowerShell/PowerShell/releases/download/v7.6.11/PowerShell-7.6.11-win-x64.zip)

ZIP アーカイブを `bin\pwsh` に展開して `pwsh` コマンドを提供します。
Windows PowerShell 5.1 を置き換えずに共存します。
外部の `pwsh` が PATH に存在する場合は、そちらのインストール環境を優先します。

### Git

from [Git](https://git-scm.com/)

- [Install for Windows](https://git-scm.com/install/windows)
    - [Portable 2.56.1.2](https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/PortableGit-2.56.1.2-64-bit.7z.exe)

### Visual Studio Code

from [Visual Studio Code](https://code.visualstudio.com/)

- [Download Visual Studio Code](https://code.visualstudio.com/Download)
    - [x64 archive 1.151.1](https://update.code.visualstudio.com/1.151.1/win32-x64-archive/stable)

### PsTools

from [Microsoft Sysinternals](https://learn.microsoft.com/sysinternals/)

- [PsTools](https://learn.microsoft.com/ja-jp/sysinternals/downloads/pstools)
    - [PSTools.zip](https://download.sysinternals.com/files/PSTools.zip)

`packages` フォルダーには `PSTools-2.56.zip` のように、バージョンを付与して保存します。
インストール時の実バージョンは ZIP 内の `psversion.txt` から読み取り、インストール後に Sysinternals EULA を `-accepteula` で自動受諾します。

### Inkscape

from [Inkscape](https://inkscape.org/)

- [Inkscape 1.4.4 for Windows 64-bit compressed 7z](https://inkscape.org/release/inkscape-1.4.4/windows/64-bit/compressed-7z/dl/)
    - [inkscape-1.4.4_2026-05-05_dcaf3e7-x64_mHK170m.7z](https://inkscape.org/gallery/item/59503/inkscape-1.4.4_2026-05-05_dcaf3e7-x64_mHK170m.7z)

### GNU Make

from [MSYS2 Packages](https://packages.msys2.org/)

make.exe と実行に必要な DLL を MSYS2 MinGW パッケージから取得します。
mingw32-make.exe のファイル名を make.exe に変更して配置します。

- [mingw-w64-x86_64-libwinpthread](https://packages.msys2.org/packages/mingw-w64-x86_64-libwinpthread) (スレッド処理の DLL)
    - [mingw-w64-x86_64-libwinpthread-14.0.0.r777.g38da246f8-2-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libwinpthread-14.0.0.r777.g38da246f8-2-any.pkg.tar.zst)
- [mingw-w64-x86_64-libgcc](https://packages.msys2.org/packages/mingw-w64-x86_64-libgcc) (GCC ランタイム DLL)
    - [mingw-w64-x86_64-libgcc-16.2.0-7-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libgcc-16.2.0-7-any.pkg.tar.zst)
- [mingw-w64-x86_64-libstdc++](https://packages.msys2.org/packages/mingw-w64-x86_64-libstdc++) (GCC ランタイム DLL)
    - [mingw-w64-x86_64-libstdc++-16.2.0-7-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libstdc++-16.2.0-7-any.pkg.tar.zst)
- [mingw-w64-x86_64-libgomp](https://packages.msys2.org/packages/mingw-w64-x86_64-libgomp) (GCC ランタイム DLL)
    - [mingw-w64-x86_64-libgomp-16.2.0-7-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libgomp-16.2.0-7-any.pkg.tar.zst)
- [mingw-w64-x86_64-libatomic](https://packages.msys2.org/packages/mingw-w64-x86_64-libatomic) (GCC ランタイム DLL)
    - [mingw-w64-x86_64-libatomic-16.2.0-7-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libatomic-16.2.0-7-any.pkg.tar.zst)
- [mingw-w64-x86_64-libquadmath](https://packages.msys2.org/packages/mingw-w64-x86_64-libquadmath) (GCC ランタイム DLL)
    - [mingw-w64-x86_64-libquadmath-16.2.0-7-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libquadmath-16.2.0-7-any.pkg.tar.zst)
- [mingw-w64-x86_64-libiconv](https://packages.msys2.org/packages/mingw-w64-x86_64-libiconv) (libiconv DLL)
    - [mingw-w64-x86_64-libiconv-1.19.1-1-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-libiconv-1.19.1-1-any.pkg.tar.zst)
- [mingw-w64-x86_64-gettext-runtime](https://packages.msys2.org/packages/mingw-w64-x86_64-gettext-runtime) (gettext ランタイム DLL)
    - [mingw-w64-x86_64-gettext-runtime-1.0-1-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-gettext-runtime-1.0-1-any.pkg.tar.zst)
- [mingw-w64-x86_64-make](https://packages.msys2.org/packages/mingw-w64-x86_64-make) (make.exe)
    - [mingw-w64-x86_64-make-4.4.1-7-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-make-4.4.1-7-any.pkg.tar.zst)

### iconv

from [MSYS2 Packages](https://packages.msys2.org/)

iconv.exe を MSYS2 MinGW パッケージから取得します。
実行に必要な `libiconv-2.dll` と `libintl-8.dll` は、依存する部品 (`mingw64-libiconv` と `mingw64-gettext-runtime`) として一緒に配置します。

- [mingw-w64-x86_64-iconv](https://packages.msys2.org/packages/mingw-w64-x86_64-iconv) (iconv コマンド)
    - [mingw-w64-x86_64-iconv-1.19.1-1-any.pkg.tar.zst](https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-iconv-1.19.1-1-any.pkg.tar.zst)

### CMake

from [CMake](https://cmake.org/)

配布物の全体を `bin\cmake` に配置し、`bin\cmake\bin` を PATH に加えます。

- [Download](https://cmake.org/download/)
    - Latest Release (4.5.2)
        - Binary distributions
            - Windows x64 ZIP
                - [cmake-4.5.2-windows-x86_64.zip](https://github.com/Kitware/CMake/releases/download/v4.5.2/cmake-4.5.2-windows-x86_64.zip)

### NASM

from [NASM](https://www.nasm.us/)

公式の Windows x64 ZIP から `nasm.exe` と `ndisasm.exe` を `bin` 直下へ配置します。

- [releasebuilds/3.02/win64](https://www.nasm.us/pub/nasm/releasebuilds/3.02/win64/)
    - [nasm-3.02-win64.zip](https://www.nasm.us/pub/nasm/releasebuilds/3.02/win64/nasm-3.02-win64.zip)

### Strawberry Perl

from [StrawberryPerl/Perl-Dist-Strawberry](https://github.com/StrawberryPerl/Perl-Dist-Strawberry)

- [/releases/tag/SP_54232_64bit](https://github.com/StrawberryPerl/Perl-Dist-Strawberry/releases/tag/SP_54232_64bit)
    - [strawberry-perl-5.42.3.2-64bit-portable.zip](https://github.com/StrawberryPerl/Perl-Dist-Strawberry/releases/download/SP_54232_64bit/strawberry-perl-5.42.3.2-64bit-portable.zip)

ポータブル版の ZIP を `bin\strawberry-perl` に展開し、`perl\bin\perl.exe` を `strawberry-perl.exe` に改名します。
`perl\bin` を PATH の後段へ追加します。`perl` で起動するものは変わりません。
gcc などのツール一式 (`c`) と標準以外の CPAN モジュール (`perl\vendor`) は取り出さず、標準モジュールだけの構成にします。
`perl\bin` 内の補助スクリプト (`.bat` / `.cmd` / `.pl` / 拡張子なし) は削除し、実行ファイルと DLL は保持します。

### WinFlexBison

from [lexxmark/winflexbison](https://github.com/lexxmark/winflexbison)

- [/releases/tag/v2.5.26](https://github.com/lexxmark/winflexbison/releases/tag/v2.5.26)
    - [win_flex_bison-2.5.26.zip](https://github.com/lexxmark/winflexbison/releases/download/v2.5.26/win_flex_bison-2.5.26.zip)

ZIP アーカイブを `bin\winflexbison` に展開し、同一ディレクトリへ `flex.exe` と `bison.exe` の別名コピーを配置します。
bison が参照する `data/` は実行ファイルと同じ場所に保持します。

### clang-format

from [LLVM Project](https://github.com/llvm/llvm-project)

- [/releases/tag/llvmorg-23.1.7](https://github.com/llvm/llvm-project/releases/tag/llvmorg-23.1.7)
    - [clang+llvm-23.1.7-x86_64-pc-windows-msvc.tar.xz](https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.7/clang+llvm-23.1.7-x86_64-pc-windows-msvc.tar.xz)

### libclang

from [sighingnow/libclang](https://github.com/sighingnow/libclang)

PyPI の wheel `libclang==18.1.1` を共有 Python (`bin/python3`) へ配置します。
`clang.cindex` と、Windows x64 向けの `libclang.dll` を同梱します。
wheel は `Get-Packages.ps1` で `packages/pip-packages/` に準備します。

- [libclang 18.1.1](https://pypi.org/project/libclang/18.1.1/)
    - [libclang-18.1.1-py2.py3-none-win_amd64.whl](https://files.pythonhosted.org/packages/0b/2d/3f480b1e1d31eb3d6de5e3ef641954e5c67430d5ac93b7fa7e07589576c7/libclang-18.1.1-py2.py3-none-win_amd64.whl)

### NuGet

from [NuGet](https://www.nuget.org/)

- [Available NuGet Distribution Versions](https://www.nuget.org/downloads)
    - [nuget.exe v8.0.1](https://dist.nuget.org/win-x86-commandline/v8.0.1/nuget.exe)

### ripgrep

from [BurntSushi/ripgrep](https://github.com/BurntSushi/ripgrep)

公式の Windows x64 MSVC ZIP から `rg.exe` を `bin` 直下へ配置します。
補完スクリプト、マニュアル、ライセンス文書は ZIP に残し、`bin` へはコピーしません。

- [/releases/tag/16.0.0](https://github.com/BurntSushi/ripgrep/releases/tag/16.0.0)
    - [ripgrep-16.0.0-x86_64-pc-windows-msvc.zip](https://github.com/BurntSushi/ripgrep/releases/download/16.0.0/ripgrep-16.0.0-x86_64-pc-windows-msvc.zip)

### cloc

from [AlDanial/cloc](https://github.com/AlDanial/cloc)

- [/releases/tag/v2.12](https://github.com/AlDanial/cloc/releases/tag/v2.12)
    - [cloc-2.12.exe](https://github.com/AlDanial/cloc/releases/download/v2.12/cloc-2.12.exe)

### nkf

from [nkf-bin](https://github.com/Hondarer/nkf-bin)

- [/releases/tag/v2_1_5](https://github.com/Hondarer/nkf-bin/releases/tag/v2_1_5)
    - [nkf-bin-v2_1_5-windows.zip](https://github.com/Hondarer/nkf-bin/releases/download/v2_1_5/nkf-bin-v2_1_5-windows.zip)

### innoextract

from [innoextract](https://github.com/dscharrer/innoextract)

- [/releases/tag/1.9](https://github.com/dscharrer/innoextract/releases/tag/1.9)
    - [innoextract-1.9-windows.zip](https://github.com/dscharrer/innoextract/releases/download/1.9/innoextract-1.9-windows.zip)

### OpenCppCoverage

from [OpenCppCoverage](https://github.com/OpenCppCoverage/OpenCppCoverage)

- [/releases/tag/release-0.9.9.0](https://github.com/OpenCppCoverage/OpenCppCoverage/releases/tag/release-0.9.9.0)
    - [OpenCppCoverageSetup-x64-0.9.9.0.exe](https://github.com/OpenCppCoverage/OpenCppCoverage/releases/download/release-0.9.9.0/OpenCppCoverageSetup-x64-0.9.9.0.exe)

### ReportGenerator

from [ReportGenerator](https://github.com/danielpalme/ReportGenerator)

- [/releases/tag/v5.6.3](https://github.com/danielpalme/ReportGenerator/releases/tag/v5.6.3)
    - [ReportGenerator_5.6.3.zip](https://github.com/danielpalme/ReportGenerator/releases/download/v5.6.3/ReportGenerator_5.6.3.zip)

### vswhere

from [microsoft/vswhere](https://github.com/microsoft/vswhere)

- [/releases/tag/3.1.7](https://github.com/microsoft/vswhere/releases/tag/3.1.7)
    - [vswhere.exe](https://github.com/microsoft/vswhere/releases/download/3.1.7/vswhere.exe)

### UDEV Gothic HSRF JPDOC EM

from [Hondarer/udev-gothic-rf](https://github.com/Hondarer/udev-gothic-rf)

- [/releases/tag/v2.2.0.2](https://github.com/Hondarer/udev-gothic-rf/releases/tag/v2.2.0.2)
    - [UDEVGothic_HSRF_EM_v2.2.0.2.zip](https://github.com/Hondarer/udev-gothic-rf/releases/download/v2.2.0.2/UDEVGothic_HSRF_EM_v2.2.0.2.zip)

インストール対象フォントは `UDEVGothicHSRFJPDOCEM-{weight}.ttf` です。

### editorconfig-checker

from [editorconfig-checker/editorconfig-checker](https://github.com/editorconfig-checker/editorconfig-checker)

- [/releases/tag/v4.1.0](https://github.com/editorconfig-checker/editorconfig-checker/releases/tag/v4.1.0)
    - [editorconfig-checker-windows-amd64.zip](https://github.com/editorconfig-checker/editorconfig-checker/releases/download/v4.1.0/editorconfig-checker-windows-amd64.zip)

### GitHub CLI

from [cli/cli](https://github.com/cli/cli)

- [/releases/tag/v2.108.0](https://github.com/cli/cli/releases/tag/v2.108.0)
    - [gh_2.108.0_windows_amd64.zip](https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_windows_amd64.zip)

### GitHub Copilot CLI

from [github/copilot-cli](https://github.com/github/copilot-cli)

- [/releases/tag/v1.0.129](https://github.com/github/copilot-cli/releases/tag/v1.0.129)
    - [copilot-win32-x64.zip](https://github.com/github/copilot-cli/releases/download/v1.0.129/copilot-win32-x64.zip)

Windows 版は PowerShell 6 以降が必要です。
devbin-win では PowerShell 7 を依存コンポーネントとして導入します。
Copilot CLI は既定値では選択されていないため、コンポーネント マネージャーで選択して導入してください。
利用には GitHub Copilot の契約と初回認証 (`copilot login`) が必要です。
導入後は Copilot CLI 自身が `bin\copilot.exe` を更新するため、上記の版は初回導入と明示的な再インストールで使用する版です。

### Antigravity CLI

from [google-antigravity/antigravity-cli](https://github.com/google-antigravity/antigravity-cli)

- [/releases/tag/1.6.4](https://github.com/google-antigravity/antigravity-cli/releases/tag/1.6.4)
    - [agy_cli_windows_x64.zip](https://github.com/google-antigravity/antigravity-cli/releases/download/1.6.4/agy_cli_windows_x64.zip)

devbin-win は公式インストーラーを使わずに `bin\agy.exe` へ直接配置するため、`agy install` によるユーザー PATH とシェル設定の変更は行いません。
Antigravity CLI は既定値では選択されていないため、コンポーネント マネージャーで選択して導入してください。
利用には Google アカウントでのサインイン、または環境変数 `GEMINI_API_KEY` が必要です。
導入後は Antigravity CLI 自身が更新するため、上記の版は初回導入と明示的な再インストールで使用する版です。

### Claude Code CLI

from [anthropics/claude-code](https://github.com/anthropics/claude-code)

- [Set up Claude Code](https://code.claude.com/docs/en/setup)
    - [claude.exe (2.1.353, win32-x64)](https://downloads.claude.ai/claude-code-releases/2.1.353/win32-x64/claude.exe)

devbin-win は公式インストーラーと同じく、取得した `claude.exe` で `claude install` を実行し、公式の既定の導入先 (HOME 配下の `.local\bin` と `.local\share\claude`) へ導入します。
`bin` には配置しません。設定は、導入前に環境変数 `CLAUDE_CONFIG_DIR` を設定して devbin-win の `data\.claude` に保存します。
Claude Code CLI は既定値では選択されていないため、コンポーネント マネージャーで選択して導入してください。
利用には Claude の契約 (Pro / Max / Team / Enterprise) または Claude Console のアカウントが必要です。
導入後は Claude Code 自身が更新するため、上記の版は初回導入と明示的な再インストールで使用する版です。

### Kiro CLI

from [Kiro CLI](https://kiro.dev/docs/cli/)

- [install.ps1](https://cli.kiro.dev/install.ps1)
    - [kiro-cli-x86_64-pc-windows-msvc.msi (3.13.0)](https://prod.download.cli.kiro.dev/stable/3.13.0/kiro-cli-x86_64-pc-windows-msvc.msi)

Windows 向けには MSI のみが配布されています。
`kiro-cli update` による自己更新は、新しい版の MSI を既定の導入先 `%LOCALAPPDATA%\Kiro-Cli` へインストールします。
そのため devbin-win も、公式インストーラー (`install.ps1`) と同じく `msiexec /i` で MSI をユーザー単位にインストールし、`bin` には配置しません (管理者権限は不要)。
製品登録 (「インストールされているアプリ」の Kiro CLI) と、ユーザー PATH への `%LOCALAPPDATA%\Kiro-Cli\` の追加は MSI が行います。
アンインストールと再インストールでは、devbin-win が `msiexec /x` で製品を削除します。Kiro CLI が実行時に作成するデータ (`data.sqlite3` など) は、公式のアンインストールと同じく `%LOCALAPPDATA%\Kiro-Cli` に残ります。
公式インストーラーで導入済みの場合など、devbin-win の登録が無い場合は、コンポーネント マネージャーで `External` と表示します。
完全アンインストールは Kiro CLI を残します。devbin-win の配下には Kiro CLI の永続ファイルが無いためです。
`kiro-cli.exe` は Visual C++ ランタイムを必要としますが、MSI と `install.ps1` のどちらも Visual C++ ランタイムを導入しません。そのため Kiro CLI は Visual C++ Runtime に依存し、PATH 上の `bin` に置いた DLL を読み込みます。
Kiro CLI は既定値では選択されていないため、コンポーネント マネージャーで選択して導入してください。
利用には `kiro-cli login` によるサインインが必要です。
導入後は Kiro CLI 自身が更新するため、上記の版は初回導入と明示的な再インストールで使用する版です。

### Visual C++ Runtime

from [Microsoft Visual C++ 再頒布可能パッケージ](https://learn.microsoft.com/ja-jp/cpp/windows/latest-supported-vc-redist)

- [vc_redist.x64.exe (最新版)](https://aka.ms/vc14/vc_redist.x64.exe)
    - [VC_redist.x64.exe (14.52.37029)](https://download.visualstudio.microsoft.com/download/pr/78d061c5-9ef3-42ab-98ed-3309d1095dc4/9C02C9ED120F671B900E6B9471D890E3B2414117A7E53F4AE2E855466FA2B7C9/VC_redist.x64.exe)

`VC_redist.x64.exe` はシステムへ導入するインストーラーのため、devbin-win は実行しません。
インストーラーに添付された `vc_runtimeMinimum_x64.msi` を取り出して `msiexec /a` で展開し、`msvcp140.dll` や `vcruntime140.dll` などの DLL だけを `bin` へ配置します。
`bin` 直下の実行ファイルは同じフォルダーの DLL を、`bin` 以外にある実行ファイル (例: `%LOCALAPPDATA%\Kiro-Cli\kiro-cli.exe`) は PATH 上の `bin` の DLL を読み込みます。
システムに Visual C++ 再頒布可能パッケージが導入済み (System32 に DLL がある) の場合は、コンポーネント マネージャーで `External` と表示し、依存するコンポーネントはシステムの DLL を使用します。
システムに Visual C++ ランタイムが無い PC では、導入後に起動した他のプログラム (例: Microsoft Edge) も PATH 上の `bin` の DLL を読み込むことがあります。DLL が使用中で削除できない場合は、OS を再起動してから改めて完全アンインストールを実行してください。

### GitLab CLI

from [gitlab-org/cli](https://gitlab.com/gitlab-org/cli)

- [/releases/v1.140.0](https://gitlab.com/gitlab-org/cli/-/releases/v1.140.0)
    - [glab_1.140.0_windows_amd64.zip](https://gitlab.com/gitlab-org/cli/-/releases/v1.140.0/downloads/glab_1.140.0_windows_amd64.zip)

### Visual Studio Build Tools (VS 2022 C++ toolset 14.44 & Windows SDK v26100)

MSVC は Visual Studio 2022 の toolset 14.44 を維持します。Windows SDK は系列 26100 のまま、Get-Packages 時のマニフェスト再取得で最新のサービス ビルドを取り込みます。

toolset 14.44 を使い続けるのは、公表されているサポート期限が、新しい 14.52 より長いためです (2026 年 12 月時点)。
14.44 は [Visual Studio 2022 の期限](https://learn.microsoft.com/en-us/lifecycle/products/visual-studio-2022)に従い、2032 年 1 月までサポートされます。2027 年 1 月からは延長サポートに移ります。
14.52 は Visual Studio 2026 の toolset で、公表されている期限は [LTSC 18.11 の 2028 年 11 月](https://learn.microsoft.com/en-us/visualstudio/releases/2026/servicing-vs)です。

Visual Studio Build Tools は既定値では選択されていないため、コンポーネント マネージャーで選択して導入してください。

## TODO

- VS Code などのスタート メニュー用ショートカットの作成
- HTTP_PROXY の設定

ユーザー設定・キャッシュ・操作ログの保存先と完全削除オプションは、[ユーザー設定・データの保存先](docs/user-storage.md) を参照してください。
環境変数の確認・編集手順は、[環境変数マネージャー](docs/Manage-Env.md) を参照してください。

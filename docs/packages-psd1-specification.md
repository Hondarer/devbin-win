# packages.psd1 仕様書

## 概要

`packages.psd1` は、devbin-win で管理されるすべてのパッケージ情報を一元管理する PowerShell データ ファイルです。
パッケージの定義情報を宣言的に記述することで、コードを変更せずに新しいパッケージを追加できます。

このファイルは定義駆動アーキテクチャの中核を担い、`Setup-Bin.ps1` および `Get-Packages.ps1` によって読み込まれます。

## ファイルの場所

```text
subscripts/config/packages.psd1
```

## 基本構造

packages.psd1 は PowerShell データファイル (.psd1) 形式で記述されます。

```powershell
@{
    Packages = @(
        @{
            Name = "パッケージ名"
            ShortName = "短縮名"
            ArchivePattern = "アーカイブファイル名のパターン (正規表現)"
            ExtractStrategy = "抽出戦略名"
            DownloadUrl = "ダウンロード URL"
            # その他、戦略固有のパラメーター
        },
        @{
            # 次のパッケージ定義...
        }
    )
}
```

## 共通プロパティ

すべてのパッケージ定義で必須となる共通プロパティです。

| プロパティ | 説明 | 型 | 必須 |
|-----------|------|-----|------|
| Name | パッケージの表示名 | string | ✅ |
| ShortName | パッケージの短縮名 (識別子) | string | ✅ |
| Version | パッケージのバージョン番号。マニフェストに記録され、`Manage-Bin.cmd` ではこの値とマニフェスト記録値を比較して `Updateable` 判定に使用する (`SelfUpdating = $true` の場合は比較しない)。バージョン管理の対象外の場合は `""` を指定する | string | ✅ |
| Revision | 改訂番号 (0 以上の整数)。`Version` が同じまま、devbin-win が一緒に置くファイルや定義だけを変えた時に 1 増やす。省略時は `0`。詳細は [Revision](#revision) を参照 | int | ❌ |
| DownloadVersion | ダウンロード保存名を固定するためのバージョン。配布ファイル名にバージョンが含まれない場合に、`DownloadFileName` と組み合わせて使用する | string | ❌ |
| VersionSource | インストール時/更新判定時にアーカイブ内容から実バージョンを読み取る定義 | hashtable | ❌ |
| ArchivePattern | アーカイブファイルのパターン (正規表現) | string | ✅ |
| ExtractStrategy | 抽出戦略名 | string | ✅ |
| DownloadUrl | パッケージのダウンロード URL | string | ✅ |
| Sha256 | `DownloadUrl` の配布物の SHA-256 (64 桁の 16 進数)。`DownloadUrl` があり、`Sha256Exempt` がない場合は必須 | string | 条件付き |
| Sha256Exempt | 配布物の SHA-256 を照合しない理由。`Sha256` とは同時に指定できない | string | ❌ |
| DownloadFileName | packages フォルダーへ保存するファイル名を明示指定する。未指定時は URL から算出後、必要に応じて Version を付与して正規化する | string | ❌ |
| DownloadHeaders | ダウンロード時に `Invoke-WebRequest` へ渡す HTTP ヘッダー。配布元が `User-Agent` や `Referer` を要求する場合に指定する | hashtable | ❌ |

## コンポーネント管理プロパティ

コンポーネント マネージャー (`Manage-Bin.cmd`) が使用するプロパティです。`PathDirs` / `RemovePathDirs` / `PathPosition` / `SkipIfCommand` は PATH の再構成に使用されます。

| プロパティ | 説明 | 型 | 省略時の動作 |
|-----------|------|-----|------------|
| DependsOn | 依存パッケージの ShortName 配列 | string[] | `@()` (依存なし) |
| PathDirs | PATH に追加するディレクトリ ($InstallDir からの相対パス) | string[] | `@()` (PATH 変更なし) |
| RemovePathDirs | PATH に追加せず、既存のユーザー PATH に残っている場合に取り除くディレクトリ ($InstallDir からの相対パス) | string[] | `@()` (取り除くものなし) |
| PathPosition | `PathDirs` を既存 PATH の前後どちらに配置するか。`Prepend` または `Append` | string | `"Prepend"` |
| EnvVars | 設定する環境変数のハッシュテーブル | hashtable | `@{}` (環境変数変更なし) |
| EnvVarIsLiteral | リテラル値として扱う環境変数名の配列 | string[] | `@()` (全てパスとして結合) |
| DetectFiles | インストール状態を検出するファイル ($InstallDir からの相対パス) | string[] | `@()` (ファイル検出なし) |
| PostInstallScripts | インストール完了後に実行する後処理スクリプト定義の配列 | hashtable[] | `@()` (後処理なし) |
| PostUninstallScripts | アンインストール完了後に実行する後処理スクリプト定義の配列 | hashtable[] | `@()` (後処理なし) |
| SkipIfCommand | このコマンドが PATH にある場合は PathDirs の追加をスキップ | string | なし (常に追加) |
| DisableIfCommand | このコマンドが devbin-win 外部の PATH に見つかった場合、メニューでのインストール操作を無効化する。インストール済みであればアンインストールは可能 | string | なし (常に有効) |
| DisableIfFont | このフォント名を持つ登録が HKCU/HKLM にあり、かつ HKCU の value data が devbin-win 配下を指していない場合、メニューでのインストール操作を無効化する。UI 表示は `External` に統一 | string | なし (常に有効) |
| DisableIfSystemFiles | 指定したファイルがすべてシステム ディレクトリ (System32) にある場合、`External` としてメニューでのインストール操作を無効化する | string[] | なし (常に有効) |
| MenuGroup | メニューの体系名。定義順で体系が変わる位置に選択できない区切りを表示 | string | なし (区切りなし) |
| Hidden | `$true` なら CLI メニューに表示しない | bool | `$false` (表示) |
| DefaultChecked | 初回導入時に、メニューで最初からチェック状態にするか | bool | `$false` (チェックしない) |
| SelfUpdating | `$true` なら、導入後にツール自身が実行ファイルを更新するものとして扱い、`Updateable` 判定を行わない。メニューの版は実行ファイルから読み取る | bool | `$false` (更新判定あり) |
| VersionArgs | メニューの版表示で、実行ファイルに版情報が無い場合に版を出力させる引数。`SelfUpdating = $true` の導入済みの実行ファイルと、`DisableIfCommand` で検出した外部の実行ファイルに使用する | string[] | `@()` (実行しない) |
| VersionOutputPattern | 版情報またはコマンド出力から版を抜き出す正規表現。キャプチャ グループがある場合は、値のあるグループを `.` で連結する | string | `\d+(?:\.\d+)+` |
| CleanupPatterns | ツールが実行時に生成し、マニフェストに記録されないファイルのパターン ($InstallDir からの相対パス)。アンインストール時と再インストール時に削除する | string[] | `@()` (追加削除なし) |
| InstallRoot | `"Home"` または `"LocalAppData"` なら、公式インストーラーの導入先 (HOME 配下または %LOCALAPPDATA% 配下) へ導入するパッケージとして扱い、`PathDirs`、`DetectFiles`、`CleanupPatterns` をその基準ディレクトリからの相対パスで解決する | string | なし ($InstallDir 基準) |
| MsiUpgradeCode | `MsiInstall` 戦略で、アンインストール対象の製品を特定する MSI の UpgradeCode | string | なし |
| MsiProductName | `MsiInstall` 戦略で、アンインストール対象として照合する MSI の製品名 | string | なし |
| InstallArguments | `NativeInstaller` 戦略で実行ファイルに渡す引数。`<Version>` は `Version` に置き換える | string[] | なし |

### DependsOn

依存するパッケージの ShortName を配列で指定します。
コンポーネント マネージャーが依存関係を自動解決し、依存先を先にインストールします。

```powershell
DependsOn = @("jdk")                  # JDK が必要
DependsOn = @("innoextract")          # innoextract が必要
DependsOn = @("mingw64-libwinpthread", "mingw64-libgcc", "mingw64-libstdcxx", "mingw64-libgomp", "mingw64-libatomic", "mingw64-libquadmath", "mingw64-libiconv", "mingw64-gettext-runtime")
```

依存先がメニューで `External` (`DisableIfCommand`、`DisableIfFont`、`DisableIfSystemFiles` で devbin-win 外部に導入済みと判定) の場合は、依存を満たしているものとして扱い、依存先を選択していなくても依存元を導入できます。依存先は新たに導入しません。
完全オフラインモードで資材が無い `Unavailable` の依存先は、依存を満たしているとはみなしません。導入済みの依存元を今のまま残すことはできます。

### PathDirs

インストール後にユーザー PATH へ追加するディレクトリを `$InstallDir` からの相対パスで指定します。

```powershell
PathDirs = @("jdk-25\bin")            # bin/jdk-25/bin を PATH に追加
PathDirs = @("git", "git\bin", "git\cmd")  # 複数ディレクトリを追加
PathDirs = @()                        # PATH 変更なし (bin/ ルートは共通で追加される)
```

`PathDirs` の並び順は宣言順のまま保持され、パッケージ一覧の順序と組み合わせて PATH 再構成時の優先順位になります。

### RemovePathDirs

ユーザー PATH に含めないと決めたディレクトリを、`$InstallDir` からの相対パスで指定します。
過去の設定や手動の追加で残っている場合に、PATH の再構成で取り除きます。

```powershell
PathDirs = @("git", "git\bin", "git\cmd")
RemovePathDirs = @("git\usr\bin")     # GNU の tar などが Windows 標準より先に呼ばれるのを防ぐ
```

- 再構成は、どのパッケージをインストール、再インストール、アンインストールしたときにも行われます。対象のパッケージが導入済みかどうかや、ディレクトリの有無は問いません。
- `MsiInstall` 戦略のパッケージには適用しません。`InstallRoot` を指定したパッケージでは、`PathDirs` と同じ基準ディレクトリと条件を使います。
- `PathDirs` と同じディレクトリは指定しないでください。

### PathPosition

`PathDirs` を既存 PATH の前段に配置するか後段に配置するかを指定します。
低優先度で公開したいランタイム同梱ディレクトリに使用します。

```powershell
PathDirs = @("inkscape\bin")
PathPosition = "Append"              # 既存 PATH の後段に配置
```

- `Prepend` (既定値): devbin-win 管理の高優先度 PATH ブロックへ追加
- `Append`: 既存 PATH の後段へ追加 (Inkscape 同梱の `python.exe` が優先実行される事態を回避したい場合などに使用)

### EnvVars と EnvVarIsLiteral

設定する環境変数を `名前 = 値` のハッシュテーブルで指定します。値の意味は次のとおりです。

- 空文字列 `""`: `$InstallDir` そのものを値として使用
- それ以外: `$InstallDir\<値>` に展開
- `EnvVarIsLiteral` に名前を列挙した変数: パス結合せずリテラル値として使用

```powershell
# .NET SDK の例
EnvVars = @{
    "DOTNET_HOME" = "dotnet10sdk"          # $InstallDir\dotnet10sdk
    "DOTNET_CLI_TELEMETRY_OPTOUT" = "1"    # リテラル "1"
}
EnvVarIsLiteral = @("DOTNET_CLI_TELEMETRY_OPTOUT")

# PlantUML の例
EnvVars = @{ "PLANTUML_HOME" = "" }        # $InstallDir そのもの
```

### DetectFiles

インストール済みかどうかをファイルシステムで確認するためのファイルパスを指定します (マニフェストが存在しない場合のフォールバックや、レガシーインストール検出に使用)。
配置の場所を変える時は、`DetectFiles` も変えてください。導入済みの環境で `Updateable` と判定し、古い場所のファイルを削除してから入れ直します。

```powershell
DetectFiles = @("jdk-25\bin\java.exe")
DetectFiles = @("plantuml.jar", "plantuml.cmd")
```

### Hidden

`$true` に設定すると CLI メニューに表示されず、他のコンポーネントの依存関係として自動的にインストールおよびアンインストールされます。
GNU Make が依存する MinGW ランタイム DLL パッケージ (`mingw64-libgcc` など) に使用します。
導入済みの部品が必要とするものは、依存元の更新を選ばない場合も、適用の時に定義の版へ更新します。

```powershell
Hidden = $true   # メニュー非表示・自動管理
```

### DefaultChecked

導入済みのコンポーネントが 1 件も無い初回導入時に、メニューで最初からチェック状態にするかどうかを指定します。
既に何かを導入済みの環境では、この値ではなく各コンポーネントの導入状態に従って選択が決まるため、影響しません。

```powershell
DefaultChecked = $true    # 初回導入時に選択済みで表示する
```

### SelfUpdating と CleanupPatterns

導入後にツール自身が実行ファイルを入れ替えて更新する (自己更新する) パッケージに使用します。
自己更新後は、マニフェストに記録した版と実際の版が一致しなくなります。
このため `SelfUpdating = $true` を指定すると、定義の `Version` がマニフェストの記録値より新しくても `Updateable` と判定しません。
これにより、定義の版を上げたときに、自己更新で新しくなった実行ファイルを古い版で上書きする事態を防ぎます。

この場合の `Version` は、初回導入と明示的な再インストールで packages フォルダーから導入する版を示します。
packages フォルダーの版で入れ直したい場合は、メニューで再インストールを選択してください。

メニューの版の列には、マニフェストの記録値ではなく、メニューを開いた時点の実際の版を表示します。
読み取り方は [VersionArgs と VersionOutputPattern](#versionargs-と-versionoutputpattern) を参照してください。
読み取れなかった場合はマニフェストの記録値を表示します。

`CleanupPatterns` には、ツールが実行時に生成するファイルをパターンで指定します。
これらのファイルはマニフェストのファイル一覧に含まれないため、指定しないとアンインストール後に残ります。
ワイルドカードはファイル名の部分にだけ使用できます。
他のコンポーネントがマニフェストに記録しているファイルは削除しません。
実行中のプロセスが使用しているファイルがあれば、ほかのファイルと同じく、適用を始めずに対象を表示します。

```powershell
# GitHub Copilot CLI の例: 自己更新時に旧版を copilot.exe.old-<数値>-<数値> へ退避する
SelfUpdating = $true
VersionArgs = @("--version")
CleanupPatterns = @("copilot.exe.old-*")
```

### InstallRoot

公式インストーラーが決める導入先へ導入するパッケージに `InstallRoot` を指定します。
ツール自身が公式の導入先へ自己更新する場合に、devbin-win の導入先と食い違わないようにするための指定です。

| 値 | 基準ディレクトリ | 用途 |
|----|------------------|------|
| `"Home"` | HOME (ユーザー環境変数 `HOME` の値。未設定の場合は devbin-win が HOME として設定する `data`) | Claude Code CLI |
| `"LocalAppData"` | `%LOCALAPPDATA%` | Kiro CLI (MSI の既定の導入先 `%LOCALAPPDATA%\Kiro-Cli`) |

`PathDirs`、`DetectFiles`、`CleanupPatterns` は基準ディレクトリからの相対パスで解決し、bin には何も配置しません。
公式の導入先は他のツールやツール自身のデータと共有するため、次のように扱います。

- 削除: `DetectFiles` と `CleanupPatterns` に一致するファイルだけを削除し、ディレクトリ単位の削除は行いません。`MsiInstall` 戦略では、先に `msiexec /x` で製品を削除します。
- 状態: devbin-win の登録 (マニフェスト) が無い実体は、公式インストーラーなど devbin-win 外部で導入されたものとして `External` と表示し、導入を無効化します。`Legacy` は devbin-win の `bin` の中にだけ適用します。
- PATH: devbin-win が導入したとき、または実体が無くなったときだけ管理対象にします。公式インストーラーで導入済み (実体あり、devbin-win 未登録) の場合は、利用者の PATH を変更しません。`MsiInstall` 戦略では MSI が PATH を追加・削除するため、devbin-win は PATH を変更しません。
- `DisableIfCommand`: `PathDirs` が指す公式の導入先のコマンドは、devbin-win の登録がある場合に限り、devbin-win 自身のものとして扱います。

```powershell
# Claude Code CLI の例: claude install で HOME\.local\bin と HOME\.local\share\claude へ導入する
ExtractStrategy = "NativeInstaller"
InstallArguments = @("install", "<Version>")
InstallRoot = "Home"
PathDirs = @(".local\bin")
DetectFiles = @(".local\bin\claude.exe")
CleanupPatterns = @(".local\share\claude\versions\*")
```

### VersionArgs と VersionOutputPattern

メニューの版の列で、実行ファイルから実際の版を読み取るために使用します。
対象は、`SelfUpdating = $true` で導入済みの実行ファイルと、devbin-win 外部で検出したファイルです。
外部のファイルは、`DisableIfCommand` では PATH 上のコマンド、`DisableIfFont` ではレジストリに登録されたフォント ファイルです。

最初に実行ファイルの版情報 (ProductVersion / FileVersion) を読み取ります。
版情報が無い場合だけ、`VersionArgs` を付けて実行ファイルを起動し、標準出力と標準エラー出力から版を抜き出します。
起動が必要な項目はまとめて起動して並列に待ち、全体で 3 秒を過ぎたものは強制終了して版不明とします。
`VersionArgs` には、更新の確認やネットワーク接続を伴わず、すぐに終わる引数を指定してください。
起動に時間のかかるツール (Inkscape の `--version` は約 9 秒) は、版情報で読み取れるため `VersionArgs` を指定しません。

フォント ファイル (.ttf / .otf / .ttc) は起動せず、name テーブルの版の文字列 (nameID 5) を読み取ります。
エクスプローラーのプロパティに表示される「バージョン」と同じ値です。

`VersionOutputPattern` は、版情報、コマンド出力、フォントの版の文字列に適用します。
コンパイラーの版など、別の版が出力に含まれるツールで、対象の版だけを抜き出すために指定します。

```powershell
# FFmpeg の例: 先頭行の "ffmpeg version 9.1-essentials_build-..." から 9.1 を抜き出す
VersionArgs = @("-version")
VersionOutputPattern = 'ffmpeg version (\d+(?:\.\d+)+|\d{4}-\d{2}-\d{2})'

# Git の例: 版情報の "2.56.0.windows.3" を "2.56.0.3" として表示する
VersionOutputPattern = '(\d+(?:\.\d+)+)(?:\.windows\.(\d+))?'
```

### DisableIfFont

フォント系パッケージにおいて、同名フォントが既に登録済みの場合にメニューからの新規インストールを無効化する目的で使用します。

- `HKCU` の value name を照合し、value data が `$InstallDir` 配下なら devbin 自身の登録として扱う
- `HKCU` に一致があっても value data が `$InstallDir` 配下以外なら `External`
- `HKLM` に一致がある場合も `External`
- UI 表示は原因を分けず `External` に統一する

```powershell
DisableIfFont = "UDEV Gothic HSRFJPDOCEM"
```

### DisableIfSystemFiles

DLL などのランタイムを bin へ配置するパッケージで、同じファイルがシステム全体に導入済みの場合に、メニューからの新規インストールを無効化する目的で使用します。

- 指定したファイル名がすべて `[Environment]::SystemDirectory` (通常は `C:\Windows\System32`) にある場合に `External` とする
- 1 つでも欠けていれば有効のままとし、bin への配置を選べる
- メニューの版の表示には、先頭のファイルの版情報を使用する
- devbin-win に導入済みであれば、`External` でもアンインストールは可能 (`DisableIfCommand` と同じ)

```powershell
DisableIfSystemFiles = @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")
```

### 共通プロパティの詳細

#### Name

パッケージの表示名です。ログやメッセージに使用されます。

例: `"Node.js"`, `"Microsoft JDK"`, `"PlantUML"`

#### ShortName

パッケージの短縮名で、内部的な識別子として使用されます。小文字の英数字とハイフンで構成することを推奨します。

例: `"nodejs"`, `"jdk"`, `"plantuml"`

#### ArchivePattern

packages フォルダー内の旧バージョンのアーカイブを見つけるための正規表現パターンです。バージョン番号を含む柔軟なマッチングが可能です。
`Get-Packages.ps1` の旧ファイル削除に使用します。
インストール時は、`DownloadUrl` が定義されていれば、`packages.psd1` の版で保存したファイル名と完全に一致するファイルだけを使用し、`ArchivePattern` では探しません。
`DownloadUrl` が無い場合だけ、`ArchivePattern` に一致するファイルを使用します。

例:
- `"node-v.*-win-x64\.zip$"` - Node.js の ZIP ファイル
- `"microsoft-jdk-.*-windows-x64\.zip$"` - Microsoft JDK の ZIP ファイル
- `"plantuml-.*\.jar$"` - PlantUML の JAR ファイル

#### ExtractStrategy

使用する抽出戦略の名前です。利用可能な戦略については [extract-strategies-specification.md](./extract-strategies-specification.md) を参照してください。

主な戦略:
- `Standard` - 標準的な ZIP 展開
- `Subdirectory` - 特定のサブディレクトリのみ抽出
- `SubdirectoryToTarget` - サブディレクトリをターゲットディレクトリに抽出
- `VersionNormalized` - バージョン番号を正規化
- `TargetDirectory` - 指定ディレクトリに展開
- `JarWithWrapper` - JAR + cmd ラッパー生成
- `SingleExecutable` - 単一実行ファイルをコピー
- `NativeInstaller` - 実行ファイル自身の導入コマンドで公式の手順どおりに導入
- `MsiExtract` - MSI を msiexec /a で展開 (インストールなし) し、必要なファイルだけを bin へ配置
- `MsiInstall` - MSI を msiexec /i で通常どおりインストール (製品登録と PATH の追加は MSI が行う)
- `BurnMsiExtract` - WiX Burn 形式のインストーラーに添付された MSI を取り出し、msiexec /a で展開 (インストールなし) して必要なファイルだけを bin へ配置
- `SelfExtractingArchive` - 自己解凍実行ファイルを実行
- `InnoSetup` - innoextract で Inno Setup インストーラを解凍
- `VSBuildTools` - Visual Studio Build Tools のセットアップ
- `PipInstall` - python -m pip install でパッケージをインストール
- `NpmInstall` - 保存した npm キャッシュから bin へ npm install -g --offline

#### DownloadUrl

パッケージをダウンロードする URL です。Get-Packages.ps1 がこの URL を使用してパッケージをダウンロードします。

SourceForge の URL は自動的に実際のダウンロード URL に変換されます。

取得に失敗した場合は、5 秒おきに、合わせて 3 回まで試します。取得したファイルの SHA-256 が `Sha256` と一致しない場合も、失敗に数えます。
`https://github.com/<所有者>/<名前>/releases/download/<タグ>/<ファイル>` の形の URL では、3 回とも失敗すると、[GitHub の API](https://docs.github.com/en/rest/releases/assets) から同じファイルを 1 回だけ取得します。
環境変数 `DEVBIN_GITHUB_TOKEN` があれば、トークンとして `api.github.com` への要求だけに付けます。なければ、トークンなしで要求します。
すべて失敗した場合だけ、取得の失敗とします。

`DownloadHeaders` を指定すると、`Get-Packages.ps1` はそのハッシュテーブルを `Invoke-WebRequest -Headers` に渡します。
通常は指定不要ですが、配布元がブラウザー相当の `User-Agent` や元ページの `Referer` を要求する場合に使用します。

```powershell
DownloadHeaders = @{
    "User-Agent" = "Mozilla/5.0"
    "Referer" = "https://example.com/download-page/"
}
```

`DownloadFileName` を省略した場合、`Get-Packages.ps1` は URL から保存ファイル名を決定します。
`Version` が空ではない場合、保存ファイル名に同一バージョンが含まれていなければ、拡張子の直前に `-<Version>` を付与して packages フォルダー内の保存名を正規化します。
バージョン比較では、ピリオド (`.`)、アンダースコア (`_`)、ハイフン (`-`) の区切り文字の差異を同一と判定します (例: `2.1.5` と `2_1_5`)。
更新の判定では、区切りごとに数字の大小で比べます。数字の後に英字が続く区切りは、数字が同じなら、英字のある版を新しいとします (例: `0.3.25a` < `0.3.27` < `0.3.27a`)。

`ArchivePattern` は、配布元の元ファイル名ではなく、packages フォルダーへ保存される最終ファイル名に一致するように定義してください。
現行版だけに固定せず、旧バージョンの保存名にも一致させてください。`Get-Packages.ps1` は同一パターンの旧ファイルを削除します。
`Install-Component` は、`ArchivePattern` に一致しても版の異なるアーカイブ、および版を含まない URL 由来の元ファイル名は使用しません。
このようなファイルしか無い場合は、オンラインでは定義の版を取得してから導入し、オフラインでは資材の不足として扱います。
`packages.psd1` の版を上げた後、`Get-Packages.ps1` の実行前にインストールしても、旧版の実体を導入しないようにするためです。

#### Sha256 と Sha256Exempt

`Sha256` は、`DownloadUrl` の配布物の SHA-256 です。大文字と小文字は区別しません。
配布元で中身が変わったファイルや、途中で壊れたファイルを導入しないために照合します。

```powershell
DownloadUrl = "https://www.nasm.us/pub/nasm/releasebuilds/3.02/win64/nasm-3.02-win64.zip"
Sha256 = "161d0bfaff53c2f9e9f3e69fd0672323ebabafd1268976a5cec11be92a19aee7"
```

取得元の URL に版がなく、中身が予告なく変わる配布物は、値を決められません。`Sha256` の代わりに、`Sha256Exempt` に照合しない理由を書きます。

```powershell
Sha256Exempt = "取得元の URL に版がなく、中身が予告なく変わるため"
```

次の定義は、一覧を読み込むときにエラーにします。1 つでもあれば、導入も取得も始めません。

- `DownloadUrl` があり、`Sha256` も `Sha256Exempt` もない
- `Sha256` と `Sha256Exempt` の両方がある
- `Sha256` が 64 桁の 16 進数ではない
- `Sha256Exempt` の理由が空である

照合する時点と、一致しない場合の動作は次のとおりです。画面での導入、`Get-Packages.ps1`、GitHub Actions での導入に共通です。

| 時点 | 一致しない場合 |
|------|--------------|
| 取得した直後 | 保存せず、取得の失敗に数える |
| 取得の前に、同じ名前のファイルがあった | 「SHA-256 が一致しないため、取得し直します」と表示し、取得する。取得できなくても、手元のファイルは消さない |
| 展開の直前 | 展開せず、導入の失敗とする |
| `packages\OFFLINE` がある環境で導入する | 取得せず、配布物の不足として扱う |

一致しない場合は、定義の値と実際の値の両方を表示します。照合を省くオプションはありません。
Visual Studio Build Tools は、Microsoft の一覧にある値と照合します。npm と pip の部品には `DownloadUrl` がないため、対象外です。

#### Revision

`Version` が同じまま、devbin-win が一緒に置くファイルや、配置の定義だけを変えた時に増やす改訂番号です。
0 以上の整数で指定します。それ以外の値は、定義の読み込みでエラーになります。

```powershell
ShortName = "git"
Version = "2.56.1.2"
Revision = 1        # 版は同じで、一緒に置くファイルや定義だけを変えたときに 1 増やす。版を上げたら消す
```

導入した部品の改訂番号は、マニフェストの `revision` に記録します。
`Updateable` の判定では、最初に版を比べ、版が同じ場合だけ改訂番号を比べます。

| 部品の版 | 改訂番号 | 判定 |
|----------|----------|------|
| 定義のほうが新しい | 比べない | 更新あり (`Updateable`) |
| 同じ | 定義のほうが大きい | 更新あり (`Updateable`) |
| 同じ | 同じか、定義のほうが小さい | 更新なし |
| 定義のほうが古い、または比べられない | 比べない | 更新なし |

- 定義に `Revision` がない場合と、マニフェストに `revision` がない場合は、`0` とみなします。
- `Hidden` の部品にも、同じ判定を使います。`NpmInstall` の部品では、版を npm のグローバル ツリーの実物と、改訂番号をマニフェストの記録と比べます。
- `SelfUpdating = $true` の部品は、更新の判定をしないため、`Revision` を増やしても `Updateable` になりません。

次の場合に、`Revision` を 1 増やします。`Revision` がなければ、`Revision = 1` を加えます。

- `PostExtract.CopyFiles` で一緒に置くファイル (Git の `Add-MinGW-Path.cmd` など) を変えた
- Visual Studio Build Tools の環境設定スクリプトのひな形 (`config\templates\vsbt-env.*.template`) を変えた
- `ExtractPath`、`FilePattern`、`PostSetupScript` のスクリプトなど、導入の結果が変わる定義や処理を変えた

`DependsOn` に `Hidden` の依存先を加えただけの場合は、増やす必要はありません。足りない依存先は、依存元を入れ直さなくても、次の適用で導入されます。

`Version` を上げた時は、`Revision` を消します。版が新しければ、改訂番号によらず `Updateable` になります。

改訂番号だけが増えた場合も、版が上がった場合と同じく、部品のファイルを削除してから入れ直します。
部品のフォルダーの中を利用者が変えた内容は失われます。たとえば Git では、`git\etc` の中を変えた内容が消えます。`git config --global` の設定は残ります。

`tests\ComponentRevisions.psd1` は、一緒に置くファイルを持つ部品と Visual Studio Build Tools について、版、改訂番号、ファイルの内容のハッシュ値を記録した一覧です。
`tests\Catalog.Tests.ps1` がいまの内容と比べ、内容だけが変わっていれば、`Revision` を増やすよう示して失敗します。
版か改訂番号を変えた時は、一覧の該当する部品を、テストが示す内容に置き換えてください。
ほかの定義や `PostSetupScript` のスクリプトの変更は、このテストの対象に含まれません。

#### DownloadVersion と VersionSource

配布元の ZIP ファイル名にバージョンが含まれないものの、オフライン インストール用にはバージョン付きファイル名で保存したい場合は、`DownloadVersion` と `DownloadFileName` を組み合わせて指定します。

`VersionSource` を指定すると、インストール時のマニフェスト記録および `Manage-Bin.cmd` の更新判定において、`Version` の固定値ではなく取得済みアーカイブから読み取った値を使用できます。
現在サポートしている `Type` は `ZipEntry` です。

```powershell
@{
    Name = "PsTools"
    ShortName = "pstools"
    Version = ""
    DownloadVersion = "2.56"
    DownloadFileName = "PSTools-2.56.zip"
    ArchivePattern = "^PSTools-.*\.zip$"
    VersionSource = @{
        Type = "ZipEntry"
        Path = "psversion.txt"
        Pattern = "\d+(?:\.\d+)+"
    }
}
```

`ZipEntry` は、`ArchivePattern` に一致する ZIP アーカイブの中から `Path` のエントリを読み取り、`Pattern` に最初に一致した文字列をバージョンとして使用します。
使用するのは、定義の版と一致する ZIP だけです。該当する ZIP が `packages` に存在しない場合は、`Version`、`DownloadVersion` の順に、空でない値を使用します。

## 戦略別の定義例

各抽出戦略で必要となるプロパティは異なります。
代表的な戦略の定義例は、次のとおりです。

### Standard 戦略

ZIP を展開し、すべてのファイルを bin ディレクトリに配置します。

```powershell
@{
    Name = "Node.js"
    ShortName = "nodejs"
    ArchivePattern = "node-v.*-win-x64\.zip$"
    ExtractStrategy = "Standard"
    DownloadUrl = "https://nodejs.org/dist/v26.15.1/node-v26.15.1-win-x64.zip"
}
```

**追加パラメーター**: なし

### Subdirectory 戦略

アーカイブを展開後、指定されたサブディレクトリの内容のみを bin ディレクトリに配置します。ZIP に加え、MSYS2 パッケージ形式 (.pkg.tar.zst) や tar.xz 形式にも対応しています。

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

MSYS2 MinGW パッケージの例 (RenameFiles 使用):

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

MSYS2 のパッケージは、本体の `repo.msys2.org` から取得します。要求のたびに別のサーバーへ振り分ける配布元は、一部のサーバーが取得を拒むことがあるため、使いません。

MSYS2 パッケージは展開するとルート フォルダーが 1 つだけ含まれる構造になります。
mingw パッケージは `mingw64/`、msys パッケージは `usr/` がルートです。
`Get-ExtractedSourcePath` がこれらを自動認識するため、`ExtractPath` にはルート フォルダーを含めず配下のパスを指定してください。

**追加パラメーター**:
- `ExtractPath` (必須): 抽出するサブディレクトリのパス
- `FilePattern` (オプション): 抽出するファイル名のパターン (正規表現)
- `RenameFiles` (オプション): コピー時にファイル名を変更するハッシュテーブル (キー: 元のファイル名、値: 変更後のファイル名)

### SubdirectoryToTarget 戦略

ZIP を展開後、指定されたサブディレクトリの内容を指定のターゲットディレクトリに配置します。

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

**追加パラメーター**:
- `ExtractPath` (必須): 抽出するサブディレクトリのパス
- `TargetDirectory` (必須): 配置先のディレクトリ名 (bin からの相対パス)

### VersionNormalized 戦略

ZIP を展開後、バージョン番号を含むディレクトリ名を正規化します。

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

**追加パラメーター**:
- `VersionPattern` (必須): バージョン番号を抽出する正規表現
- `TargetDirectory` (必須): ターゲットディレクトリ名 (プレースホルダー `{0}` にバージョンが埋め込まれる)

### TargetDirectory 戦略

ZIP を展開後、指定されたディレクトリ名で配置します。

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

**追加パラメーター**:
- `TargetDirectory` (必須): ターゲットディレクトリ名
- `ArchiveIncludePaths` (オプション): ZIP から取り出すパスの配列。配布物のうち、一部のファイルだけを使う場合に指定します。省略時はすべてを展開します。詳細は [TargetDirectory 戦略](./extract-strategies-specification.md#targetdirectory-戦略) を参照してください
- `FilePattern` (オプション): 配置するファイル名の正規表現。省略時はすべてのファイル
- `Flatten` (オプション): サブディレクトリのファイルも、ターゲットディレクトリの直下へ配置 (ブール値)。`FilePattern` も `Flatten` も指定しない場合は、配布物にある空のフォルダーも作ります
- `UseLongPathSupport` (オプション): 長いパス対応を有効化 (ブール値)
- `PostSetupScript` (オプション): 後処理スクリプトのファイル名 (subscripts/config/templates 内)。利用者のファイルがあり得るため、不要なファイルはスクリプトで消さず、`FilePattern` で除いてください。0 以外の終了コードは、コンポーネントの導入の失敗として扱います。コンポーネントを使えなくなる失敗では 0 以外を返し、使用に影響しない失敗は警告だけにします
- `PostExtract` (オプション): 後処理の定義

### PostInstallScripts / PostUninstallScripts

コンポーネント マネージャーの install / uninstall 完了後に追加で実行するスクリプトを定義します。

```powershell
@{
    Name = "Git"
    ShortName = "git"
    PostInstallScripts = @(
        @{
            Path = "Update-GitBash-Profile.ps1"
            Arguments = @("-Install", "-Force", "-InstallDir", "<InstallDir>")
        }
    )
    PostUninstallScripts = @(
        @{
            Path = "Update-GitBash-Profile.ps1"
            Arguments = @("-Uninstall")
        }
    )
}
```

- `Path` (必須): `subscripts/` からの相対パス
- `Arguments` (オプション): 引数配列。`<InstallDir>` は実際のインストール先に置換される
- スクリプトの実行に失敗した場合は警告を出力し、本体のインストールまたはアンインストール処理は継続

### JarWithWrapper 戦略

JAR ファイルをコピーし、実行用の cmd ラッパースクリプトを生成します。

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

**追加パラメーター**:
- `JarName` (必須): JAR ファイル名
- `WrapperName` (必須): ラッパースクリプト名
- `WrapperContent` (必須): ラッパースクリプトの内容

### SingleExecutable 戦略

実行ファイルを直接 bin ディレクトリにコピーします。

```powershell
@{
    Name = "NuGet"
    ShortName = "nuget"
    ArchivePattern = "nuget-.*\.exe$"
    ExtractStrategy = "SingleExecutable"
    TargetName = "nuget.exe"
    DownloadUrl = "https://dist.nuget.org/win-x86-commandline/v8.0.1/nuget.exe"
}
```

**追加パラメーター**:
- `TargetName` (オプション): コピー先のファイル名

NuGet、cloc、vswhere のように、配布物が単体の `.exe` で完結するツールに適しています。

`DownloadFileName` は、保存ファイル名を明示的に固定したい場合に指定します。
たとえば VS Code の公式固定版 URL は末尾が `stable` となるため、`DownloadFileName = "VSCode-win32-x64-1.151.1.zip"` のように指定します。
未指定の場合であっても `Version` が定義されていれば、保存ファイル名は自動的にバージョン付きのファイル名へ正規化されます (区切り文字の差異は同一バージョンとして判定)。

### MsiExtract 戦略

MSI を `msiexec /a` (管理者展開) でインストールせずに一時フォルダーへ展開し、`FilePattern` に一致するファイルだけを bin へ配置します。
製品登録、ユーザー PATH、レジストリは変更しません。
現在この戦略を使うパッケージはありません。導入後に MSI で自己更新するツールには、導入先が食い違わないよう `MsiInstall` 戦略を使います。

```powershell
@{
    Name = "Example Tool"
    ShortName = "example"
    ArchivePattern = "^example-\d+(\.\d+)+-x64\.msi$"
    ExtractStrategy = "MsiExtract"
    ExtractPath = "LocalApp\Example"
    FilePattern = "^example\.exe$"
}
```

**追加パラメーター**:
- `ExtractPath` (オプション): 展開イメージの根からの相対パス。MSI のディレクトリ定義が `LocalAppDataFolder` 配下なら `LocalApp\...`、`ProgramFilesFolder` 配下なら `ProgramFiles\...` のように、展開イメージ上では標準フォルダーが短い名前になります。未指定なら展開イメージ全体が対象です
- `FilePattern` (オプション): 配置するファイル名の正規表現。展開イメージには MSI 自身の複製も含まれるため、指定を推奨します

`ExtractPath` 以下の相対パスを保ったまま bin へ配置します。一致するファイルが無い場合は失敗します。

### MsiInstall 戦略

公式インストーラーと同じく、MSI を `msiexec /i <msi> /quiet /norestart` で通常どおりインストールします。bin には何も配置しません。
導入先、製品登録、ユーザー PATH の追加は MSI の定義に従います。`InstallRoot` と組み合わせ、`PathDirs` と `DetectFiles` を MSI の導入先に合わせます。
アンインストールと再インストールでは、`MsiUpgradeCode` に関連付けられた製品のうち、製品名が `MsiProductName` と一致するものを `msiexec /x` で削除します。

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
    DownloadUrl = "https://prod.download.cli.kiro.dev/stable/3.13.0/kiro-cli-x86_64-pc-windows-msvc.msi"
}
```

**追加パラメーター**:
- `MsiUpgradeCode` (必須): MSI の Property テーブルの UpgradeCode。版をまたいで同じ値で、導入済みの製品を特定します
- `MsiProductName` (必須): MSI の ProductName。UpgradeCode が他の製品と重複している場合に、別の製品を削除しないよう照合します

終了コード 0、3010 (再起動が必要)、1641 (再起動を開始) を成功とします。削除時は 1605 (製品が既に無い) も成功とします。
MSI が PATH を追加・削除するため、devbin-win はこのパッケージの PATH を変更しません。MSI が書いた文字列を書き換えると、MSI の更新やアンインストールが自身のエントリを見つけられず、重複や削除漏れが起きるためです。

### BurnMsiExtract 戦略

WiX Burn 形式のインストーラーを実行せず、添付された MSI を取り出して `msiexec /a` で展開し、`FilePattern` に一致するファイルだけを bin へ配置します。
システム ディレクトリ、レジストリ、製品登録は変更しません。

```powershell
@{
    Name = "Visual C++ Runtime"
    ShortName = "vc-runtime"
    ArchivePattern = "^VC_redist\.x64-\d+(\.\d+)+\.exe$"
    ExtractStrategy = "BurnMsiExtract"
    BurnPackages = @("vcRuntimeMinimum_x64")
    ExtractPath = "System64"
    FilePattern = "\.dll$"
    DownloadFileName = "VC_redist.x64-14.52.37029.exe"
    DisableIfSystemFiles = @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")
}
```

**追加パラメーター**:
- `BurnPackages` (必須): 取り出す MSI のパッケージ ID の配列。インストーラー内の定義ファイル (BurnManifest) の `MsiPackage` の `Id` を指定します
- `ExtractPath` (オプション): 各 MSI の展開イメージの根からの相対パス。`System64Folder` 配下のファイルは `System64` に展開されます
- `FilePattern` (オプション): 配置するファイル名の正規表現

処理の詳細は [extract-strategies-specification.md](./extract-strategies-specification.md) を参照してください。

### SelfExtractingArchive 戦略

自己解凍実行ファイルを実行して展開します。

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

**追加パラメーター**:
- `TargetDirectory` (必須): 展開先ディレクトリ名
- `ExtractArgs` (必須): 実行時の引数
- `PostExtract` (オプション): 後処理の定義

### InnoSetup 戦略

innoextract を使用して Inno Setup インストーラを解凍します。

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

**追加パラメーター**:
- `ExtractPath` (必須): 解凍後に抽出するサブディレクトリのパス
- `TargetDirectory` (必須): 配置先のディレクトリ名 (bin からの相対パス)

配布物にある空のフォルダーも作ります。詳細は [展開戦略仕様書](./extract-strategies-specification.md#空のフォルダーの扱い) を参照してください。

**依存関係**: innoextract パッケージが先にインストールされている必要があります。

### VSBuildTools 戦略

Setup-VSBT.ps1 を呼び出して Visual Studio Build Tools をセットアップします。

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

**追加パラメーター**:
- `DisplayName` (必須): 表示名
- `ExtractedName` (必須): 展開先ディレクトリ名
- `VSBTConfig` (必須): VSBT の設定
  - `MSVCVersion`: MSVC バージョン (空文字列の場合は最新)
  - `SDKVersion`: Windows SDK バージョン (空文字列の場合は最新)
  - `Target`: ターゲットアーキテクチャ (カンマ区切りで複数指定可)
  - `HostArch`: ホストアーキテクチャ

### PipInstall 戦略

`python -m pip install` を実行して Python パッケージをインストールします。
アーカイブ ファイルは不要であり、`DownloadUrl` も省略します。
インストール処理は `packages/pip-packages/` の wheel を使用し、PyPI へ直接フォールバックしません。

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
    PathDirs = @()
    EnvVars = @{}
    DetectFiles = @("python3\Scripts\yamllint.exe")
    DefaultChecked = $true
}
```

**追加パラメーター**:
- `PipPackage` (必須): pip パッケージ名。`markitdown[all]` のような extras 指定も取得・導入時に保持し、wheel の照合には extras を除いた本体名を使う
- `PipDependencies` (任意): オフライン用に一緒に取得・確認する pip 依存パッケージ名
- `Version` (共通プロパティ): 指定時は `pip install <PipPackage>==<Version>` として渡す

`ArchivePattern = "^$"` は、アーカイブ検索をスキップするための規約です。
`DownloadUrl` は省略します。
`Get-Packages.ps1` は `PipPackage` と `PipDependencies` の wheel を `packages/pip-packages/` に保存します。
インストール時に不足している場合は `Get-Packages.ps1` による取得を試行し、取得後も不足する場合はエラーで停止します。

### NpmInstall 戦略

devbin-win のインストール先を npm のグローバル prefix として、保存した npm キャッシュから `npm install -g --offline` を実行します。
アンインストールは `npm uninstall -g` で行い、依存関係の管理は npm に任せます。
利用者が `npm -g` で追加、削除、更新したパッケージも、Manage-Bin の起動時にメニューの表示へ反映されます (環境変数などは変更されません)。

```powershell
@{
    Name = "pnpm"
    ShortName = "pnpm"
    Version = "12.30.1"
    ArchivePattern = "^pnpm-\d+\.\d+\.\d+\.tgz$"
    ExtractStrategy = "NpmInstall"
    NpmPackage = "pnpm"
    DependsOn = @("nodejs")
    PathDirs = @()
    EnvVars = @{}
    DetectFiles = @("pnpm.cmd", "pnpx.cmd")
    DefaultChecked = $true
}
```

**追加パラメーター**:
- `NpmPackage` (必須): npm パッケージ名
- `Version` (共通プロパティ): 指定時は `npm install <NpmPackage>@<Version>` として渡す
- `NpmDependencies` (任意): 本体と一緒に `npm install -g` で明示的に導入し、アンインストール時に一緒に削除する npm package spec
- `NpmIgnoreScripts` (任意): `$false` の場合のみ npm lifecycle scripts を許可する。未指定時は `$true` で、`--ignore-scripts` を指定する。`$false` の場合は、本体と `NpmDependencies` のパッケージを `--allow-scripts` で許可する。許可リストにない間接依存のスクリプトは、npm が警告を出して実行する (`strict-allow-scripts` が有効な環境では導入が失敗する)。pnpm 12 のように、導入時スクリプトでネイティブの実行ファイルを配置するパッケージに指定する
- `Browser` (任意): `Edge` を指定すると、導入時に既存 Microsoft Edge を検出してブラウザ関連環境変数を設定する

`ArchivePattern` はカタログの必須項目のため記載しますが、`NpmInstall` では使用しません。

`Get-Packages.ps1` は各 `NpmInstall` のキャッシュを次の形式で保存します。

```text
packages/npm-packages/<ShortName>/
  npm-cache-manifest.json
  cache/_cacache/...
```

`cache` は、一時 prefix への `npm install -g` で npm 自身が作成したキャッシュ (パッケージのメタデータと tarball) です。
保存前に、このキャッシュだけで `npm install -g --offline` を再現できることを確認します。
`npm-cache-manifest.json` には、本体の版、要求した package spec、導入された各パッケージの版、作成時の npm と Node.js の版が記録されます。
導入時は、マニフェストが定義 (本体、版、`NpmDependencies`) と一致することを確認してから `npm install -g --offline` を実行します。
一致しない場合やキャッシュが不足する場合は `Get-Packages.ps1` の自動実行を試行し、取得後も不足する場合はエラーで停止します。
tarball の整合性は、npm がキャッシュから読み出すときに SHA-512 で検証します。
PowerShell の `ni` は標準エイリアス `New-Item` と衝突するため、必要な場合はセッション内で `Remove-Item Alias:ni -Force` を実行してください。

## 新規パッケージの追加手順

### ケース1: 既存の戦略で対応できる場合

packages.psd1 の `Packages` 配列に新しいパッケージ定義を追加するだけで完了します。

```powershell
@{
    Packages = @(
        # 既存のパッケージ定義...

        # 新規パッケージを追加
        @{
            Name = "New Tool"
            ShortName = "newtool"
            ArchivePattern = "newtool-.*-win-x64\.zip$"
            ExtractStrategy = "Standard"
            DownloadUrl = "https://example.com/newtool.zip"
            Sha256 = "<配布物の SHA-256>"
            # コンポーネント管理プロパティ
            DependsOn = @()
            PathDirs = @()
            EnvVars = @{}
            DetectFiles = @("newtool.exe")
        }
    )
}
```

コードの変更は不要です。

### ケース2: 新しい戦略が必要な場合

1. Devbin/Extract に新しい戦略関数を追加
2. Invoke-ExtractStrategy の switch 文に case を追加
3. packages.psd1 に定義を追加

詳細は [extract-strategies-specification.md](./extract-strategies-specification.md) を参照してください。

## パッケージを更新する手順

配布物の版を更新するときは、次の順に行います。

1. `packages.psd1` の `Version`、`DownloadUrl` などを新しい版に変えます。
2. 次のコマンドで、`Sha256` を書き換えます。複数の部品は、`ShortName` をカンマで区切ります。

   ```powershell
   .\subscripts\Update-PackageSha256.ps1 -PackageShortNames nasm
   ```

3. `packages.psd1` の差分を確かめます。

`Update-PackageSha256.ps1` は、`DownloadUrl` から配布物を一時フォルダーへ取得し、計算した SHA-256 を `packages.psd1` に書きます。
`Sha256` の行がなければ、`DownloadUrl` の次に加えます。ほかの行、BOM、改行コードは変えません。新しい部品を加えたときも、同じコマンドで値を書けます。

GitHub のリリースに SHA-256 (`digest`) があれば、計算した値と比べます。異なる場合と、GitHub の API から値を確かめられない場合はエラーにし、定義を変えません。
書いた後は、値と、配布元の値と比べた結果を表示します。

```text
nasm: 161d0bfaff53c2f9e9f3e69fd0672323ebabafd1268976a5cec11be92a19aee7 を書き込みました (配布元の値: なし。取得したファイルから計算)
```

「配布元の値: なし」は、取得したファイルが配布元のものと同じかどうかを確かめていないことを示します。配布元のサイトに SHA-256 が掲載されている場合は、見比べてください。

## パッケージを一覧から除く場合

`packages.psd1` から定義を除くと、その部品は廃止した部品になります。
導入済みの環境で新しい版を適用すると、導入の記録を使って削除します。`Hidden` の部品に限らず、メニューに表示する部品も対象です。
`ShortName` を変えた場合も、古い名前の部品は廃止した部品になります。
何を置き換えたかを、定義に書く必要はありません。

次の部品を除く時は、注意が必要です。

- `PostUninstallScripts` を持つ部品: 定義がなくなるため、後処理のスクリプトを実行できません。スクリプトが行う後始末 (Windows Terminal のプロファイルの削除など) が必要な場合は、別の方法を用意してください。フォントの登録は、スクリプトではなく削除の処理が解除するため、廃止した部品でも残りません。
- `bin` の外へ導入する部品 (`InstallRoot` を指定した部品): ファイルの一覧を記録していないため、登録だけを解除します。本体は残ります。

削除の規則は、[Setup-Bin.ps1 設計書](./setup-bin-design.md#廃止した部品) を参照してください。

## 組で更新するパッケージ

次のパッケージは、片方だけを更新すると動作しない、または警告が出ることがあります。版を変える時は、組み合わせを確かめて同時に更新してください。

- Pandoc と pandoc-crossref: pandoc-crossref は、特定の版の Pandoc に合わせてビルドされています。[pandoc-crossref のリリース](https://github.com/lierdakil/pandoc-crossref/releases)に記載された `built with Pandoc` の版と、Pandoc の版を一致させます。例: pandoc-crossref 0.3.27 は Pandoc 3.15 でビルドされています。
- Puppeteer と Mermaid CLI: Mermaid CLI は、対応する Puppeteer の範囲を `peerDependencies` で指定しています。`npm view @mermaid-js/mermaid-cli@<版> peerDependencies` で確かめます。例: Mermaid CLI 12.2.0 は Puppeteer `^25.0.0` に対応します。

コンテナーのように Chrome を同梱する環境では、Puppeteer が対応する Chrome の版も合わせます。devbin-win は導入済みの Microsoft Edge を使用するため、Chrome の版は管理しません。

## パッケージ定義の順序

`packages.psd1` 内におけるパッケージ定義の順序は、コンポーネント マネージャーの表示順と PATH の並び順を決定します。

導入順は `DependsOn` から自動解決されるため、定義の順序には依存しません。
ただし可読性のため、依存先パッケージを先に記述することを推奨します。

例: OpenCppCoverage は innoextract に依存するため、innoextract を先に定義します。

```powershell
@{
    Packages = @(
        # 先に定義
        @{
            Name = "innoextract"
            ShortName = "innoextract"
            DependsOn = @()
            # ...
        },

        # 後に定義 (innoextract に依存)
        @{
            Name = "OpenCppCoverage"
            ShortName = "opencppcoverage"
            ExtractStrategy = "InnoSetup"
            DependsOn = @("innoextract")
            # ...
        }
    )
}
```

例: GNU Make は MinGW ランタイム DLL に依存するため、libwinpthread、libgcc などの GCC ランタイム、libiconv、gettext-runtime を先に定義します (例では GCC ランタイムの一部を省略)。iconv は libiconv と gettext-runtime の DLL を使うため、その後に定義します。

```powershell
@{
    Packages = @(
        @{ Name = "mingw-w64-x86_64-libwinpthread"; ShortName = "mingw64-libwinpthread"; DependsOn = @(); Hidden = $true; ... },
        @{ Name = "mingw-w64-x86_64-libgcc"; ShortName = "mingw64-libgcc"; DependsOn = @("mingw64-libwinpthread"); Hidden = $true; ... },
        @{ Name = "mingw-w64-x86_64-libiconv"; ShortName = "mingw64-libiconv"; DependsOn = @(); Hidden = $true; ... },
        @{ Name = "mingw-w64-x86_64-gettext-runtime"; ShortName = "mingw64-gettext-runtime"; DependsOn = @(); Hidden = $true; ... },
        @{ Name = "iconv"; ShortName = "iconv"; DependsOn = @("mingw64-libiconv", "mingw64-gettext-runtime"); ... },
        @{ Name = "GNU Make"; ShortName = "make"; DependsOn = @("mingw64-libwinpthread", "mingw64-libgcc", "mingw64-libiconv", "mingw64-gettext-runtime"); ... }
    )
}
```

## 関連ドキュメント

- [extract-strategies-specification.md](./extract-strategies-specification.md) - 抽出戦略の仕様
- [setup-bin-design.md](./setup-bin-design.md) - Setup-Bin.ps1 の設計書
- [Install-Bin.md](./Install-Bin.md) - インストール・アンインストール手順

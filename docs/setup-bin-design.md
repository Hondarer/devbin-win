# Setup-Bin.ps1 設計書

## 概要

本文書では、subscripts/Setup-Bin.ps1 の定義駆動アーキテクチャについて説明します。

パッケージの特徴を定義データとして表現し、汎用的な処理エンジンで扱うアプローチを採用しています。
これにより、新規パッケージの追加が定義ファイルへの記述のみで完結し、保守性と拡張性が大幅に向上しています。

## アーキテクチャ概要

### ディレクトリ構造

```text
subscripts/
+- Setup-Bin.ps1          (メインスクリプト)
+- Get-Packages.ps1       (パッケージ取得)
+- Install-CiTools.ps1    (GitHub Actions での導入。ルートの action.yml から呼び出す)
+- Update-PackageSha256.ps1 (packages.psd1 の Sha256 の書き換え)
+- Devbin/                (内部モジュール)
|  +- Devbin.psm1         (統合読み込みと公開関数の宣言)
|  +- Context/            (実行コンテキスト: 絶対パスの集約)
|  +- Platform/           (OS 操作: PATH、環境変数、一時領域、アンインストール)
|  +- Extract/            (抽出戦略の実装とディスパッチ)
|  +- Catalog/            (設定読み込み、パッケージ検索、版・保存名、依存関係)
|  +- State/              (マニフェスト入出力、状態判定、ファイル一覧、途中で止まった部品の記録)
|  +- Packages/           (ダウンロードと取得処理)
|  +- Install/            (導入・削除の実行と変更計画)
|  +- Menu/               (CLI 対話型メニュー)
+- config/
   +- packages.psd1       (パッケージ定義)
   +- templates/
      +- python-setup.ps1 (Python 用セットアップスクリプト)
      +- vscode-setup.ps1 (VS Code 用セットアップスクリプト)
```

### 定義駆動アーキテクチャ

```plantuml
@startuml 定義駆動アーキテクチャ
caption 定義駆動アーキテクチャ
package "定義層" {
  [packages.psd1] as config
}

package "処理層" {
  [Setup-Bin.ps1] as main
  [Devbin/Extract] as strategies
  [Devbin/Platform] as platform
  [Devbin/Catalog] as catalog
  [Devbin/State] as state
  [Devbin/Install] as plan
  [Devbin/Menu] as menu
}

package "実行結果" {
  [bin ディレクトリ] as bin
  [.devbin-manifest.json] as mfile
}

config --> catalog : 読み込みと整合性検査
catalog --> main : パッケージ定義
main --> menu : 対話型メニュー起動
menu --> plan : 計画の作成と適用
plan --> catalog : 依存解決、保存名と版の判定
plan --> strategies : 戦略実行 (個別)
plan --> state : 状態管理
strategies --> platform : OS 操作の呼び出し
strategies --> bin : ファイル展開
state --> mfile : 読み書き
@enduml
```

## パッケージ定義ファイル (packages.psd1)

パッケージ定義ファイルの詳細については、[packages-psd1-specification.md](./packages-psd1-specification.md) を参照してください。

### 概要

すべてのパッケージ情報を PowerShell データファイル (.psd1) 形式で一元管理します。
パッケージの定義情報を宣言的に記述することで、コードを変更せずに新しいパッケージを追加できます。

## 抽出戦略 (Extract Strategy)

抽出戦略の詳細については、[extract-strategies-specification.md](./extract-strategies-specification.md) を参照してください。

### 概要

Devbin/Extract に実装された抽出パターンです。
戦略のディスパッチは `Invoke-ExtractStrategy` が担当します。
各戦略は特定の展開方法を表します。

### 戦略一覧

| 戦略名 | 説明 | 対象パッケージ |
|--------|------|---------------|
| Standard | ZIP を展開し、すべてを bin に配置 | Node.js, Pandoc, Doxygen |
| Subdirectory | 特定のサブディレクトリのみ抽出 | nkf, GNU Make, NASM, innoextract, clang-format, ripgrep, gh, copilot, agy, glab |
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
| InnoSetup | innoextract で Inno Setup インストーラーを展開 | OpenCppCoverage |
| VSBuildTools | Visual Studio Build Tools のセットアップ | VSBT |

## パッケージ定義の読み込み (Devbin/Catalog)

### 概要

`packages.psd1` の読み込み、パッケージの検索、版と保存アーカイブ名の判定、依存関係の解決を集約しています。

### 主要関数

- `Import-DevbinDataFile`: `.psd1` をハッシュテーブルとして読み込みます。`Import-PowerShellDataFile` は Windows PowerShell 5.1 に存在しないため、同等の仕組みである AST の `SafeGetValue()` を使用します。ファイル内のコードは実行されません。
- `Import-PackageCatalog`: 定義を読み込み、整合性検査の結果 (`Success` / `Packages` / `Errors`) とあわせて返します。
- `Test-PackageCatalog`: 必須プロパティ、`ShortName` の重複、未定義の依存先、循環依存、`Sha256` と `Sha256Exempt` の誤りを変更開始前に検出します。
- `Resolve-DependencyOrder`: 導入順を解決します。循環依存と未定義の依存先は順序ではなく失敗として返します。
- `Get-UninstallOrder`: 削除順 (依存元から依存先) を求めます。
- `Get-PackageDownloadFileName`: 保存アーカイブ名を決定します。版表記の判定は区切り文字と大文字小文字の違いを吸収するため、取得側と導入側で同一の名前になります。
- `Get-PipWheelPackageNames` / `Test-PipWheelPackages`: pip パッケージ名の正規化 (PEP 503) と wheel の検証を行います。Python 初期設定用のコアパッケージ (`pip==26.3.1`、`certifi==2026.10.23`、`setuptools`、`wheel`、`packaging`、`pytest`) は `-IncludeCorePackages` で指定し、取得・検証・インストールで同一の一覧を使用します。
- `Get-PythonDirectory`: Python の配置先をパッケージ定義の `TargetDirectory` から取得します。

## 実行コンテキスト (Devbin/Context)

`New-DevbinContext` がリポジトリ、設定、packages、導入先、一時領域の絶対パスを集約して返します。
各処理はこのコンテキストを受け取るため、カレントディレクトリに依存しません。

## OS 操作モジュール (Devbin/Platform)

### 概要

PATH、環境変数、ファイル、一時領域、アンインストールなど、OS を操作する処理を集約しています。
責務ごとのファイルに分け、`Devbin.psm1` から読み込みます。

| ファイル | 担当 |
|----------|------|
| CommandLookup.ps1 | 外部コマンドの存在確認 |
| ExternalCommand.ps1 | 外部コマンドの実行と終了コードの取得 |
| TempDirectory.ps1 | 実行単位で独立した一時領域の作成と削除 |
| FileSystem.ps1 | 長いパス対応のファイル操作、ディレクトリツリー削除 |
| EnvironmentVariable.ps1 | 環境変数の同期 |
| UserPath.ps1 | ユーザー PATH の追加、削除、再構成 |
| VSCodeData.ps1 | VS Code のポータブルデータ保存先の設定と解除 |
| Vswhere.ps1 | vswhere インスタンスの登録と削除 |
| ProductRoot.ps1 | 対象ルートの決定と、削除対象として妥当な配置場所かの判定 |
| UserStorage.ps1 | ユーザー単位の data / log 保存先と選択式クリーンアップ |
| OperationLog.ps1 | 操作ログの配置と Transcript の開始・終了 |
| FontRegistration.ps1 | ユーザーに登録したフォントの一覧と、登録の解除 |
| WindowsTerminal.ps1 | settings.json の読み書きとバックアップ |
| WindowsTerminalProfile.ps1 | Git Bash / MinGW プロファイルの更新 |
| ProductUninstall.ps1 | 事前クリーンアップと完全アンインストール |
| HomeDirectory.ps1 | 保存先レイアウトの定義、HOME と XDG の計画と適用、コンポーネント単位の設定と解除 |
| BusySignal.ps1 | 実行中表示 |

### 主要関数

#### パス管理

- `Add-ToUserPath`: ユーザー PATH にディレクトリを追加 (一括)
- `Remove-FromUserPath`: ユーザー PATH からディレクトリを削除 (一括)
- `Sync-ManagedUserPath`: packages.psd1 の宣言順と `PathPosition` に基づいて devbin-win 管理 PATH を再構成
- `Add-SinglePathDir`: 単一ディレクトリを PATH に追加
- `Remove-SinglePathDir`: 単一ディレクトリを PATH から削除

#### 環境変数管理

- `Sync-EnvironmentVariable`: レジストリから環境変数を同期
- `Sync-EnvironmentVariables`: 複数の環境変数を一括同期

#### ファイル操作

- `Convert-ToLongPath`: 長いパスを UNC 形式に変換
- `New-LongPathDirectory`: 長いパス対応のディレクトリ作成
- `Copy-FileWithRetry`: ファイルを 1 つ写します。共有違反になった場合は、`Remove-FileWithRetry` と同じく繰り返します。
- `Copy-LongPathFile`: 長いパス対応のファイルコピー

#### VS Code データ管理

- `Initialize-DevbinVSCodeData`: VS Code の保存先をユーザー単位の data\vscode に設定
- `Remove-DevbinVSCodeData`: VS Code のアンインストール時に `VSCODE_PORTABLE` を解除 (値が data\vscode の場合のみ)

#### 一時領域とユーザー保存先

- `New-DevbinTempDirectory` / `Remove-DevbinTempDirectory`: 実行ごとに独立した一時ディレクトリを作成し、一時領域外のファイルは削除しません。配布物を展開するパスが上限 (259 文字) を超えにくいように、名前の番号は 8 桁です。
- `Initialize-DevbinUserStorage`: 共通の `data` と `log` を作成します。Manage の開始時に呼び出します。
- `Get-DevbinHomeLayout`: 保存先と環境変数名、その保存先を使うコンポーネント (`ShortNames`) の対応関係を返します。`ShortNames` が空の項目は HOME と XDG で、Manage の開始時にまとめて設定します。
- `Get-DevbinComponentStorageLayout`: 指定コンポーネントが使う保存先の定義を返します。
- `Initialize-DevbinComponentStorage` / `Remove-DevbinComponentStorage`: コンポーネントの導入時に保存先を作成して未設定の環境変数を設定し、アンインストール時に devbin-win が設定した値だけを解除します。利用者が変更した値と、導入済みの他コンポーネントと共有する値は残します。
- `Get-DevbinHomePlan` / `Invoke-DevbinHomePlan`: 変更内容を計画として生成した上で適用します。

#### アンインストール

- `Invoke-CompleteUninstall`: 再インストール用の事前クリーンアップ (bin ディレクトリ削除) を行います。ディレクトリを削除できなければ、理由にかかわらず `$false` を返します。
- `Get-DevbinProductRoot`: InstallDir から対象ルート (`...\devbin-win`) を決定します。
- `Get-DevbinOperationLogDirectory`: 操作ログの配置先 (`%ProgramData%\%USERNAME%\devbin-win\log`) を返します。
- `New-DevbinOperationLogPath`: `devbin-win-operation-yyyyMMdd-HHmmss.log` のパスを生成します。既存ファイルは上書きしません。
- `Start-DevbinOperationLog` / `Stop-DevbinOperationLog`: 操作結果を Transcript で記録します。完全アンインストールでは `bin` だけを先に削除し、記録中のログと `log` フォルダーを保持します。
- `Test-DevbinProductRootAllowed`: 対象ルートが `%ProgramData%\%USERNAME%\devbin-win` と一致するかを判定します。一致しない場合は削除を実行しません。
- `Test-PathUnderRoot`: 指定されたパスが対象ルート配下であるかを判定します。
- `Split-RootEntriesFromValue`: `;` 区切りの値を対象ルート配下のエントリとそれ以外に分割します。
- `Get-DirectoryTreeEntries`: ディレクトリの配下を、リンクの先に入らずにすべて列挙します。260 文字を超えるパスも扱います。列挙できないディレクトリがあれば、その場所を示す例外を発生させます。`Remove-DirectoryTree` と、完全アンインストールの前の検査 (`Assert-DevbinStorageTreeSafe`) が使います。
- `Get-DirectoryFilePaths`: `Get-DirectoryTreeEntries` の結果から、ファイルの絶対パスだけを返します。使用中の確認と、置いたファイルの記録に使います。
- `Get-PathLinks`: 指定したパスの途中にある、ルートより下のリンクを返します。ルート自体とその上は調べません。
- `Get-DirectoryLinks`: ディレクトリの配下にあるリンクを、リンクの先に入らずに返します。
- `Resolve-ExistingPath`: 260 文字を超えるパスも含めて存在を確かめ、.NET の API で扱える形で返します。
- `Remove-FileWithRetry`: ファイルを 1 つ削除します。登録を外した直後のフォントのように、短い間だけ共有違反になる場合があるため、50 ミリ秒の間隔で 5 回まで試します。
- `Remove-DirectoryTree`: ディレクトリツリーを削除します。260 文字を超えるパスも扱います。シンボリック リンクとジャンクションは、リンクだけを取り除き、先の中身を残します。失敗した場合の `InUseOrAccessDenied` は、使用中またはアクセス拒否が原因かを示します。例外の文は表示の言語によって変わるため、例外の種類と HRESULT で判定します (`Test-SharingViolation`)。`-OnlyIfEmpty` を指定すると、ファイルまたはリンクが残っている場合は何も削除しません。
- `Remove-FontRegistrationsPointingToPath`: 指定したファイルまたはディレクトリの配下を指す、ユーザーのフォントの登録を解除します。部品の削除、導入の失敗の後片付け、完全アンインストールのどれも、この関数を使います。
- `ConvertFrom-JsonWithComments`: コメント付き JSON (Windows Terminal の settings.json) を読み込みます。
- `Invoke-ProductUninstall`: 状態に依存しない完全アンインストールを実行します。`bin` とその参照設定を削除し、選択に従って `data` / `log` をクリーンアップします。削除対象は事前に再解析ポイントを検査し、`bin` の削除に失敗しても、指定された `data` / `log` の削除を続行します。data の削除が指定されていれば、削除失敗時もその参照環境変数・PATH を解除します。bin の削除失敗時は `Failed` と `RestartRequired = $true` を返し、OS 再起動後の完全アンインストール再試行を案内します。メニューはこの場合も終了します。

## 状態管理 (Devbin/State)

### 概要

コンポーネント単位のインストール状態を `$InstallDir\.devbin-manifest.json` に記録します。
コンポーネントマネージャーが個別管理を行うための基盤となります。

`Manifest.ps1` がマニフェストの入出力とファイル一覧を、`ComponentStatus.ps1` が版の比較と状態判定を、`ComponentProgress.ps1` が途中で止まった部品の見分けを担当します。

### マニフェストの構造

```json
{
  "version": 1,
  "components": {
    "nodejs": {
      "installedAt": "2026-04-09T10:00:00Z",
      "version": "26.15.1",
      "revision": 0,
      "archiveFile": "node-v26.15.1-win-x64.zip",
      "files": ["node.exe", "npm.cmd"],
      "emptyDirectories": [],
      "pathDirs": [],
      "envVars": {}
    }
  }
}
```

`revision` は、導入した時の定義の改訂番号 (`Revision`) です。
項目がない記録は `0` とみなします。マニフェストが存在しない環境から生成した記録も、どの改訂の内容か分からないため `0` とします。

`emptyDirectories` は、部品が空のまま作ったフォルダーです。
`files` に記録したフォルダーは、中身ごとその部品のものとして削除します。`emptyDirectories` のフォルダーは、利用者やほかの部品のファイル、リンクが入っていれば残すため、分けて記録します。
導入の前からあったフォルダーは記録しません。項目がない記録は、空とみなします。

### 主要関数

- `Read-Manifest`: マニフェストを読み込みます (存在しない場合は空データを返します)。
- `Write-Manifest`: 一時ファイルへ書き、ディスクへの書き込みを終えてから、マニフェストを置換します。書き込みの途中で止まっても、旧ファイルが残ります。失敗時は旧ファイルを保持し、失敗結果を返します。
- `Add-ComponentToManifest`: コンポーネント記録を追加します。
- `Remove-ComponentFromManifest`: コンポーネント記録を削除します。
- `Test-ComponentInstalled`: マニフェスト上のインストール状態を確認します。
- `Test-ComponentFiles`: ファイルシステム上の実在を確認します。
- `Get-ComponentStatus`: 総合ステータスを返します (Installed / Updateable / NotInstalled / Broken / Legacy)。Legacy は bin の中にだけ適用し、公式の導入先 (`InstallRoot`) にある未登録の実体は NotInstalled を返します (メニューでは External)。
- `Get-RetiredComponentNames`: 廃止した部品 (マニフェストにあり、パッケージ定義にない部品) の `ShortName` を返します。
- `Get-RetiredComponentPaths`: 廃止した部品が記録しているパスを返します。`Get-ComponentStatus` の `RetiredPaths` に渡します。
- `Test-ComponentPathCovered`: パスが、記録したパスのいずれかと一致するか、その配下にあるかを判定します。`TargetDirectory` を持つ部品はディレクトリ名だけを記録するため、上位のディレクトリもさかのぼって照合します。
- `Test-ComponentLayoutChanged`: 導入の後に、定義の配置が変わったかを判定します。
- `Get-DirectorySnapshot`: ディレクトリ内のファイル一覧を取得します。リンクの先のファイルは含めません。調べられないディレクトリがあれば、例外を発生させます。
- `Initialize-LegacyManifest`: マニフェストが存在しないレガシーインストール状態をスキャンして生成します。

`Updateable` は、次のいずれかの場合に返されます。

- `packages.psd1` の `Version` が、マニフェストに記録されたインストール済みバージョンより新しい。
- 版が同じで、`packages.psd1` の `Revision` が、マニフェストに記録された `revision` より大きい。詳細は [packages.psd1 仕様書](./packages-psd1-specification.md#revision) を参照してください。
- 配置が変わった。`DetectFiles` のファイルがなく、マニフェストに記録したファイルが 1 つ以上残っていて、`DetectFiles` のファイルが記録に含まれない場合が該当します。`DetectFiles` のファイルが記録に含まれる場合は、利用者が消したものとして `Broken` を返します。

`Updateable` の項目は、`Broken` の項目と同じく、メニューでは初期表示時に `[R]` 指定となります。

版は `.` などで区切った部分ごとに比べます。`r777` のように英字の後に数字が続く部分は、英字が同じなら数字の大小で比べます。

`RetiredPaths` を渡すと、廃止した部品のファイルを「ない」ものとして判定します。廃止した部品と同じファイルを持つ新しい部品を、導入済みとみなさないためです。

### 途中で止まった部品

導入、再インストール、アンインストール、廃止した部品の削除では、部品のファイル、フォントの登録、環境変数を変える前に、マニフェストへ「作業中」の印を付けて保存します。
すべて終わると、印のない記録に置き換えるか、記録を消して保存します。エラーで中止した場合、ウィンドウを閉じた場合、電源が切れた場合は、印が残ります。

印のある部品は、ファイルの有無によらず `Broken` とします。PATH の対象からも外します。
ファイルの有無では途中かどうかを見分けられないため、削除の順は操作によって変えません。

| 項目 | 内容 |
|------|------|
| inProgress | 「作業中」の印 (`true`)。終わった部品の記録にはない |
| files | 途中で止まった場合に削除するファイルとディレクトリ。削除の前は元の一覧、導入の間は置いたファイルとこれから置くファイル |
| emptyDirectories | 途中で止まった場合に、ファイルが入っていなければ削除するフォルダー。作る前に記録する |
| envVars | 設定する環境変数。設定の前に記録する |
| placementDirectory | 置くファイルが前もって分からない処理 (pip、インストーラーなど) が、部品だけのものではないディレクトリへ置く場合の、そのディレクトリ |
| existingFiles | `placementDirectory` に、導入の前からあるファイル。ほかの部品の記録にあるものは含めない |

- `Start-ComponentChange`: 印を付けて保存します。保存できない場合は、メモリー上の記録も元に戻し、部品を変えずに中止します。
- `Start-ComponentPlacement`: ファイルを置く前に、置く場所を記録します。`TargetDirectory` が導入の前にないか空なら、ディレクトリを `files` に記録します。
- `Register-ComponentPlacement`: アーカイブから写す処理などが、写す前に、置くファイルを `files` へ、空のまま作るフォルダーを `emptyDirectories` へ加えます。置く場所がリンクの先になる場合は、何も置かずに例外を発生させます (`Assert-ComponentPlacementPaths`)。`Start-ComponentPlacement` も、置く先のディレクトリを同じように確かめます。
- `Get-ComponentPlacedFiles`: 部品が置いたファイルを、`files` と、`placementDirectory` の中で増えたファイルから求めます。導入の成功の記録、失敗の後片付け、途中で止まった部品の続きのどれも、この範囲だけを対象にします。導入の間に、利用者などが `bin` のほかの場所へ置いたファイルは、記録も削除もしません。
- `Resolve-InterruptedComponentFiles`: メニューを開いてマニフェストを読み込んだ直後に、`placementDirectory` に増えたファイルを `files` へ加え、`placementDirectory` を消して保存します。範囲を 1 度だけ求めるため、その後に利用者が加えたファイルは対象になりません。調べられない場合と保存できない場合は、理由を表示し、メニューを開き直すまで、その部品の変更を始めません。

印を知らない古い版は、これらの項目を読まず、ファイルの有無で状態を判定します。

## 導入と削除 (Devbin/Install)

### 概要

コンポーネント単位の導入・再導入・削除と、その操作計画を、責務ごとのファイルに分けて集約しています。
依存関係の解決は Devbin/Catalog が行います。
UI は計画の表示と確認のみを行い、依存解決やマニフェストへの書き込みは行いません。

| ファイル | 担当 |
|----------|------|
| ComponentEnvironment.ps1 | 環境変数の値の決定と設定・削除 |
| ComponentPath.ps1 | コンポーネントのディレクトリを PATH へ反映 |
| LifecycleScript.ps1 | PostInstallScripts / PostUninstallScripts の実行 |
| ComponentSource.ps1 | アーカイブ、npm キャッシュ、pip wheel の用意と、変更を始める前の一括の準備 |
| ComponentInstall.ps1 | 導入と再導入 |
| ComponentFileRemoval.ps1 | 削除対象ファイルの列挙、使用中の判定、削除 |
| ComponentUninstall.ps1 | 削除、孤立した依存関係の解消、廃止した部品の削除 |
| ComponentChangePlan.ps1 | 操作計画の作成と適用 |
| CiInstall.ps1 | GitHub Actions のランナーへの、画面を出さない導入 |

### 主要関数

- `Install-Component`: コンポーネントを取得・展開し、環境変数と PATH を設定してマニフェストに登録します。`-SkipRegistration` を指定すると、ユーザーの環境変数、PATH、データの保存先を設定しません。環境変数の値は、設定しない場合もマニフェストに記録します。`Update-Component` と `Invoke-ComponentChangePlan` にも同じ引数があり、[GitHub Actions での導入](#github-actions-での導入) だけが指定します。
- `Uninstall-Component`: 依存元を確認してコンポーネントを削除し、最後に、孤立した非公開の依存関係 (Hidden) も解消します。ファイルを削除できない場合は、環境変数を変えず、記録に「作業中」の印を残して `$false` を返します。
- `Remove-RetiredComponent`: 廃止した部品を、マニフェストの記録だけを使って削除します。削除できれば `$true`、ファイルが残れば、「作業中」の印を付けた記録を残して `$false` を返します。
- `Update-Component`: コンポーネントを再インストール (更新) します。マニフェストに記録した既存ファイルを先に削除してから導入します。Node.js のように `bin` へ展開する Standard 戦略では、この削除を省くと付属 npm と既存の `node_modules` が混ざり、直後の npm の実行が失敗します。`NpmInstall` は npm が既存のパッケージを置き換えるため、先に削除しません。失敗した場合は、記録に「作業中」の印を残して `$false` を返し (npm の部品の配布物を取得できない場合は、何も変えません)、引数 `Outcome` の `RemovalFailed` (既存ファイルを削除できない) と `RecordFailed` (記録を保存できない) で、導入の失敗と区別します。
- `Test-ComponentInstalled`: 導入済みかを判定します。マニフェストは devbin が最後に操作した結果であるため、`Packages` と `InstallDir` を渡した場合、`NpmInstall` コンポーネントは npm のグローバル ツリーの実物で判定します。導入、アンインストール、依存元の確認 (`Get-Dependents`) はこの形で呼び出します。
- `Resolve-ComponentSource`: 導入に必要なファイルを確認し、不足しているか、SHA-256 が定義と一致しなければ取得を試みます。ファイルが揃わない場合は、失敗と、その理由 (`Failure`) を返します。
- `Get-ComponentEnvVarValues`: `EnvVars` と `EnvVarIsLiteral` から実際に設定する値を算出します。設定側と削除側で同一の値を参照するよう、計算ロジックを一元化しています。
- `Get-ComponentRecordedFiles`: 部品のものとして記録するファイルとディレクトリの一覧を返します。ファイル一覧のないレガシー導入は、`DetectFiles` を消した後も続きから削除できるよう、`Get-ComponentRemovalTargets` の対象を返します。
- `Get-ComponentRemovalTargets`: マニフェストのファイル一覧または `DetectFiles` に基づいて、削除するファイルとディレクトリを列挙します。変更を始める前の使用中の確認と、実際の削除の両方で使い、範囲がずれないようにします。他のコンポーネントが参照しているファイルとディレクトリは含めません。ファイル一覧があるか、途中で止まった部品であれば、一覧にあるものだけを対象にします。`TargetDirectory` のディレクトリも、一覧になければ利用者のものである可能性があるため、対象にしません。ファイル一覧のないレガシー導入は、`TargetDirectory` または `DetectFiles` のルート ディレクトリごと対象にします。ただし、`DetectFiles` のファイルがあるか、記録の `PathDirs` が配下を指すディレクトリに限ります。`PipInstall` のルート ディレクトリは Python のものなので対象にせず、`DetectFiles` と、pip の導入の記録 (`.dist-info`) だけを対象にします。
- `Remove-ComponentEmptyDirectories`: 部品のファイルを削除した後に、空になったフォルダーを、下から順に削除します。アンインストール、再インストール、廃止した部品の削除、導入の失敗の後片付けで使います。詳しくは [空になったフォルダーの削除](#空になったフォルダーの削除) を参照してください。
- `Remove-ComponentInstalledFiles`: `Get-ComponentRemovalTargets` の対象を削除します。1 つでも削除できなければ、その時点で止めて `$false` を返します。すべて削除した後に、空になったフォルダーを `Remove-ComponentEmptyDirectories` で削除します。公式の導入先 (`InstallRoot`) の部品では、フォルダーを削除しません。

- `New-ComponentChangePlan`: 定義、現在の状態、選択内容から操作順序の計画を生成します。導入は依存先から、削除は依存元から並べ、残存するパッケージが必要とする依存先は削除対象から除外します。依存関係の欠落や循環は計画生成の段階で失敗として返します。
- `Invoke-ComponentChangePlan`: 確認画面に表示した計画をそのまま実行します。ファイルと記録を変える前に、[変更を始める前の確認](#変更を始める前の確認) を行います。操作ごとにマニフェストを保存し、保存に失敗した時点で処理を中断します。依存先の導入に失敗した場合、そのコンポーネントに依存する後続処理はスキップします。

#### 変更を始める前の確認

古いファイルを削除してから配布物の不足や使用中のファイルが分かると、ツールを使えない状態で止まります。
それを防ぐため、`Invoke-ComponentChangePlan` は、次の順に確かめます。どれかで止まった場合は、マニフェストも `bin` も変えません。

1. 配布物 (`Get-ChangePlanMissingSources`): インストールと再インストールの対象を、`Hidden` の部品も含めて `packages` で確かめ、不足しているか、SHA-256 が定義と一致しなければ取得します。対象の部品が依存する CopyToPackages の部品 (pip 本体など) は、導入済みで計画に入らない場合も、`packages` のファイルを導入に使うため確かめます。1 つでも用意できなければ、不足をすべて返します。
2. リンク (`Get-ChangePlanLinkedPaths`): 部品のファイルを消す場所と置く場所の途中に、`bin` の中のリンクがあれば、リンクの場所と先をすべて返します。詳しくは [リンクの先になる場所](#リンクの先になる場所) を参照してください。
3. 使用中のファイル (`Get-ChangePlanFilesInUse`): 廃止した部品、再インストールとアンインストールの対象が削除するファイルを、ディレクトリの配下も含めて確かめ、使用中のものをすべて返します。計画の中の部品どうしだけが共有するファイルも対象です。`NpmInstall` は対象に含めません。

止まった場合の戻り値は、`NotStarted` が `$true` で、`MissingSources`、`LinkedPaths`、`FilesInUse` のどれかに対象が入ります。
中を調べられないディレクトリと、途中のファイルの範囲を確定できていない部品は、使用中のファイルがないとはみなさず、`Unchecked` を `$true` にして `FilesInUse` に入れます。次の 2 つも同じ扱いです。

- 置く前に `placementDirectory` のファイルを列挙する部品 (pip など) は、そのディレクトリも調べます。既存のファイルを削除した後に、列挙に失敗しないようにするためです。
- 範囲を確定できていない部品が計画になくても、計画の部品がその `placementDirectory` を入れ直すか削除する場合は、変更を始めません。後で範囲を求めると、新しく置いたファイルまで途中のファイルとみなすためです。

使用中かどうかは、共有しない指定でファイルを書き込み用に開いて判定し、共有違反だけを使用中とします (`Test-FileInUse`)。実行中の exe と読み込み済みの DLL も、書き込み用に開くと共有違反になります。中身と日時は変わりません。
読み取り専用のファイルは書き込み用に開けないため、使用中でも検出できません。この場合は、次の「変更を始めた後に削除できない場合」の扱いになります。

ユーザーに登録されているフォントのファイルは、使用中の確認の対象から除きます。アプリが使っていなくても OS が開いたままにするためです。登録を解除するとファイルは放されるため、削除の処理が、ファイルを削除する前に登録を解除します。部品の名前ではなく、登録がファイルを指しているかで判定します。

配布物の確認には、次の例外があります。

| 戦略 | 確認の内容 |
|------|-----------|
| VSBuildTools | 一式そろっているかをファイルの有無では判定できないため、オンラインでは毎回、取得処理 (`Setup-VSBT.ps1 -DownloadOnly`) に照合と不足分の取得を任せます。オフラインでは、一覧とファイルの有無だけを確かめます |
| CopyToPackages (pip) | Python の初期設定に使う wheel は、オンラインでは導入中にも取得できるため、オフラインの場合だけ確かめます |
| NpmInstall / PipInstall | 取得には、導入済みの npm または Python が必要です。ない場合は、次の例外を除いて、不足として扱います |

npm または pip が動かず、Node.js または Python を同じ計画で導入または再インストールする場合は、それを使う部品の配布物を、変更を始める前には取得できません。
次の条件をすべて満たす部品は、確認の対象から除き、導入の途中で取得します (`Test-ComponentSourceDeferred`)。npm と pip は、それぞれ独立に判定します。

- `packages/OFFLINE` がない
- 取得に使える npm (または pip) がない。導入先と PATH のコマンドを `--version` で動かして確かめます。導入の途中のファイルだけが残ったものと、Windows が既定で置く、Microsoft Store を案内するだけの `python.exe` は、使えるものとみなしません
- 計画で Node.js (または Python) を導入または再インストールする。導入の記録があっても、壊れていて npm (または pip) が動かない場合を含みます
- 取得に失敗しても、使えているものを失わない。部品の状態ごとの扱いは次のとおりです

| 部品 | 状態 | 扱い |
|------|------|------|
| pip | 未導入 | 途中で取得する |
| pip | `Broken` | 途中で取得する。使えるファイルがないため、先に削除しても失うものがない |
| pip | `Installed` / `Updateable` で、`Broken` の Python と一緒に再インストールする | 途中で取得する。Python が動かない間は、ファイルが残っていても使えない |
| pip | 上記以外の `Installed` / `Updateable` / `Legacy` | 対象に含めない。既存のファイルを先に削除するため、取得に失敗すると失われる |
| npm | すべて | 途中で取得する。既存のパッケージを先に削除せず、配布物を取得できなければ、記録も変えない |

途中の取得に失敗した部品は `Failed`、それに依存する部品は `Skipped` とし、ほかの部品の導入は続けます。
導入した直後の npm と Python は、実行中のプロセスの PATH にまだ含まれないため、取得の間だけ PATH の先頭に加えます (`Invoke-PackageAcquisitionForShortNames -WithInstalledRuntimes`)。動かないものは加えません。

#### リンクの先になる場所

`bin` の中に利用者が作ったリンク (ジャンクション、シンボリック リンク) がある場合に、リンクの先のファイルを、部品のファイルとして消したり書き換えたりしないための確認です。

- 消す場所: 途中にリンクがある場合が対象です。消すもの自体がリンクの場合は、リンクだけを取り除くため、対象に含めません。
- 置く場所: 途中にリンクがある場合と、置くファイル自体がリンクの場合が対象です。同じ部品の再インストールか、廃止した部品の削除で、置く前に取り除かれるリンクは含めません。取り除いた後の、リンクではないディレクトリへ置くためです。npm は既存のパッケージを先に取り除かないため、`NpmInstall` では `node_modules` のパッケージのリンクも対象です。
- `bin` 自体とその上のリンク、部品のファイルの場所と重ならないリンクは、対象に含めません。

置く場所は、`DetectFiles`、`PathDirs`、`TargetDirectory` など、定義から分かるものを先に調べます。
置く場所の下にほかのリンクがある場合だけ、配布物を一時ディレクトリへ展開し、置くファイルの一覧を求めます (`Get-ArchivePlacementPaths`)。リンクがなければ、展開しません。

次の戦略は、別のプログラムが導入先へ直接書き込むため、置くファイルの一覧を求められません。始める前に分かるのは、定義と、導入の記録にある場所だけです。

| 戦略 | 始める前に確かめる場所 | 確かめられない場所 |
|------|----------------------|------------------|
| SelfExtractingArchive | `TargetDirectory`、`DetectFiles`、`PathDirs`、`PostExtract` のコピー先 | `TargetDirectory` の中の、そのほかの場所 |
| VSBuildTools | `ExtractedName` のディレクトリ | その中 |
| PipInstall | Python のディレクトリ、`DetectFiles` | Python のディレクトリの中の、そのほかの場所 |
| NpmInstall | `node_modules` と、要求したパッケージのディレクトリ、`DetectFiles` | npm が一緒に導入するパッケージの場所 |

`PostSetupScript` が作るファイルの場所と、展開に使う `innoextract` がまだない場合の InnoSetup の `TargetDirectory` の中も、始める前には分かりません。
アーカイブから写すファイルは、始める前に分からなくても、写す直前に確かめます。リンクの先になる場合は、何も書き込まずに、その部品の導入の失敗とします。

#### 導入の失敗

部品を使えなくなる失敗は、すべての部品で導入の失敗とします。使えない部品を導入済みと記録すると、適用し直しても直らず、依存する部品の失敗も続くためです。

- ファイルの配置: コピーまたは移動できないファイルが 1 つでもある場合と、配置するファイルが 1 つもない場合が対象です。
- 配布物の照合: 展開の直前に確かめた SHA-256 が、定義と一致しない場合が対象です。
- 展開した後の処理: 導入後の設定のスクリプト (`PostSetupScript`) と `pip install` が、0 以外の終了コードを返した場合が対象です。`PostSetupScript` は、必要なファイルがない場合にも 0 以外を返します。PowerShell 7 のアイコンのように、使用に影響しない失敗は警告だけにします。
- 導入の後の確認: `PipInstall` と `NpmInstall` で、コマンドが成功で終わっても、`DetectFiles` のファイルがない場合が対象です。`PipInstall` ではパッケージの導入の記録 (`.dist-info` の `RECORD`) も、`NpmInstall` では導入された版も確かめます。
- 外部のコマンドの成否は、終了コードだけで判定します。標準エラーへの出力は失敗とみなしません。`Invoke-ExternalCommand` で実行し、出力を画面へ送って、戻り値に混ぜません。
- 展開した後の処理の失敗では、結果の `Message` に、失敗したスクリプトの名前かコマンドと、終了コードを示します。
- 展開を含む導入の途中で失敗した場合は、今回置いたファイルを削除します (`Remove-IncompleteComponentFiles`)。対象は、`Get-ComponentPlacedFiles` の範囲と、`emptyDirectories` のフォルダーだけです。導入の前からあったファイルと、導入の間にほかの場所へ増えたファイルは残します。削除できなかったファイルは、マニフェストの `files` に残します。今回登録したフォントの登録も解除します。`NpmInstall` のファイルは npm が管理するため、対象に含めません。
- マニフェストには「作業中」の印が残り、状態は `Broken` になります。次の適用で、残ったファイルを削除してから、もう一度導入します。

`PostInstallScripts` と `PostUninstallScripts` の失敗は、警告だけにします。

#### 利用者のファイルがあるディレクトリへの導入

`TargetDirectory` に、導入の前から利用者のファイルなどがある場合は、それを消さずに重ねて導入します。
マニフェストには、ディレクトリではなく、導入したファイルを記録します。次の更新と削除で、利用者のファイルを残すためです。
導入の前になかったディレクトリは、ディレクトリを記録し、更新と削除ではディレクトリごと削除します。

#### 空になったフォルダーの削除

部品のファイルを削除した後に、そのファイルが入っていたフォルダーと、`emptyDirectories` のフォルダーを、下から順に調べ、空なら削除します (`Remove-ComponentEmptyDirectories`)。
空のフォルダーが残ると、pip が空の `.dist-info` を見て、導入済みと判断し、再インストールで何も導入しないためです。

- 削除するのは、中身が 1 つもないフォルダーだけです。利用者やほかの部品のファイル、リンク、もともとあった空のフォルダーが入っていれば残します。
- 導入先 (`bin`) 自体、公式の導入先のフォルダー、ほかの部品が記録しているフォルダー、リンクの先になるフォルダーは残します。
- 前の削除が途中で止まった場合にも空のフォルダーを残さないよう、すでにないファイルが入っていたフォルダーも調べます。

`.dist-info` は、`pip install` の前にも調べ、ファイルが 1 つもないものを削除します (`Remove-EmptyPipDistInfo`)。依存するパッケージのものを含みます。
すでに空の `.dist-info` が残っている環境でも、再インストールで、部品と依存するパッケージを導入できるようにするためです。

#### 変更を始めた後に削除できない場合

確認の後に使われ始めた場合などで、廃止した部品、再インストールする部品、選択を外した部品のファイルを削除できなければ、その部品の記録と「作業中」の印を残し、以降の操作を行わずに終わります。
古い部品と新しい部品が混ざることを防ぎ、記録を使って続きから適用し直せるようにするためです。
`Update-MenuStatuses` は、終わっていない操作の選択を画面に残します。一部の部品の導入に失敗した場合も同じです。

#### 廃止した部品

マニフェストにあり、`packages.psd1` にない部品を、廃止した部品として扱います。
`New-ComponentChangePlan` は、これを計画の `Retire` に入れます。`Invoke-ComponentChangePlan` は `Retire` を最初に処理します。新しい部品が同じファイルを置く場合に、後から削除すると新しいファイルまで失われるためです。

`Remove-RetiredComponent` の動作は次のとおりです。

- ファイル: ほかの部品の記録にもあるファイルを残して削除します。ディレクトリだけを記録した部品の配下に、ほかの部品が記録したファイルがある場合も、そのファイルを残します。
- npm で導入した部品: `npm uninstall -g` で削除します。
- ファイルの記録がない部品: 登録だけを解除します。
- 環境変数: 値が記録のままで、ほかの部品の記録にない場合だけ削除します。
- PATH: その部品が加えたフォルダーを外します。ほかの部品も使うフォルダーは残します。
- フォントの登録: 削除するファイルを指すものを解除します。
- `PostUninstallScripts`: 定義がないため実行しません。

#### メニューに表示しない依存部品

`New-ComponentChangePlan` は、適用の後に残るすべての部品の依存先を調べ、`Hidden` の部品の操作を次のように決めます。
依存元の版が同じで、使う DLL の版だけが変わる場合にも更新するため、更新を選んだ部品の依存先には限りません。

| 状態 | 操作 |
|------|------|
| NotInstalled | インストール |
| Updateable / Broken | 再インストール |
| Legacy (ファイルはあるが、マニフェストの記録がない) | 再インストール |
| Installed | 何もしない |
| どの部品からも使われない (マニフェストの記録がある場合) | アンインストール |

オフラインで配布物がない部品は、それを使う部品がすべて「今のまま」なら変更しません。
いまのファイルが廃止した部品のものである場合は、廃止した部品の削除で失われるため、「今のまま」でも配布物を必要とします (`ReplacesRetired`)。
使う部品のどれかを変更する場合は、[変更を始める前の確認](#変更を始める前の確認) で止まります。結果の `MissingSources` の `KeepNames` に、「今のまま」にする部品の名前を示します。オンラインでは、「今のまま」の部品が使う場合も更新するため、`StillRequired` を `$true` にして、選択では省けないことを示します。
メニューは、使う部品が古くない場合も `[R]` を選び、止まることと、「今のまま」に切り替えられることが分かるようにします (`Get-HiddenSourceMissingUsers`)。

#### 壊れている項目

| 選択 | 操作 |
|------|------|
| 再インストール | 再インストール |
| 選択あり (今のまま) | 何もしない。これに依存する部品の導入と再インストールは、計画のエラーにする |
| 選択なし (「作業中」の印がある) | アンインストール。残っているファイルを削除する |
| 選択なし (印がない) | 登録の解除 (`Forget`) |

#### 操作結果

操作結果は `Status`、`ShortName`、`Message`、`Warnings` プロパティを持つオブジェクトとして返します。
`Status` は `Installed`、`Reinstalled`、`Uninstalled`、`Retired`、`Forgotten`、`Failed`、`Skipped`、`Aborted` のいずれかです。
`Forgotten` は、選択を外した、「作業中」の印のない `Broken` の項目 (計画の `Forget`) について、ファイルを変更せずにマニフェストの登録だけを解除したことを示します。
`Retired` は、廃止した部品を削除したことを示します。ファイルの記録がなく、登録だけを解除した場合は、そのことを `Message` に示します。
バッチ全体の自動ロールバックは行わず、完了済みの操作と失敗箇所を明確に提示します。

新規導入と再インストールは、依存関係に従い依存先から順次実行します。
依存先の再インストールでは `TargetDirectory` を一括削除するため、その配下に導入された依存元 (例: `python3` 配下の pip パッケージ) も消えます。
そのため、選択中かつ導入済み (Installed または Updateable) の依存元のうち、`DetectFiles` が依存先の `TargetDirectory` 配下にあるものは、同じ計画で再インストールします。
依存先の失敗に伴うスキップ処理は、新規導入と再インストールの双方に適用します。
削除可否の判定にはマニフェストの情報だけでなく、選択中の新規導入予定や Legacy な依存元の存在も考慮します。

## GitHub Actions での導入

### 概要

`action.yml` は、GitHub Actions の Windows のランナーへ、指定した道具を画面を出さずに導入する部品です。使い方は [README](../README.md#github-actions-での利用) を参照してください。
版、取得元、展開の方法は `packages.psd1` で決まるため、開発者の PC と同じものが入ります。

```text
action.yml                      (入力を環境変数で受け取り、Install-CiTools.ps1 を呼び出す)
+- subscripts/Install-CiTools.ps1  (環境の確認、エラーの表示、終了コード)
   +- Devbin/Install/CiInstall.ps1 (名前の検査、計画の作成、ファイルの確認、PATH と環境変数の出力)
```

導入先は `%RUNNER_TEMP%\devbin-win\bin`、配布物の保存先は部品の場所の `packages` です。

### CI 専用とする理由

`Install-CiTools.ps1` は、`GITHUB_ACTIONS` が `true` でない場合と、`GITHUB_PATH`、`GITHUB_ENV`、`RUNNER_TEMP` のどれかがない場合に、何も変えずに終了コード 1 で終わります。

ジョブごとに作り直されるランナーでは、変更の確認も、削除や元に戻す操作も要りません。開発者の PC では、使用中のファイルや利用者の設定への影響を画面で確かめてから変更します。
また、この導入はユーザーの PATH と環境変数を設定しないため、開発者の PC で使っても、導入した道具をターミナルから使えません。

### 処理フロー

1. `packages.psd1` を読み込み、整合性を検査します。
2. 指定された名前を調べます (`Resolve-CiToolSelection`)。空の指定と、定義にない名前はエラーです。重複は 1 つにまとめ、依存する道具を加えて導入の順に並べます。
3. 指定した道具と、依存する道具だけの計画を作ります (`New-CiChangePlan`)。指定していない導入済みの道具は、削除も更新もしません。ただし、入れ直す道具のディレクトリの中にある導入済みの道具 (`python3` の中の pip の部品など) は、入れ直すと消えるため、一緒に入れ直します。
4. `Invoke-ComponentChangePlan -SkipRegistration` で、取得、照合、展開を行います。取得する wheel は、計画にある pip の部品と Python の初期設定に使うものだけに絞ります (`Select-PackagesForPipAcquisition`)。
5. 計画に含めた道具の `DetectFiles` が、すべてあることを確かめます。
6. `GITHUB_PATH` と `GITHUB_ENV` に書き、導入した道具の一覧を表示します。

どこかで失敗すると、理由を `::error::` で表示し、`GITHUB_PATH` と `GITHUB_ENV` に何も書かずに終了コード 1 で終わります。複数の道具が失敗した場合は、すべて表示します。
同じジョブで部品をもう一度呼ぶと、道具が追加されます。指定した道具が導入済みで、版が定義より古ければ更新します。

### PATH と環境変数

ユーザーの環境変数は、同じジョブのほかのステップに届きません。代わりに、GitHub Actions の [ワークフロー コマンド](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands) のファイルに書きます。文字コードは BOM なしの UTF-8 です。

`GITHUB_PATH` は、後に書いた行ほど PATH の前に来ます。画面で導入した場合と同じ順序にするため、次の順に書きます。

1. `PathPosition = "Append"` の道具の `PathDirs`
2. ほかの道具の `PathDirs` (定義の逆順)
3. 導入先

どれも、ランナーに元からある PATH より前になります。`Append` の道具も同じです。
2 回目の呼び出しでも全体の順序を保つため、導入済みのすべての道具を書きます。

`SkipIfCommand` は使いません。ランナーには `python` や `dotnet` が入っているため、使うと devbin-win のものが PATH に加わらないためです。

`GITHUB_ENV` には、道具の `EnvVars` から求めた値を書きます。

## CLI 対話型メニュー (Devbin/Menu)

### 概要

外部ライブラリを使用せず、コンソール出力と Windows のコンソール入力 API のみで実装したテキストメニューです。
責務ごとのファイルに分けています。

| ファイル | 担当 |
|----------|------|
| ConsoleInput.ps1 | キーとホイールの読み取り (ネイティブ定義を含む) |
| MenuState.ps1 | 表示する一覧と選択状態、コンポーネントの状態の取得 |
| MenuNavigation.ps1 | カーソル移動、表示範囲の追従、選択の切り替え |
| MenuRender.ps1 | 画面の描画 |
| MenuActions.ps1 | 選択内容の適用と、計画・結果の表示 |
| MenuLoop.ps1 | キー操作の振り分けと主ループ |

### 主要関数

- `Get-MenuItems`: 表示対象のコンポーネント一覧を生成します (Hidden 指定のコンポーネントは除外)。
- `Get-UnlistedChangeNotice`: 廃止した部品と `Hidden` の部品に変更がある場合に、件数を知らせる文字列を返します。凡例の下に表示します。
- `Invoke-MenuLoop`: 入力待ちループを実行します (`Q` キーで終了)。
- `Invoke-MenuProductUninstall`: `U` キー入力時に `Invoke-ProductUninstall` を呼び出し、製品の完全アンインストールを実行します。
- `Initialize-ConsoleInputType`: コンソール入力用のネイティブ型定義を初期化します。メニュー起動時にのみ実行することで、モジュール読み込み時のオーバーヘッドを抑えています。

## メインスクリプト (Setup-Bin.ps1)

### 概要

引数を解析し、コンポーネントマネージャーの起動または製品の完全アンインストールへ処理を分岐します。
一括導入専用のモード (`-Extract` / `-Install`) は廃止し、全コンポーネントの導入操作はコンポーネントマネージャーの全選択機能へ統合しました。

### 処理フロー

```plantuml
@startuml Setup-Bin.ps1 処理フロー
caption Setup-Bin.ps1 処理フロー
start
:引数を解析;
:モジュールをインポート;
:実行コンテキストを作る;

if (Uninstall?) then (yes)
  :Invoke-ProductUninstall を実行;
  stop
else (no)
endif

:packages.psd1 を読み込み、整合性を検査;

if (定義に問題あり?) then (yes)
  :問題を表示;
  stop
else (no)
endif

if (Manage?) then (yes)
  :環境変数を同期;
  :Invoke-MenuLoop を実行;
else (no)
  :使用方法を表示;
endif
stop
@enduml
```

### 主要機能

#### コンポーネントマネージャーの起動

`-Manage` パラメーター指定時は、環境変数をレジストリから同期した上で `Invoke-MenuLoop` を呼び出します。
導入・再導入・削除の実際の処理は `New-ComponentChangePlan` および `Invoke-ComponentChangePlan` が担当します。

#### 完全アンインストール

`-Uninstall` パラメーターは、`Invoke-ProductUninstall` を呼び出すエントリーポイントです。
対象ルートが `%ProgramData%\%USERNAME%\devbin-win` と一致しない場合は、安全のため削除を実行せず処理を拒否します。
終了コードは、成功時は 0、ユーザーによるキャンセルの場合は 2、実行拒否およびエラー終了時は 1 となります。

## ダウンロードスクリプト (Get-Packages.ps1)

### 概要

packages.psd1 からダウンロード URL を読み込み、必要なパッケージアーカイブをダウンロードします。

### 処理フロー

1. `packages.psd1` を読み込みます。
2. 各パッケージの `DownloadUrl`、`DownloadHeaders`、保存ファイル名を抽出し、必要に応じてバージョン情報付きの保存名へ正規化します。
3. `DownloadHeaders` が指定されている場合は HTTP ヘッダーとして付与し、ファイルをダウンロードします。`Sha256` と一致したファイルだけを保存します。同じ名前のファイルがあれば照合し、一致しなければ取得し直します。
4. 対象パッケージの `ArchivePattern` に一致する旧バージョンのファイル、および不要となった元のファイル名の一時ファイルを削除します。
5. ダウンロードした `.exe` ファイルのゾーン識別子 (ブロック) を解除します。
6. `NpmInstall` 定義のパッケージについては `Devbin/Packages/Npm/DevbinNpm.psm1` を呼び出し、一時 prefix への `npm install -g` で得た npm のキャッシュと `npm-cache-manifest.json` を、ShortName ごとに `packages/npm-packages/<ShortName>/` 配下へ保存します。保存前に、そのキャッシュだけで `npm install -g --offline` を再現できることを確認します。
7. Python が利用可能であれば、`packages/pip-packages` を一時ディレクトリへ取り直した wheel で置き換えます。
8. 全件取得が成功した場合は、現行カタログの許可リストに無い `packages` 配下のファイルを削除します。

`NpmInstall` による導入時は、インストール先を npm のグローバル prefix として、保存したキャッシュの複製から `npm install -g --offline` を実行します。
配置、コマンド shim、依存関係の解決は npm が行い、アンインストールも `npm uninstall -g` で行います。
このため、利用者が devbin-win の npm で `npm -g` を実行した結果と、Manage-Bin の操作結果は同じ状態になります。
`NpmInstall` コンポーネントの表示状態 (`Get-ComponentStatus`) は、マニフェストではなく `bin\node_modules` の実物からそのつど求めます。「作業中」の印がある場合は `Broken` とします。利用者の `npm -g` 操作はメニューの表示に反映されますが、マニフェストや環境変数などは変更しません。
キャッシュの不足が検出された場合のみ、変更を始める前に `Get-Packages.ps1` と共通の処理で取得を試行し、取得後も不完全な状態である場合は変更を始めません。
`packages/OFFLINE` がある場合は適用時の自動取得を行わず、資材が無い未導入のメニュー項目は `Unavailable` と表示し、選択できません。導入済みの項目は、導入の状態の表示を変えず、「更新」「今のまま」「選択なし」を切り替えられます (`Test-MenuItemLocked`)。
`Get-Packages.ps1` を明示実行した場合は、マーカーがあっても取得します。

### 完全オフラインモード

`packages/OFFLINE` は完全オフラインを示すマジックファイルです。中身は使いません。
判定は `Test-DevbinOfflineMode`、資材の有無は `Test-ComponentSourceAvailable` が担当します。
表示中の項目は Hidden を含む `DependsOn` の連鎖も見ます。
`Get-Packages.ps1` は `-AllowOfflineAcquisition` でマーカーを無視して取得します。導入経路はこれを渡しません。

初期選択には例外規則があります。
オフライン環境へ資材を置いた行為自体が導入の意思表示とみなせるため、`Initialize-MenuState` は資材が揃っている項目を `DefaultChecked = $false` であってもチェック状態にします。
この例外は初回導入時 (既存の導入が 1 件も無い場合) のみ働きます。既に何かを導入済みの環境では、選択は導入状態に従います。

### 取得の再試行と照合

`Save-DownloadedFile` (`FileDownload.ps1`) が、取得、照合、保存を行います。画面での導入中の取得にも、同じ処理を使います。

- 取得の失敗と SHA-256 の不一致では、5 秒おきに、合わせて 3 回まで試します。
- GitHub のリリースの URL では、3 回とも失敗すると、GitHub の API から 1 回だけ取得します (`GitHubRelease.ps1`)。
- トークン (`DEVBIN_GITHUB_TOKEN`) は、`api.github.com` への要求だけに付けます。API は、ファイルを置いた別のサーバーへ転送することがあり、そこへ GitHub のトークンを送らないためです。転送は自動ではたどらず、転送先ごとにヘッダーを決め直します。
- 一時ファイルへ取得してから照合し、一致したものだけを保存先へ移します。失敗しても、手元のファイルは残ります。

SHA-256 の計算と比較は `PackageHash.ps1`、`packages.psd1` への書き込みは `PackageHashUpdate.ps1` が担当します。
定義の書き方と照合する時点は、[packages.psd1 仕様書](./packages-psd1-specification.md#sha256-と-sha256exempt) を参照してください。

### SourceForge URL 対応

SourceForge の URL は、自動的に実際のダウンロード URL へ変換されます。

### ダウンロードヘッダー対応

`DownloadHeaders` が定義されているパッケージでは、`Get-Packages.ps1` が `Invoke-WebRequest` に該当ヘッダーを渡してダウンロードを実行します。
配布元サーバーが直接ダウンロードに対して `User-Agent` や `Referer` の指定を要求する場合に使用します。

### 過去バージョンファイルのクリーンアップ

`Get-Packages.ps1` は、取得に成功したパッケージについて現行資材の許可リストを組み立て、リスト外のファイルを削除します。
通常アーカイブは、対象パッケージの `ArchivePattern` に一致する旧ファイルと、不要になった URL 由来の元ファイル名をその場で削除します。
`pip-packages` は取得成功後にディレクトリごと置き換え、今回取得した wheel だけを残します。
`npm-packages/<ShortName>/` はキャッシュ再生成時に差し替えます。
`packages/vsbt` はマニフェストが参照しないペイロードを削除し、`channel_*.json` と `manifest_*.json` は残します。

全件取得が成功したときは、`packages` 全体を許可リストで掃除します。残すのは `packages/OFFLINE`、現行アーカイブの保存名、カタログにある npm キャッシュ、`pip-packages`、`vsbt` の現行ファイルです。
カタログに無い `npm-packages` 配下のディレクトリや、`packages` 直下の無関係なファイルもこのときに削除します。
`-PackageShortNames` による部分取得、および取得失敗時は全域掃除を行いません。失敗したパッケージの旧ファイルは残します。

`packages` は取得処理の管理下です。手動で置いたファイルも、許可リストに無ければ全件成功時に削除されます。導入先の `bin` は対象外です。

`Version` が定義されているパッケージは、`DownloadFileName` が未指定であっても `packages` フォルダー上ではバージョン付きファイル名へ正規化して保存します (バージョン比較では `.`、`_`、`-` の区切り記号の差異を同一と見なします)。
`ArchivePattern` は、この正規化後の保存名と一致するよう定義することを前提としています。
`Install-Component` は、`DownloadUrl` が定義されていれば、正規化後の保存名と完全に一致するファイルだけを使用します。
`ArchivePattern` に一致しても版の異なるアーカイブと、版を含まない URL 由来ファイル名は、旧版の実体を導入しないよう使用しません。

## 新規パッケージの追加手順

新規パッケージの追加手順の詳細については、[packages-psd1-specification.md](./packages-psd1-specification.md) および [extract-strategies-specification.md](./extract-strategies-specification.md) を参照してください。

### ケース1: 既存の戦略で対応できる場合

`packages.psd1` に定義を追加するだけで完了します。スクリプトコードの変更は不要です。

### ケース2: 新しい戦略が必要な場合

1. `Devbin/Extract` に新しい戦略関数を追加します。
2. `Invoke-ExtractStrategy` の switch 文に該当戦略の分岐を追加します。
3. `packages.psd1` にパッケージ定義を追加します。

## メリット

### 保守性の向上

- パッケージ情報の一元管理
- 新規パッケージ追加の容易性
- 変更時の影響範囲の局所化

### コード量の削減

- 旧実装 (1735 行) からの大幅なコード量削減
- 重複コードの排除
- `elseif` 連鎖の解消

### 拡張性の向上

- 新しい抽出戦略の追加による複数パッケージへの横断的適用
- 展開パターンの標準化
- 処理ロジックの再利用

### テスト容易性

- 各抽出戦略の独立したテストが可能
- モックデータを用いた単体テストの実現

## まとめ

定義駆動アーキテクチャの採用により、次の利点を実現しています。

- パッケージ情報の一元管理 (`packages.psd1`)
- 展開処理の標準化と再利用 (`Devbin/Extract`)
- 新規パッケージ追加の容易化 (定義ファイルへの記述のみで対応可能)
- パッケージダウンロードとセットアップの連携 (`DownloadUrl` の統合管理)
- スクリプトコード全体の保守性と拡張性の向上

新規パッケージの追加は、既存の抽出戦略で対応可能な場合、`packages.psd1` への記述のみで完結します。

# Setup-VSBT.ps1 仕様書

## プロジェクト概要

この仕様書は、MSVC (Microsoft Visual C++) と Windows SDK をポータブル形式でダウンロードして展開する PowerShell スクリプト (`Setup-VSBT.ps1`) の仕様を定義します。
公式マニフェストから必要なパッケージを取得し、インストーラーを使用せずに直接ファイルを展開します。

## アーキテクチャ

### メインスクリプト: subscripts/Setup-VSBT.ps1

単一の PowerShell スクリプトとして実装されており、次の処理フローで動作します。

1. **vswhere 登録の解除** (再インストール時のクリーンアップ)
2. 一時ダウンロードフォルダー (`temp_extract`) と既存の出力フォルダー (`OutputPath`) をクリーンアップ (常に実行)
3. Visual Studio のマニフェストをダウンロード (`https://aka.ms/vs/17/release/channel` または preview、`packages\vsbt` にキャッシュ)
4. 利用可能な MSVC と Windows SDK のバージョンを解析
5. 指定されたバージョン (または既定で最新) のパッケージ一覧を構築
6. 各パッケージを SHA256 検証付きでダウンロード
   - キャッシュ (`packages\vsbt`) を確認し、存在すれば再利用
   - 存在しなければ `temp_extract` にダウンロードし、検証後に `packages\vsbt` に移動
7. ZIP および MSI 形式のパッケージを `packages\vsbt` から読み込み、最終出力先 (`bin\vsbt`) に展開
8. 不要なファイルを削除してサイズを最適化
9. DIA SDK のフォルダー名を正規化 (`DIA%20SDK` → `DIA SDK`)
10. 環境設定用のスクリプト (`Add-VSBT-Env-x64.cmd` と `Add-VSBT-Env-x64.ps1` など) を bin ディレクトリに生成 (`.cmd` は cmd.exe が LF のみのバッチを正しく解釈できないため、テンプレートが LF でも CRLF に変換して書き出す)
11. **vswhere への登録** (`%ProgramData%\Microsoft\VisualStudio\Packages\_Instances\devbin-win\state.json` を作成)
12. `temp_extract` フォルダーを削除 (キャッシュは `packages\vsbt` に保持)

### ディレクトリ構造

- `packages/vsbt/`: パッケージとマニフェストの永続的キャッシュ (手動削除が必要)
  - `channel_release.json`: チャンネルマニフェストのキャッシュ
  - `manifest_release.json`: VS マニフェストのキャッシュ
  - `{target}/MSVC/{version}/`: キャッシュされた MSVC パッケージ (ZIP)
  - `{target}/SDK/{version}/`: キャッシュされた SDK パッケージ (MSI, CAB)
- `temp_extract/`: ダウンロード中の一時ファイル置き場 (処理完了後に自動削除)
- `bin/`: 環境設定用スクリプトと最終出力先
  - `Add-VSBT-Env-x64.cmd`, `Add-VSBT-Env-x64.ps1` など (CMD と PowerShell 両対応)
  - `vsbt/`: MSVC と Windows SDK の展開先 (既定、変更可能)

複数のターゲット (例: x64, arm64) を指定した場合、パッケージが各ターゲットフォルダーに重複してキャッシュされます。
`temp_extract` フォルダーは処理の成否にかかわらず、スクリプト終了時に自動的に削除されます。
`packages/vsbt` のキャッシュにより、2 回目以降の実行ではダウンロードがスキップされます。

## コマンド

### スクリプトの実行

```{.powershell caption="利用可能なバージョンを表示"}
.\subscripts\Setup-VSBT.ps1 -ShowVersions
```

```{.powershell caption="既定設定でダウンロード (最新版の MSVC と SDK、x64 ターゲット)"}
.\subscripts\Setup-VSBT.ps1 -AcceptLicense
```

```{.powershell caption="バージョンとターゲットを指定"}
.\subscripts\Setup-VSBT.ps1 -MSVCVersion "14.44" -SDKVersion "26100" -Target "x64" -AcceptLicense
.\subscripts\Setup-VSBT.ps1 -MSVCVersion "14.44" -SDKVersion "26100" -Target "x64,arm64" -AcceptLicense
```

```{.powershell caption="プレビュー版を使用"}
.\subscripts\Setup-VSBT.ps1 -Preview -AcceptLicense
```

```{.powershell caption="出力先とダウンロードキャッシュを指定"}
.\subscripts\Setup-VSBT.ps1 -OutputPath "C:\buildtools" -DownloadsPath "C:\cache" -AcceptLicense
```

```{.powershell caption="ダウンロードのみ実行 (展開はスキップ)"}
.\subscripts\Setup-VSBT.ps1 -DownloadOnly -AcceptLicense
```

```{.powershell caption="バージョンとターゲットを指定してダウンロードのみ実行"}
.\subscripts\Setup-VSBT.ps1 -MSVCVersion "14.44" -SDKVersion "26100" -Target "x64" -DownloadOnly -AcceptLicense
```

### バージョン表記について

14.44.35207 の「14.44」は MSVC major.minor で、実際のコンパイラ内部バージョンは 19.44.35207 です。

v144 は Visual Studio Installer や Build Tools で「MSVC v144 - VS 2022 C++ toolset (14.44)」として表示されます。

このツールセットは Windows SDK v26100 (Windows 11 24H2 対応) と組み合わせます。
MSVC は Visual Studio 2022 の 14.44 を維持し、SDK は系列 26100 を固定します。
`Get-Packages.ps1` でマニフェストを再取得すると、同一系列の最新サービス ビルド (調査時点では 10.0.26100.9169) がキャッシュされます。

### パラメーター一覧

- `-OutputPath`: 展開先のパス (既定: `.\bin\vsbt`)
- `-DownloadsPath`: ダウンロードキャッシュのパス (既定: `.\packages\vsbt`)
- `-MSVCVersion`: MSVC のバージョン (省略時は最新)
- `-SDKVersion`: Windows SDK のバージョン (省略時は最新)
- `-HostArch`: ホストアーキテクチャ (x64, x86, arm64、既定: x64)
- `-Target`: ターゲットアーキテクチャ (カンマ区切り: x64, x86, arm, arm64、既定: x64)
- `-ShowVersions`: 利用可能なバージョンを表示して終了
- `-AcceptLicense`: ライセンスを自動承認
- `-Preview`: プレビュー版を使用
- `-OfflineMode`: オフラインモードで実行 (キャッシュされたマニフェストを使用)
- `-DownloadOnly`: ダウンロードのみ実行 (展開処理をスキップ)

### テスト

このプロジェクトには自動テスト フレームワークはありません。
動作確認は次のコマンドで行います。

```{.powershell caption="構文チェック"}
powershell -ExecutionPolicy Bypass -File .\subscripts\Setup-VSBT.ps1 -ShowVersions
```

## オフライン動作

### キャッシュ機能

スクリプトは次のデータを `packages\vsbt` に永続的にキャッシュします。

- **マニフェスト JSON**: `channel_release.json` および `manifest_release.json` (プレビュー版の場合は `_preview`)
- **パッケージファイル**: SHA256 ハッシュ検証済みの ZIP および MSI ファイル

2 回目以降の実行では、キャッシュされたパッケージを再利用するため、ダウンロード時間が大幅に短縮されます。

### キャッシュの自動クリーンアップ

スクリプトは実行時に、現在のパッケージ構成で参照されなくなったファイルをキャッシュから自動的に削除します。

- バージョンやターゲットアーキテクチャを変更した場合、古いバージョンのファイルが自動的に削除されます
- パッケージ構成が更新された場合、不要になったファイルが削除されます
- クリーンアップ処理は `-DownloadOnly` モードでも実行されます

削除されたファイルの数とサイズが実行時に表示されます。

### オフラインモード

一度オンラインで実行してキャッシュを作成すれば、`-OfflineMode` パラメーターで完全にオフラインで動作します。

```{.powershell caption="最初にオンラインで実行してキャッシュを作成"}
.\subscripts\Setup-VSBT.ps1 -MSVCVersion "14.44" -SDKVersion "26100" -Target "x64" -AcceptLicense
```

```{.powershell caption="2 回目以降はオフラインモードで実行可能"}
.\subscripts\Setup-VSBT.ps1 -MSVCVersion "14.44" -SDKVersion "26100" -Target "x64" -AcceptLicense -OfflineMode
```

オフラインモードでは、インターネット接続なしで次の操作が可能です。

- キャッシュされたマニフェストからバージョン情報を取得
- キャッシュされたパッケージファイルを使用して展開

インターネット接続が利用できない場合、スクリプトは自動的にキャッシュの利用を試みます。
同じバージョン、同じターゲットであれば、2 回目以降の実行は完全にオフラインで実行可能です。

## vswhere 統合

### 自動登録とアンインストール

`Setup-VSBT.ps1` は、インストール完了時に自動的に vswhere へ登録されます。
アンインストール時には、`Setup-Bin.ps1` を通じて自動的に削除されます。

- **登録先**: `%ProgramData%\Microsoft\VisualStudio\Packages\_Instances\8f3e5d42\state.json`
- **インスタンス ID**: `8f3e5d42` (固定値、8文字ハッシュ形式)
- **製品情報**: `Microsoft.VisualStudio.Product.BuildTools`
- **コンポーネント**: `Microsoft.VisualStudio.Component.VC.Tools.x86.x64` など

vswhere インスタンスの登録と削除は、`Devbin/Platform/Vswhere.ps1` の `Register-VswhereInstance` および `Unregister-VswhereInstance` 関数で管理されます。
`Setup-Bin.ps1 -Uninstall` (完全アンインストール) では、`installationPath` が対象ルート配下である場合に削除します。
再インストール用の事前クリーンアップでは、`Invoke-CompleteUninstall` が固定 ID を削除します。

#### 管理者権限の要件

vswhere への登録と削除には、`%ProgramData%\Microsoft\VisualStudio\Packages\_Instances` への書き込み権限が必要です。

Windows の既定の設定では、`%ProgramData%\Microsoft` フォルダーにおいて Users や Everyone の書き込み権限が削除されているため、通常のユーザー権限ではインスタンス情報 (`state.json`) を作成できません。

- **推奨**: PowerShell を管理者として実行
- **権限がない場合**: vswhere 登録は失敗しますが、フォールバック機能により環境スクリプト (`Add-VSBT-Env-*.ps1`) は正常に動作します
- **エラーメッセージ**: アクセス拒否エラーが発生した場合、管理者権限で実行するように案内メッセージが表示されます

### 環境スクリプトの vswhere 対応

生成される `Add-VSBT-Env-*.ps1` スクリプトは vswhere を使用してインスタンスを自動検出します。

devbin-win では vswhere.exe を `bin` ディレクトリにインストールするため、環境スクリプトから容易にアクセスできます。

1. **vswhere.exe の検索順序**:
   - `%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe` (Visual Studio インストーラー)
   - スクリプトと同じディレクトリの `vswhere.exe` (devbin-win でインストールされた vswhere)
   - PATH 上の `vswhere.exe`

2. **独立したコンポーネント検出とバージョンチェック** (柔軟性向上):
   - **MSVC 検出**:
     - インストール時の目標バージョン (例: `14.44.35207`) を埋め込み
     - `Microsoft.VisualStudio.Component.VC.Tools.x86.x64` を持つインスタンスを検索
     - 各インスタンスで目標バージョンの major.minor (例: `14.44`) に一致するバージョンが存在するかチェック
     - 一致するバージョンを持つインスタンスが見つかるまで、次のインスタンスを検索
     - フォールバック時も目標バージョンを優先、見つからない場合は最新版を使用
   - **Windows SDK 検出**:
     - インストール時の目標バージョン (例: `26100`) を埋め込み
     - 全インスタンスを検索し、`Windows Kits\10\bin\{目標バージョン}` が存在するインスタンスを探す
     - 目標バージョンを持つインスタンスが見つかるまで、次のインスタンスを検索
     - フォールバック時も目標バージョンを優先、見つからない場合は最新版を使用
   - **DIA SDK**: MSVC と同じインスタンスから自動検出
   - MSVC と Windows SDK は個別のインスタンスから検出可能であり、異なる場所にインストールされている場合にも対応

3. **フォールバック**:
   - vswhere が検出されない場合、または検出に失敗した場合は、スクリプトと同一ディレクトリの `vsbt` フォルダーを使用
   - MSVC と Windows SDK は個別にフォールバック処理を実行

## 注意事項

1. **出力フォルダーのクリーンアップ**: スクリプト実行時に既存の出力フォルダー (`OutputPath`) と一時ダウンロードフォルダー (`temp_extract`) は常に削除されます。前回の実行結果を保持したい場合は、別のフォルダーにコピーしてください。
2. **一時ダウンロードフォルダー**: パッケージは `temp_extract` にダウンロードされ、最終出力先 (`bin\vsbt`) に直接展開されます。`temp_extract` はスクリプト終了時に必ず削除されます。
3. **キャッシュの自動クリーンアップ**: 現在のパッケージ構成で参照されなくなったファイルは、実行時に `packages\vsbt` から自動的に削除されます。バージョンやターゲットを変更した場合、古いファイルが削除されます。
4. **大文字小文字の区別**: パッケージ ID やパスの処理では、大文字小文字を区別しない比較 (`.ToLower()`) を使用しています。
5. **マニフェストのキャッシュ**: マニフェストは `packages\vsbt\` にキャッシュされ、オフライン動作が可能です。
6. **キャッシュの手動削除**: マニフェスト キャッシュ ファイル (`channel_*.json`, `manifest_*.json`) は自動削除されないため、完全にクリーンアップしたい場合は `packages\vsbt` フォルダーごと手動で削除してください。
7. **vswhere 登録**: vswhere への登録には管理者権限が必要です。権限がない場合は警告が表示されますが、フォールバック機能により環境スクリプトは正常に動作します。

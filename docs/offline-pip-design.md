# オフライン pip インストール設計書

## 概要

本文書では、完全オフライン環境での pip インストールを実現するための実装方針を説明します。

pip 本体として PyPI のソース tarball `pip-26.3.1.tar.gz` を取得します。
`python-setup.ps1` はこの tarball を一時展開し、埋め込み Python の `._pth` に `src` を一時追加した状態で `python -m pip` を実行します。
`packages/pip-packages` には Python 初期設定用の `pip`、`setuptools`、`wheel`、`packaging`、`pytest`、追加ツールの `yamllint`、`mkdocs==1.6.1`、`mkdocs-material==9.8.3`、`markdown-callouts==0.4.0`、`mkdocs-awesome-nav==3.3.0`、`markitdown[all]==0.1.10`、`libclang==18.1.1`、およびそれぞれの依存 wheel を保存し、オフライン インストールに利用します。
MkDocs 関連の 4 パッケージは `PipInstall` コンポーネントとして共有 Python に導入します。`pymdown-extensions` と `watchdog` は推移的依存として取得・導入し、独立したコンポーネントにはしません。
pytest は埋め込み Python にプリインストールされるため、システム Python の環境には依存しません。

## 採用理由

この方式により、次の事項を両立できます。

- pip 本体の依存関係解決とインストール処理を pip 自身へ委譲可能
- インストール後も標準的な `python -m pip` をベースとして利用可能

## アーキテクチャ

```plantuml
@startuml オフライン pip インストールのアーキテクチャ
caption オフライン pip インストールのアーキテクチャ
package "packages フォルダー" {
  [pip-26.3.1.tar.gz]
  folder "pip-packages" {
    [pip-*.whl]
    [setuptools-*.whl]
    [wheel-*.whl]
    [packaging-*.whl]
    [pytest-*.whl]
    [yamllint-*.whl]
    [pathspec-*.whl]
    [PyYAML-*.whl]
    [libclang-*.whl]
  }
}

package "処理層" {
  [Get-Packages.ps1] as getpkg
  [python-setup.ps1] as pysetup
  folder "temp" {
    [pip-26.3.1/src]
  }
}

getpkg --> [pip-26.3.1.tar.gz] : ダウンロード
getpkg --> [pip-packages] : コアパッケージと追加ツールの wheel をダウンロード
pysetup --> [pip-26.3.1.tar.gz] : 一時展開
pysetup --> [pip-26.3.1/src] : `._pth` に一時追加
pysetup --> [pip-packages] : find-links 指定
@enduml
```

## 実装仕様

### packages.psd1

`get-pip` パッケージは、次の定義で `pip-26.3.1.tar.gz` を保持します。

```powershell
@{
    Name = "pip source tarball"
    ShortName = "get-pip"
    Version = "26.3.1"
    ArchivePattern = "^pip-\d+\.\d+\.\d+\.tar\.gz$"
    ExtractStrategy = "CopyToPackages"
    DownloadUrl = "https://files.pythonhosted.org/packages/a0/8b/08f444d34df3d628402a0ab6ba23de930808fe69f56f4a6cd25aecbf7609/pip-26.3.1.tar.gz"
    Hidden = $true
}
```

### Get-Packages.ps1

`Get-Packages.ps1` は次の処理を行います。

1. `pip-26.3.1.tar.gz` を `packages` にダウンロード
2. Python が利用可能であれば、`pip download --only-binary=:all: --no-cache-dir --python-version <ver> --implementation cp --platform win_amd64 pip==26.3.1 certifi==2026.10.23 setuptools wheel packaging pytest yamllint==1.38.0 pathspec pyyaml mkdocs==1.6.1 mkdocs-material==9.8.3 markdown-callouts==0.4.0 mkdocs-awesome-nav==3.3.0 "markitdown[all]==0.1.10" libclang==18.1.1` を一時ディレクトリへ実行し、検証後に `packages/pip-packages` をその内容で置き換える。`<ver>` は `packages.psd1` の Python `Version` フィールドから自動的に取得するため、Python バージョンを更新しても自動追従します。旧 ABI の wheel は置き換えにより残しません。`--no-cache-dir` を付けるのは、`PIP_CACHE_DIR` を devbin 同梱の pip と共有しており、バージョンの異なる pip が書いたキャッシュを読むと `Cache entry deserialization failed` の警告が出るためです

### python-setup.ps1

`python-setup.ps1` は次の処理を行います。

1. 埋め込み Python の `._pth` を更新し、`Lib\site-packages` と `import site` を有効化
2. `packages\pip-*.tar.gz` を検出
3. tarball を一時ディレクトリへ展開
4. 展開先の `pip-26.3.1\src` を埋め込み Python の `._pth` に一時追加
5. 共通のコアパッケージ一覧を使って `pip`、`setuptools`、`wheel`、`packaging`、`pytest` をインストール
6. オンライン時は追加で依存込み wheel を `packages/pip-packages` に保存
7. `._pth` と一時展開ディレクトリをクリーンアップ
8. pip を導入できなければ、終了コード 1 を返す。呼び出し元は、導入の失敗として扱う

実行コマンドは次の 2 系統です。

```bash
# オフライン
python -m pip install --no-index --find-links=packages/pip-packages pip==26.3.1 certifi==2026.10.23 setuptools wheel packaging pytest

# オンライン
python -m pip install pip==26.3.1 certifi==2026.10.23 setuptools wheel packaging pytest
```

## 動作フロー

### Get-Packages.ps1 実行フロー

```plantuml
@startuml Get-Packages.ps1 実行フロー
caption Get-Packages.ps1 実行フロー
actor User
participant "Get-Packages.ps1" as GetPkg
participant "PyPI (Internet)" as PyPI

User -> GetPkg: ダウンロード実行
GetPkg -> PyPI: pip-26.3.1.tar.gz をダウンロード
GetPkg -> GetPkg: packages/ に保存
GetPkg -> GetPkg: Python の有無を確認

alt Python が利用可能
    GetPkg -> PyPI: pip download で依存込み wheel を取得
    GetPkg -> GetPkg: packages/pip-packages/ に保存
    GetPkg --> User: 完了 (完全オフライン対応)
else Python が見つからない
    GetPkg --> User: tarball のみ保存\n(wheel は Setup-Bin.ps1 で取得)
end
@enduml
```

### オフライン環境でのインストールフロー

```plantuml
@startuml オフライン pip インストールフロー
caption オフライン pip インストールフロー
actor User
participant "Setup-Bin.ps1" as Setup
participant "python-setup.ps1" as PySetup
participant "pip-26.3.1.tar.gz" as PipSrc
participant "pip-26.3.1/src" as PipModule

User -> Setup: インストール実行
Setup -> Setup: Python を展開
Setup -> PySetup: PostSetupScript 実行
PySetup -> PipSrc: 一時展開
PySetup -> PySetup: `._pth` に pip source を一時追加
PySetup -> PipModule: python -m pip install\n(--no-index --find-links)
PipModule -> PipModule: packages/pip-packages/ から\nwheel を読み込み
PipModule --> PySetup: 完了
@enduml
```

### 初回オンライン実行フロー

```plantuml
@startuml 初回オンライン pip インストールフロー
caption 初回オンライン pip インストールフロー
actor User
participant "Setup-Bin.ps1" as Setup
participant "python-setup.ps1" as PySetup
participant "pip-26.3.1.tar.gz" as PipSrc
participant "pip-26.3.1/src" as PipModule
participant "PyPI (Internet)" as PyPI

User -> Setup: インストール実行
Setup -> Setup: Python を展開
Setup -> PySetup: PostSetupScript 実行
PySetup -> PipSrc: 一時展開
PySetup -> PySetup: `._pth` に pip source を一時追加
PySetup -> PipModule: python -m pip install
PipModule -> PyPI: コアパッケージ (pytestを含む) を\nダウンロード・インストール
PipModule --> PySetup: 完了
PySetup -> PyPI: pip download で依存込み wheel を取得
PySetup -> PySetup: wheel を packages/pip-packages/ に保存
@enduml
```

## 運用

### オフラインパッケージの準備

1. インターネット接続のある環境で `Get-Packages.ps1` を実行
2. `packages` フォルダーごとオフライン環境へコピー
3. オフライン環境で `Manage-Bin.cmd` を実行

Python が利用可能な環境では、`Get-Packages.ps1` 実行時点で wheel まで揃うため、そのまま完全オフライン導入に使用できます。

### 手動での wheel 取得

```bash
pip download --only-binary=:all: --python-version <ver> --implementation cp --platform win_amd64 pip==26.3.1 certifi==2026.10.23 setuptools wheel packaging pytest yamllint pyyaml libclang==18.1.1 --dest packages/pip-packages
```

`<ver>` には `packages.psd1` の Python バージョン (例: `3.14`) を指定してください。
`Get-Packages.ps1` はこの値を自動取得して渡します。
`--python-version` を省略すると、実行環境の Python バージョン向け wheel が取得され、devbin Python でのオフライン インストールが失敗する場合があります。
`Get-Packages.ps1` が wheel 取得に成功すると、`packages/pip-packages` は今回取得したファイルだけになります。取得に失敗した場合は既存の wheel を残します。

```text
packages/
+-- pip-packages/
|   +-- pip-26.3.1-py3-none-any.whl
|   +-- certifi-2026.10.23-py3-none-any.whl
|   +-- setuptools-*.whl
|   +-- wheel-*.whl
|   +-- packaging-*.whl
|   +-- pytest-*.whl
|   +-- iniconfig-*.whl
|   +-- pluggy-*.whl
|   +-- Pygments-*.whl
|   +-- colorama-*.whl
|   +-- yamllint-*.whl
|   +-- pathspec-*.whl
|   +-- PyYAML-*.whl
|   \-- libclang-18.1.1-py2.py3-none-win_amd64.whl
\-- pip-26.3.1.tar.gz
```

## pip パッケージの追加

pip 経由でインストールする新しいツールを追加する際は、`packages.psd1` に `ExtractStrategy = "PipInstall"` のエントリを追加します。

`PipPackage` に本体パッケージ名、`PipDependencies` にオフライン用に同時に取得・確認する依存パッケージ名を指定します。
`Get-Packages.ps1` はこれらの定義から `pip download` 対象を構築します。

`python-setup.ps1` は、`Get-PipWheelPackageNames -IncludeCorePackages` が返すコア パッケージをプリインストールします。
pytest のようにすべての devbin Python 環境へ導入するパッケージは、この一覧へ追加します。
個別に選択するツールは、`PipInstall` のエントリとして追加します。

## まとめ

本設計では、`Get-Packages.ps1` がソース tarball と依存関係を含めた wheel を準備し、`python-setup.ps1` は埋め込み Python の `._pth` を一時拡張して、pip と pytest を含むコア パッケージをインストールします。
pip パッケージ型の追加ツール (yamllint 等) は、`Devbin/Extract` の `PipInstall` 戦略が `packages/pip-packages` の wheel からインストールします。
これにより、完全オフライン環境で Python のテスト実行環境を導入できます。

## eMudhra 証明書問題への対応

pip は 26.3.1、certifi は 2026.10.23 に固定し、取得・キャッシュ検証・Python 初期設定で同じ版を使用します。旧版の wheel のみではオフライン導入条件を満たしません。pip 内蔵の certifi は独立した certifi の更新では置き換わらないため、pip のソース tarball も 26.3.1 に更新しています。

既存環境はパッケージ取得後にコンポーネント マネージャーで Python を更新してください。Python の初期設定で pip と certifi を導入します。既存の仮想環境は個別の更新が必要です。

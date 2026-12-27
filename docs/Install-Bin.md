# Development Tools Installation Guide

このガイドでは、開発ツールのインストール・アンインストール方法について説明します。

## インストール

### かんたんインストール (推奨)

1. このフォルダーをダウンロード フォルダーやデスクトップなどへ配置
2. `Manage-Bin.cmd` をダブルクリックして実行
3. 初回は既定のコンポーネントが選択済みのため、Enter キーで適用内容を確認し、Y キーで実行します

```cmd
Manage-Bin.cmd
```

VS Code、Visual Studio Build Tools、Visual C++ Runtime、GitHub Copilot CLI、Antigravity CLI、Claude Code CLI、Kiro CLI は既定値では選択されません。
必要な場合は Space キーで選択してから Enter キーを押してください。
すべて導入する場合は A キーで全選択します。

### メニューの体系と区切り

メニューは依存元を先に置き、次の体系順に表示します。

1. 基盤・ランタイム
2. パッケージ管理
3. C/C++・ビルド
4. 品質・計測
5. ドキュメント変換・生成
6. MkDocs
7. スライド・図版・メディア
8. 文書処理用ライブラリ
9. Git ホスティング・AI
10. システム・文字コード

体系名の区切り行は選択できません。上下キーとホイールは区切りを飛ばして移動し、区切りのクリックは無視します。
コンポーネント番号と選択件数には区切りを含めません。全選択・全解除や依存関係の連動選択はコンポーネントだけを対象にします。
体系は `packages.psd1` の `MenuGroup`、並び順は定義順で指定します。非表示の依存パッケージは区切りを生成しません。

### インストール内容

- **インストール先**: `C:\ProgramData\<ユーザー名>\devbin-win\bin`
- **PATH環境変数**: パッケージ定義に基づいて自動的にユーザー PATH に追加。低優先度指定の項目は既存 PATH の後段に配置
- **既存ツール保護**: システムに同じツールがある場合は既存を優先

### インストール後の確認

新しいコマンド プロンプトまたは PowerShell を開き、次のコマンドで確認します。

```cmd
node --version
pnpm --version
cmd /c ni --version
marp --version
mmdc --version
widdershins --version
pandoc --version
doxygen --version
java -version
plantuml --version
python --version
python3 --version
dotnet --version
pwsh -NoLogo -Command "$PSVersionTable.PSVersion"
git --version
code --version
cloc --version
rg --version
vswhere -?
clang-format --version
win_flex --version
win_bison --version
flex --version
bison --version
editorconfig-checker --version
gh --version
copilot --version
agy --version
claude --version
glab --version
```

PowerShell では `ni` が標準エイリアス (`New-Item`) と衝突します。
PowerShell で `@antfu/ni` の `ni` コマンドを使用する場合は、セッション内で `Remove-Item Alias:ni -Force` を実行してください。
`cmd /c ni` や Git Bash では、この衝突は発生しません。

## 操作ログ

`Manage-Bin.cmd` と `Setup-Bin.ps1` の Manage および Uninstall は、外部で Transcript を取得しなくても操作結果をファイルへ記録します。
保存先は導入先によらず `%ProgramData%\%USERNAME%\devbin-win\log` です。
既定の導入先では、`C:\ProgramData\<ユーザー名>\devbin-win\log\devbin-win-operation-yyyyMMdd-HHmmss.log` に保存されます。

`bin` を完全削除した場合でも、このログ ファイルは保持されます。
古いログは既定では保持します。完全アンインストール時に `-RemoveLogs` を指定すると、現在記録中のログを除いて削除します。
処理の開始時に、保存先パスを画面へ表示します。

## オフライン環境での npm インストール

Node.js/npm パッケージは、ShortName ごとに npm 自身のキャッシュを保存します。
オンライン環境で Node.js/npm が使用できる状態で、次のコマンドを実行してください。

```powershell
.\subscripts\Get-Packages.ps1
```

生成物は `packages\npm-packages\<ShortName>\` の次の構成です。

```text
npm-cache-manifest.json
cache\_cacache\...
```

`cache` は一時 prefix への `npm install -g` で作成したキャッシュで、保存前に、このキャッシュだけでオフライン導入を再現できることを確認しています。
`npm-cache-manifest.json` は、キャッシュが `packages.psd1` の定義 (本体、版、`NpmDependencies`) と一致するかを判定するために使用します。
`Manage-Bin.cmd` は、キャッシュが不足しているか定義と一致しない場合に限り `Get-Packages.ps1` の自動実行を試行します。
この処理ではネットワーク接続が発生するため、完全オフラインでの導入環境では事前にキャッシュを準備し、`packages\OFFLINE` を置いてください。

導入時は、`bin` を npm のグローバル prefix として `npm install -g --offline` を実行します。
パッケージは `bin\node_modules\<パッケージ>` に、コマンド shim は `bin` 直下に置かれ、アンインストールは `npm uninstall -g` で行います。
devbin-win の npm で利用者が `npm install -g`、`npm uninstall -g`、`npm update -g` を実行した場合も、`packages.psd1` に定義したパッケージであれば、次回の Manage-Bin 起動時に導入状態と版がメニューの表示へ反映されます。
反映されるのはメニューの表示のみであり、環境変数などは変更されません。Manage-Bin が設定する環境変数が必要な場合は、Manage-Bin から再インストールしてください。
別途インストールした Node.js の npm を使った場合は、その npm の prefix に導入されるため、devbin-win の管理対象にはなりません。

Marp CLI、Mermaid CLI、Puppeteer は Chromium をダウンロードせず、PATH、標準インストール先、および Windows の `App Paths` レジストリから既存の Microsoft Edge を自動検出して使用します。
Microsoft Edge が検出されない場合は、ブラウザーを必要とするコンポーネントの導入に失敗します。

## 完全オフラインモード

`packages` フォルダーに `OFFLINE` という空ファイルを置くと、完全オフラインモードになります。
中身は見ません。ファイルがあることだけを判定します。

このモードでは次のように動作します。

- 導入中の不足資材の自動取得を行わない。`Get-Packages.ps1` を明示実行した場合は取得する
- メニュー項目に対応する資材が `packages` に無い場合は非活性にし、状態列に `Unavailable` と表示する
- 導入済みの項目はアンインストールできる。再インストールはできない
- システムに同じツールがある `External` とは表示を分ける
- 初回導入時は、資材が `packages` にある項目を `DefaultChecked = $false` であってもチェック状態にする

オンライン環境で資材を揃えたあと、オフライン環境へコピーしてから `packages\OFFLINE` を置いてください。

1. オンライン環境で `Get-Packages.ps1` を実行
2. `packages` フォルダーを含むリポジトリ全体をコピー
3. オフライン環境の `packages` フォルダーへ空の `OFFLINE` を置く
4. `Manage-Bin.cmd` を実行
5. 新しいターミナルでコマンドを確認

## パッケージの補足

### ripgrep について

ripgrep は、ディレクトリを再帰的に正規表現で検索するツールです。コマンド名は `rg` です。
既定では `.gitignore` に従い、隠しファイルとバイナリを検索しません。すべてを対象にする場合は `rg -uuu` を使います。
公式の Windows x64 MSVC ビルドは PCRE2 を静的リンクしているため、`-P` が使えます。

ZIP のルートには `rg.exe` のほか、補完スクリプト (`complete`)、マニュアル (`doc`)、`COPYING`、`UNLICENSE`、`LICENSE-MIT` があります。
配置するのは `bin\rg.exe` だけです。`bin` 自体が PATH に入るため、追加の PATH は作りません。

設定ファイルは自動では読みません。`RIPGREP_CONFIG_PATH` が未設定なら、設定ファイルを参照せずに起動します。
この変数は設定しません。存在しないファイルを指すと `rg` はエラーで終了するためです。

- **用途**: ソースツリーの文字列検索
- **配置ファイル**: `bin\rg.exe`
- **バージョン**: 16.0.0
- **プロジェクト**: [BurntSushi/ripgrep](https://github.com/BurntSushi/ripgrep)

### cloc について

cloc はソースコードの空行・コメント行・コード行を数えるツールです。

- **用途**: リポジトリやディレクトリ単位のコード行数集計
- **配置場所**: `bin\cloc.exe`
- **バージョン**: 2.12
- **プロジェクト**: [AlDanial/cloc](https://github.com/AlDanial/cloc)

### vswhere について

vswhere は Visual Studio インスタンスを検出するための Microsoft 公式ツールです。

- **用途**: Visual Studio Build Tools (VSBT) の環境スクリプト (`Add-VSBT-Env-*.ps1`) で使用
- **配置場所**: `bin\vswhere.exe`
- **バージョン**: 3.1.7
- **プロジェクト**: [microsoft/vswhere](https://github.com/microsoft/vswhere)

### clang-format について

clang-format はソースコードを自動整形する LLVM ツールです。`git-clang-format` で Git との連携が可能です。

- **用途**: C/C++/Java/JavaScript 等のコード整形、Git コミット前の自動整形 (`git-clang-format`)
- **配置ファイル**: `bin\clang-format.exe`、`bin\git-clang-format`、`bin\git-clang-format.bat`
- **バージョン**: 23.1.7
- **プロジェクト**: [llvm/llvm-project](https://github.com/llvm/llvm-project)

### libclang について

libclang は Clang の Python バインディング (`clang.cindex`) と、同梱の `libclang.dll` です。
LLVM 一式を置かずに、共有 Python から Clang の構文木を扱います。

- **用途**: Python から Clang のインデックス API (`clang.cindex`) を使う
- **配置ファイル**: `bin\python3\Lib\site-packages\clang\native\libclang.dll`
- **バージョン**: 18.1.1
- **プロジェクト**: [sighingnow/libclang](https://github.com/sighingnow/libclang)
- **配布元**: [PyPI libclang 18.1.1](https://pypi.org/project/libclang/18.1.1/)

導入後は `python -c "import clang.cindex"` で読み込めます。
検索先はパッケージ内の `native` ディレクトリです。別の `libclang.dll` を使う場合は、環境変数 `LIBCLANG_LIBRARY_PATH` で上書きできます。

### NASM について

NASM は x86 と x86-64 向けのアセンブラです。同じ ZIP に逆アセンブラ `ndisasm.exe` が含まれます。

- **用途**: アセンブリソースのアセンブルと、バイナリの逆アセンブル
- **配置ファイル**: `bin\nasm.exe`、`bin\ndisasm.exe`
- **バージョン**: 3.02
- **プロジェクト**: [NASM](https://www.nasm.us/)

### Strawberry Perl について

Strawberry Perl は Windows 向けの Perl です。
PowerShell で `strawberry-perl -MConfig -e 'print $Config{osname}'` を実行した結果は `MSWin32` です。
PowerShell の二重引用符では `$Config` が PowerShell の変数として展開されるため、単一引用符で囲みます。
Git 付属の Perl (`msys`) では動かない Windows 向けのビルド スクリプトに使用します。
OpenSSL の Configure が例です。

`perl\bin\perl.exe` を `strawberry-perl.exe` に改名し、`perl\bin` を PATH の後段へ追加します。
`perl` で起動するものは変わりません。
Git 付属の Perl を前提とするシェル スクリプトが、改行コードやパスの扱いの異なる Strawberry Perl を起動しないようにするためです。
`perl.exe` は同じディレクトリの `perl5xx.dll` を読み込むため、実行ファイルだけを別の場所へ移せません。
導入後に、標準モジュールだけで動く構成へ絞ります (約 986 MB から約 72 MB)。
CPAN モジュールを C からビルドするための gcc などのツール一式 (`c`)、標準以外の CPAN モジュール (`perl\vendor`)、`portable.perl`、`portableshell.bat` を削除します。
`portable.perl` があると起動時に `perl\vendor` のモジュールを読み込むため、一緒に削除します。
`perl\bin` には Perl の DLL と gcc の実行時 DLL が同梱されているため、`c` が無くても起動します。
ライセンス文書 (`licenses`) は残します。
このため、C で書かれた CPAN モジュールの追加はできません。
`perl\bin` 内の補助スクリプト (`.bat` / `.cmd` / `.pl` / 拡張子なし) も削除します。
改名前の `perl` や削除済みのモジュールを呼び出す `cpanm`・`mojo`・`pkg-config` などを PATH に残さないためです。
実行ファイル (`.exe`) と DLL は保持します。

- **用途**: Windows 向けの Perl を必要とするビルド スクリプトの実行
- **配置場所**: `bin\strawberry-perl`
- **コマンド**: `strawberry-perl` (`bin\strawberry-perl\perl\bin\strawberry-perl.exe`)
- **バージョン**: 5.42.3.2
- **プロジェクト**: [Strawberry Perl](https://strawberryperl.com/)

### WinFlexBison について

WinFlexBison は Flex と GNU Bison の Windows 移植版です。
字句解析器 (lexer) および構文解析器 (parser) の生成に使用します。

- **用途**: `flex` / `bison` による字句解析器と構文解析器の生成
- **配置場所**: `bin\winflexbison`
- **コマンド**: `win_flex.exe`、`win_bison.exe`。同じディレクトリへ `flex.exe` と `bison.exe` の別名コピーを配置します
- **バージョン**: 2.5.26 (bison 3.8.2、flex 2.6.4)
- **プロジェクト**: [lexxmark/winflexbison](https://github.com/lexxmark/winflexbison)

### editorconfig-checker について

editorconfig-checker は `.editorconfig` の定義に対してファイルのフォーマットを検証するツールです。

- **用途**: `.editorconfig` ルールへの準拠チェック (インデント、改行コード、末尾空白など)
- **配置ファイル**: `bin\editorconfig-checker.exe`
- **バージョン**: 4.1.0
- **プロジェクト**: [editorconfig-checker/editorconfig-checker](https://github.com/editorconfig-checker/editorconfig-checker)

### gh について

gh は GitHub の Issue・Pull Request・リリース等をコマンドラインから操作する公式 CLI です。

- **用途**: GitHub の Issue/PR/Release 操作、ワークフロー実行
- **配置ファイル**: `bin\gh.exe`
- **バージョン**: 2.108.0
- **プロジェクト**: [cli/cli](https://github.com/cli/cli)

### Copilot CLI について

GitHub Copilot CLI は、ターミナルから GitHub Copilot を利用するための公式 CLI です。

- **用途**: ターミナル上でのコード調査、編集、デバッグ、GitHub 操作
- **配置ファイル**: `bin\copilot.exe`
- **バージョン**: 1.0.129 (初回導入時。導入後は自己更新する)
- **プロジェクト**: [github/copilot-cli](https://github.com/github/copilot-cli)
- **前提条件**: PowerShell 6 以上、GitHub Copilot の有効な契約

Copilot CLI は既定値では選択されていません。
コンポーネント マネージャーで選択して導入し、初回起動時に `copilot login` または CLI 内の `/login` で認証してください。
システムに devbin-win 外の `copilot.exe` が存在する場合、コンポーネント マネージャーでは `External` と表示して導入を無効化し、既存の Copilot CLI を優先します。

導入後は Copilot CLI 自身が `bin\copilot.exe` を新しい版に入れ替えます。
このため、packages フォルダーの版が新しくなっても、コンポーネント マネージャーは `Updateable` と表示しません。
packages フォルダーの版で入れ直したい場合は、メニューで再インストールを選択してください。
自己更新時に作られる `copilot.exe.old-*` は、アンインストール時と再インストール時に削除します。

### agy について

agy は、ターミナルから Google Antigravity のエージェントを利用するための公式 CLI (Antigravity CLI) です。

- **用途**: ターミナル上でのコード調査、編集、コマンド実行
- **配置ファイル**: `bin\agy.exe`
- **バージョン**: 1.6.4 (初回導入時。導入後は自己更新する)
- **プロジェクト**: [google-antigravity/antigravity-cli](https://github.com/google-antigravity/antigravity-cli)
- **前提条件**: Google アカウント、または Gemini API キー

Antigravity CLI は既定値では選択されていません。
コンポーネント マネージャーで選択して導入し、初回起動時にブラウザーで Google アカウントにサインインしてください。
システムに devbin-win 外の `agy.exe` が存在する場合、コンポーネント マネージャーでは `External` と表示して導入を無効化し、既存の Antigravity CLI を優先します。
API キーで利用する場合は、`~/.gemini/antigravity-cli/settings.json` の `modelProvider` を `gemini` にし、環境変数 `GEMINI_API_KEY` を設定します。

公式インストーラーは `agy install` を実行してユーザー PATH とシェル設定を変更しますが、devbin-win では実行しません。
導入後は Antigravity CLI 自身が `bin\agy.exe` を新しい版に入れ替えます。`agy update` で手動更新もできます。
このため、packages フォルダーの版が新しくなっても、コンポーネント マネージャーは `Updateable` と表示しません。
packages フォルダーの版で入れ直したい場合は、メニューで再インストールを選択してください。
自己更新時に作られる `agy.exe.<数値>.old` は、アンインストール時と再インストール時に削除します。

### claude について

claude は、ターミナルから Claude を利用するための Anthropic 公式 CLI (Claude Code) です。

- **用途**: ターミナル上でのコード調査、編集、コマンド実行
- **配置ファイル**: `%HOME%\.local\bin\claude.exe` (既定では `%ProgramData%\%USERNAME%\devbin-win\data\.local\bin\claude.exe`)
- **バージョン**: 2.1.353 (初回導入時。導入後は自己更新する)
- **ドキュメント**: [Set up Claude Code](https://code.claude.com/docs/en/setup)
- **前提条件**: Claude の契約 (Pro / Max / Team / Enterprise) または Claude Console のアカウント

Claude Code CLI は既定値では選択されていません。
コンポーネント マネージャーで選択して導入し、初回起動時にブラウザーでサインインしてください。

devbin-win は、公式インストーラー (`install.ps1`) と同じ手順を支援します。
packages フォルダーの `claude.exe` を一時フォルダーへ複製し、`claude install <版>` を実行して、公式の既定の導入先へ導入します。
Claude Code は導入先を HOME 基準で決めるため、devbin-win が HOME を `data` に設定している場合は `data\.local\bin` に起動用の `claude.exe`、`data\.local\share\claude\versions` に本体の各版が置かれます。
devbin-win はこの `.local\bin` をユーザー PATH に追加し、`bin` には配置しません。
`claude install` が版をネットワークから取得するかは確認できていないため、オフライン環境では導入に失敗する可能性があります。

導入後は Claude Code 自身が `.local\bin\claude.exe` を新しい版に入れ替えます。`claude update` で手動更新もできます。
このため、packages フォルダーの版が新しくなっても、コンポーネント マネージャーは `Updateable` と表示しません。
packages フォルダーの版で入れ直したい場合は、メニューで再インストールを選択してください。
アンインストール時は、公式のアンインストール手順と同じく `.local\bin\claude.exe` と `.local\share\claude\versions` 内の各版を削除します。設定 (`.claude`、`.claude.json`) は残します。

Claude Code の設定は、HOME ではなく Windows のユーザー プロファイル (`%USERPROFILE%\.claude`) に作られます (テスト環境で確認)。
そこで devbin-win は、`claude install` を実行する前に環境変数 `CLAUDE_CONFIG_DIR` を `%ProgramData%\%USERNAME%\devbin-win\data\.claude` に設定し、導入時の最初の書き込みから data に保存させます。
`CLAUDE_CONFIG_DIR` が設定済みの場合は、その値を利用者の設定として尊重し、変更しません。
導入前に開いていた端末にはこの変数が反映されないため、導入後は新しい端末を開いてから `claude` を起動してください。
既存の `%USERPROFILE%\.claude` の内容は移さないため、引き継ぐ場合は手動でコピーしてください。
`.claude.json` がこの変数で一緒に移るかは、公式ドキュメントに記載がありません。

公式インストーラーで同じ導入先へ導入済み (devbin-win の登録が無い) の場合は、コンポーネント マネージャーで `External` と表示して導入を無効化し、その PATH は変更しません。`Legacy` は devbin-win の `bin` の中にだけ適用します。
HOME 以外の場所 (`%USERPROFILE%\.local\bin` など) にある `claude.exe` や npm で導入した `claude` が PATH 上に見つかった場合は、`External` と表示して導入を無効化し、既存の Claude Code CLI を優先します。

### glab について

glab は GitLab の Issue・Merge Request・CI/CD パイプライン等をコマンドラインから操作する公式 CLI です。

- **用途**: GitLab の Issue/MR/Pipeline 操作
- **配置ファイル**: `bin\glab.exe`
- **バージョン**: 1.140.0
- **プロジェクト**: [gitlab-org/cli](https://gitlab.com/gitlab-org/cli)

## 導入済みの環境の更新

2026 年 12 月 26 日以降の版へ更新する時は、完全アンインストールをしてから導入し直します。

1. 導入済みの版の `Manage-Bin.cmd` を起動し、導入しているコンポーネントを控える
2. Kiro CLI と Claude Code CLI も新しい版に入れ直す場合は、チェックを外して適用し、個別にアンインストールする
3. `U` キーで完全アンインストールを実行する。設定を引き継ぐ場合は、`data` の削除を求められた時に `N` を選ぶ
4. 新しい版の `Manage-Bin.cmd` を起動し、必要なコンポーネントを選択して導入する

手順 2 が必要なのは、この 2 つの本体が `bin` の外にあり、完全アンインストールでは残ることがあるためです。残った場合は `External` と表示され、新しい版の導入が無効になります。

メニューの再インストールだけで更新しないのは、次の部品が古い版のまま残るためです。

- 置き換えた部品: `mingw64-gcc-libs` は、`mingw64-libgcc` などの 5 つと `mingw64-libwinpthread` に置き換えました。古い DLL があると新しい部品は導入済みとみなされ、導入されません。
- 依存部品: `mingw64-libiconv` などのメニューに表示しない部品は、依存元の GNU Make や iconv を再インストールしても更新されません。

完全アンインストールは `bin` を導入の記録ごと削除するため、これらの部品も残りません。
新しい版のメニューで個別にアンインストールしても、定義から除いた `mingw64-gcc-libs` は削除されません。

## アンインストール

### かんたんアンインストール (完全削除)

インストールの途中失敗やバージョン更新時の移行不良から復帰するための完全削除手順です。
マニフェストやパッケージ定義は参照せず、対象フォルダーと該当フォルダーを参照している設定を機械的に削除します。
`bin` フォルダーが既に存在しない状態であっても実行できます。

1. `Manage-Bin.cmd` をダブルクリックして実行
2. コンポーネント マネージャーで `U` を押す
3. 確認プロンプトで `Y` を押す (Enter は不要。既定はキャンセル)

PowerShell から直接実行する場合は、対象を明示します。

```powershell
.\subscripts\Setup-Bin.ps1 -Uninstall -InstallDir "$env:ProgramData\$env:USERNAME\devbin-win\bin"
```

`-Force` パラメーターを指定すると、確認プロンプトの表示を省略します。

### アンインストール内容

まず、設定値が `bin` 配下を参照しているユーザー PATH、ユーザー環境変数、HKCU フォント登録、Windows Terminal プロファイル、および vswhere の `installationPath` を機械的に削除します。次に、対象ルート `C:\ProgramData\<ユーザー名>\devbin-win` の `bin` をフォルダーごと完全削除します。その後、`-RemoveData` / `-RemoveLogs` の選択に従って同じルート配下の `data` / `log` をクリーンアップします。`bin` の削除に失敗しても、指定された `data` / `log` のクリーンアップを続行します。`-RemoveData` 指定時は、data の削除に失敗しても、その配下を参照するユーザー環境変数・PATH を解除します。削除失敗は失敗として報告し、`bin` が残った場合は OS 再起動後に改めて完全アンインストールを試行するよう案内します。メニューから実行した場合も、案内を確認して終了します。
MinGW 用 Windows Terminal プロファイルはパスを含まないため、固定 GUID をキーとして削除します。

環境変数はセミコロン (`;`) 区切りのエントリ単位で除去します。
対象ルート配下を参照するエントリのみを取り除き、他のエントリが残る環境変数については該当エントリを除いた値を維持します。
すべてのエントリが対象となった環境変数は、環境変数自体を削除します。

削除できる対象は `C:\ProgramData\<ユーザー名>\devbin-win` に限定されています。
`-InstallDir` に他の場所を指定した場合は、いかなるファイルも削除せずに処理を拒絶します。
この制限は、リポジトリや展開された配布フォルダーの誤削除を防止するために設けています。

`%ProgramData%\%USERNAME%\devbin-win\data` と `log` は既定では保持します。実行前にそれぞれの削除を選択できます。CLI では `-RemoveData` / `-RemoveLogs` で指定します。`-Force` 単独では両方を保持します。data 削除時はその配下を参照するユーザー環境変数・PATH も解除します。`-RemoveLogs` を指定しても、`log` フォルダーと記録中の完全アンインストールログは残ります。`bin` / `data` / `log` またはその祖先・内部に再解析ポイントがある場合は、リンク先への誤削除を防ぐため処理を拒否します。

設定の保存先と例外は [ユーザー設定・データの保存先](user-storage.md) を参照してください。
値がパスではない環境変数 (`DOTNET_CLI_TELEMETRY_OPTOUT` など) や、Microsoft Edge を参照する `BROWSER_PATH` も削除しません。

個別コンポーネントの削除は、同一の `Manage-Bin.cmd` から行います。
個別コンポーネントの削除・再インストールでは、`data\vscode` を保持します。VS Code の個別削除では `VSCODE_PORTABLE` を解除します。

## 既存ツールとの共存

インストール時に既存のツールが検出された場合の動作は次のとおりです。

### Java

- システムに `java.exe` が存在する場合、Microsoft JDK への PATH は追加されません
- 既存の Java インストールが優先されます

### Python

- システムに有効な `python.exe` が存在する場合、Python 3.14 への PATH は追加されません
- Windows Store の Python プロキシ (実際にはインストールされていない) は無視され、Python 3.14 がインストールされます
- 有効な Python インストールが検出された場合は既存のインストールが優先されます

### .NET SDK

- システムに `dotnet.exe` が存在する場合、.NET SDK への PATH は追加されません
- 既存の .NET SDK インストールが優先されます

### Go

- システムに devbin-win 外の `go.exe` が存在する場合、コンポーネント マネージャーでは `External` と表示して導入を無効化し、既存の Go を優先します
- ユーザー環境変数 `GOTOOLCHAIN=local` を設定します。`go.mod` が導入済みの版より新しい版を要求した場合、ツールチェーンを自動でダウンロードせず、エラーで停止します
- `GOPATH` と `GOCACHE` が未設定の場合、`data\go` と `data\go-build` に設定します。詳細については、[ユーザー設定・データの保存先](./user-storage.md) を参照してください
- C コンパイラー (gcc) は含みません。Go は C コンパイラーが見つからない場合に cgo を無効にするため、cgo を使うパッケージのビルドと `go test -race` は使用できません
- Go 本体と標準ライブラリだけを使うビルドは、オフラインで動作します。外部モジュールを使うプロジェクトは、次のいずれかの方法でモジュールを用意してください
    - プロジェクトで `go mod vendor` を実行し、依存モジュールをリポジトリに含める
    - オンライン環境で `go mod download` を実行し、`GOPATH\pkg\mod\cache\download` をオフライン環境へコピーして、`GOPROXY=file:///<コピー先>` を設定する
- `go build` が取得するモジュールは、ビルド対象のプラットフォームに必要なものだけです。`GOOS` を変えてクロスビルドする場合は、オンラインのうちに引数なしの `go mod download` を実行し、すべてのプラットフォームのモジュールを取得してください
- `go mod download all` は使用しないでください。ビルドに不要なモジュールまで取得し、そのハッシュを `go.sum` に追加するため、プロジェクトに差分が生じます

### PowerShell 7

- PowerShell 7.6.11 x64 ZIP を `bin\pwsh` に展開し、`pwsh` コマンドを提供します
- ユーザー環境変数 `POWERSHELL_TELEMETRY_OPTOUT=1` を設定し、PowerShell のテレメトリを無効化します
- Windows PowerShell 5.1 は置き換えず、並行して利用できます
- システムに devbin-win 外の `pwsh.exe` が存在する場合、コンポーネント マネージャーでは `External` と表示して導入を無効化し、既存の PowerShell 7 を優先します

### Visual C++ Runtime

- `VC_redist.x64.exe` は実行せず、添付された MSI を `msiexec /a` で展開して、`msvcp140.dll` や `vcruntime140.dll` などの DLL を `bin` 直下へ配置します。システム ディレクトリとレジストリは変更しません
- システムに Visual C++ 再頒布可能パッケージが導入済み (System32 に `msvcp140.dll`、`msvcp140_1.dll`、`vcruntime140.dll`、`vcruntime140_1.dll` がすべてある) の場合、コンポーネント マネージャーでは `External` と表示して導入を無効化し、システムの DLL を優先します
- Kiro CLI はこのコンポーネントに依存します。`External` の場合は、Visual C++ Runtime を選択せずに Kiro CLI だけを導入できます。`External` でない場合は、Kiro CLI と一緒に選択してください
- `bin` はユーザー PATH にあるため、システムに Visual C++ ランタイムが無い PC では、導入後に起動した他のプログラム (例: Microsoft Edge) も `bin` の DLL を読み込むことがあります (Windows の DLL の探索順序が、プログラムのフォルダー、System32、PATH の順であるため)。この場合、DLL が使用中のため、アンインストールや完全アンインストールで DLL を削除できないことがあります。完全アンインストールは OS の再起動を案内するので、再起動した後に改めて完全アンインストールを実行してください

### Kiro CLI

- 公式インストーラー (`install.ps1`) と同じく、MSI を `msiexec /i` でユーザー単位にインストールします。導入先は `%LOCALAPPDATA%\Kiro-Cli` で、管理者権限は不要です
- 製品登録 (「インストールされているアプリ」の Kiro CLI) と、ユーザー PATH への `%LOCALAPPDATA%\Kiro-Cli\` の追加は MSI が行います。`kiro-cli update` による自己更新も同じ導入先を更新します
- アンインストールと再インストールでは、`msiexec /x` で製品を削除します。自己更新で新しい版になっていても、再インストールで packages の版に戻せます。`%LOCALAPPDATA%\Kiro-Cli` の実行時データ (`data.sqlite3` など) は残ります
- 公式インストーラーで導入済みの場合など、devbin-win の登録が無い `kiro-cli.exe` がある場合は、`%LOCALAPPDATA%\Kiro-Cli` にあっても `External` と表示して導入を無効化します
- devbin-win で導入した後に「インストールされているアプリ」(プログラムの追加と削除) からアンインストールすると、`Broken` と表示します。チェックを外して適用すると登録だけを解除し、チェックしたまま適用すると再インストールします
- 完全アンインストールは `bin` を対象とするため、Kiro CLI は残します。devbin-win の配下には Kiro CLI の永続ファイルが無いためです。残った Kiro CLI は、以後 `External` と表示します。Visual C++ ランタイムをシステムに持たない PC では、Visual C++ Runtime を導入し直すまで Kiro CLI は起動しません

### Git

- 表示名は導入形態によらず `Git` です。devbin-win が導入する配布物は Git for Windows のポータブル版です
- システムに devbin-win 外の `git.exe` が存在する場合、コンポーネント マネージャーでは `External` と表示して導入を無効化し、既存の Git を優先します
- インストール後に `core.editor`、`http.sslBackend`、`core.autocrlf` のうち未設定の項目を設定します。詳細については、[Update-Git-Config](./Update-Git-Config.md) を参照してください

### VS Code

- システムに `code.cmd` が存在する場合、VS Code への PATH は追加されません
- 既存の VS Code インストールが優先されます

### FFmpeg

- システムに `ffmpeg.exe` が存在する場合、FFmpeg への PATH は追加されません
- 既存の FFmpeg インストールが優先されます

### Inkscape

- システムに `inkscape.exe` が存在する場合、Inkscape への PATH は追加されません
- 既存の Inkscape インストールが優先されます
- devbin-win の Inkscape は低優先度の PATH 項目として扱われ、既存の Python より後ろに配置されます
- これにより、Inkscape に同梱された `python.exe` が `python` コマンドとして優先実行される事態を防止しています

### その他のツール

- Node.js、Pandoc、Doxygen、PlantUML、cloc、ripgrep、vswhere などは常に PATH に追加されます

## オフライン環境での pip インストール

完全オフライン環境での pip インストールに対応しています。

### 自動対応の仕組み

`Get-Packages.ps1` の実行により、pip のソース tarball および pip インストールに必要な wheel ファイルが自動的に準備されます。

#### Python がインストール済みの環境

1. `Get-Packages.ps1` を実行すると、pip、setuptools、wheel、packaging、pytest とその依存パッケージの wheel ファイルが `packages\pip-packages` に自動ダウンロードされます
2. その後、オフライン環境に移行しても `Manage-Bin.cmd` で pip と pytest が正常にインストールされます

#### Python が未インストールの環境

1. `Get-Packages.ps1` 実行時は wheel ファイルのダウンロードをスキップします (Python がインストールされていないため)
2. `Manage-Bin.cmd` で Python をインストールします
3. 初回インストール時にオンライン接続があれば、wheel ファイルを自動的に `packages\pip-packages` に保存します
4. 次回以降はオフラインでも pip インストールが可能になります

### オフライン環境への移行手順

インターネット接続のある環境で次の手順を実行してください。

1. `Get-Packages.ps1` を実行して、全パッケージと wheel ファイルをダウンロード
2. リポジトリ全体 (特に `packages` フォルダー) をオフライン環境にコピー
3. `packages\OFFLINE` を置く
4. オフライン環境で `Manage-Bin.cmd` を実行

これにより、完全オフライン環境でも pip とプリインストール対象の pytest を含む全ツールがインストールされます。
Python 導入後は、`python -m pytest` でテストを実行できます。

詳細な設計や内部動作については、[offline-pip-design.md](./offline-pip-design.md) を参照してください。

## コンポーネント マネージャー

個別のコンポーネントを選択してインストール/アンインストール/更新できます。

### 起動方法

```cmd
Manage-Bin.cmd
```

### メニュー操作

起動すると番号付きの一覧が表示されます。
`[X]` がインストール済み、`[ ]` が未インストールです。

Space キーで選択状態を切り替えます。
未インストール項目は `[ ] <-> [X]`、インストール済み項目は `[X] -> [ ] -> [R] -> [X]` の順で切り替わります。
`cmd.exe` および `powershell.exe` の標準コンソールでは、一覧上にマウス カーソルを置いた状態でホイール スクロールも使用できます。行を左クリックするとカーソルが移動し、現在の選択行をもう一度クリックすると選択状態が切り替わります。

```text
  #  コンポーネント          版                   状態          依存
 --- ---------------------- -------------------- ------------- ------------------
  1  [X] Node.js            26.15.1              Installed     -
  2  [R] Git                2.56.0.4 -> 2.56.1.2 Updateable    -
  6  [X] Microsoft JDK      25.0.5.1             Installed     -
  8  [ ] PlantUML           1.2026.10            Not Installed -> jdk
 13  [X] GNU Make           4.4.1-7              Installed     (auto: libwinpthread, libgcc, ...)
```

版の列は、未インストールの項目では導入される版、インストール済みの項目では導入されている版を示します。
更新可能な項目では「導入されている版 -> 導入される版」を示します。
GitHub Copilot CLI のように自己更新するツールと、`External` (devbin-win 外部に導入済み) の項目は、メニューを開いた時点の実行ファイルまたはフォント ファイルから版を読み取って表示します。
版を読み取れない場合、`External` の項目の版は空欄になります。

キー操作:

| キー | 動作 |
|---|---|
| ↑↓ / Wheel | 項目の移動 |
| 左クリック | 項目へ移動。現在の選択行をクリックすると選択状態を切り替え |
| Space | 選択状態の切り替え |
| A | 全選択 |
| N | 全解除 |
| Enter | 差分を確認して適用 |
| U | 完全アンインストール (対象フォルダーと該当フォルダーを参照している設定を削除して終了) |
| Q / Esc | 終了 |

### 依存関係の自動処理

依存コンポーネントが未インストールの場合は、確認後に自動インストールされます。
依存元コンポーネントが存在する状態でアンインストールを試行した場合は、警告が表示されます。

### Broken の項目の扱い

`Broken` は、devbin-win の登録 (マニフェスト) があるのに実体のファイルが見つからない状態です。
チェックしたまま適用すると再インストールして修復します。
チェックを外して適用すると、ファイルは変更せず、登録だけを解除します (確認画面では「登録の解除」と表示します)。
devbin-win の外 (例: 「インストールされているアプリ」) でアンインストールした項目は、チェックを外して適用すると表示が整理されます。

個別インストール時に必要なアーカイブが `packages` フォルダーに存在しない場合は、選択したコンポーネントおよび不足している依存コンポーネントのみを自動ダウンロードします。

### 既存インストールからの移行

マニフェストが存在しない既存インストール環境で `Manage-Bin.cmd` を起動した場合、現在のインストール状態を自動検出してマニフェストを生成します。
マニフェスト生成後は、コンポーネント単位の個別管理が可能になります。

## 高度な使用方法

### Setup-Bin.ps1 直接実行

より詳細な制御が必要な場合は、PowerShell スクリプトを直接実行できます。

```powershell
# 対話型コンポーネント マネージャー
.\subscripts\Setup-Bin.ps1 -Manage

# カスタムインストール先
.\subscripts\Setup-Bin.ps1 -Manage -InstallDir "C:\MyTools"

# 完全アンインストール (フォルダーと該当フォルダーを参照している設定を削除)
.\subscripts\Setup-Bin.ps1 -Uninstall -InstallDir "$env:ProgramData\$env:USERNAME\devbin-win\bin"
```

一括導入専用のモード (`-Extract` / `-Install`) は廃止されました。
全コンポーネントを導入する場合は、コンポーネント マネージャーで全選択を実行してください。

### 利用可能なオプション

```powershell
# 利用方法を表示
.\subscripts\Setup-Bin.ps1
```

## トラブルシューティング

### PowerShell 実行ポリシーエラー

`Manage-Bin.cmd` は `-ExecutionPolicy Bypass` を使用して起動するため、通常は問題ありません。

### 管理者権限エラー

`C:\ProgramData` は一般ユーザーに対しても書き込み権限が付与されているため、管理者権限は不要です。

### PATH が反映されない

新しいコマンド プロンプトまたは PowerShell を開いてください。

## Git Bash プロファイル管理

`git` パッケージをコンポーネント マネージャーからインストールまたはアンインストールすると、Windows Terminal の Git Bash および MinGW プロファイルが自動的に同期されます。
Windows Terminal が未導入の場合は、警告のみを表示して処理を継続します。

### Git Bash プロファイルをインストール

```cmd
Install-GitBash-Profile.cmd
```

### Git Bash プロファイルをアンインストール

```cmd
Uninstall-GitBash-Profile.cmd
```

詳細については、`Update-GitBash-Profile.md` を参照してください。

## MinGW ツール

Git に同梱されている MinGW ツール (awk, diff など) は、他のコマンドとの衝突を防止するため、既定値では PATH に追加されません。
必要に応じて、次のスクリプトを使用して有効化または無効化を行ってください。
Windows Terminal の `Windows PowerShell (w/MinGW)` プロファイルも、`git` パッケージのインストールおよびアンインストールに連動して自動更新されます。

### MinGW PATH の追加

現在のセッションで MinGW ツールを有効化します。
`git.exe` のあるフォルダー (Git の版により `git\ucrt64\bin` または `git\mingw64\bin`) と `git\usr\bin` を、PATH の末尾に追加します。
`bash`、`git`、`sh` だけがある `git\bin` は、PATH の先頭に置きます。`make` が、WSL の `bash.exe` ではなく Git の `bash.exe` を使うようにするためです。別の Git を導入済みの場合も、このセッションでは devbin-win の `git` が優先されます。

末尾に追加するため、`tar`、`find`、`sort`、`curl` など、Windows にも同じ名前のコマンドがある場合は Windows 標準が優先されます。`awk`、`diff`、`grep` など、Windows にないコマンドは Git 同梱のものが使われます。
GNU の `tar` は、`C:\...` の `C` をリモート ホスト名とみなして失敗します。この追加順は、その問題を避けるためのものです。

**コマンドプロンプト:**

```cmd
Add-MinGW-Path.cmd
```

**PowerShell:**

```powershell
.\Add-MinGW-Path.ps1
```

### MinGW PATH の削除

現在のセッションで MinGW ツールを無効化します。

**コマンドプロンプト:**

```cmd
Remove-MinGW-Path.cmd
```

**PowerShell:**

```powershell
.\Remove-MinGW-Path.ps1
```

### 注意事項

- これらのスクリプトによる設定は、実行したセッション内でのみ有効です。新しいターミナルを開く際は、再度実行してください。
- `git\bin` 以外で、既に PATH にあるフォルダーは、位置を変えません。`git\usr\bin` が `C:\WINDOWS\system32` より前にある場合は、GNU のコマンドが優先されたままになります。
- GNU の `find` や `sort` を使うシェル スクリプトは、`git\bin\bash.exe` から起動してください。このときは、bash の中で GNU のコマンドが優先されます。`git\usr\bin\bash.exe` を直接起動すると、bash の中でも Windows 標準が優先されます。
- `make` は、`"`、`*`、`|` などの記号を含まない 1 行のコマンドを、bash を通さずに起動します。このときは Windows 標準の `find` や `sort` が使われ、`$(shell find . -name '*.c')` は、`make` がエラーで止まらないまま空になります (単引用符の中の記号は、記号として扱われません)。GNU のコマンドを使うには、`$(shell find . -name "*.c")` のように二重引用符で囲むか、makefile に `.SHELLFLAGS := -e -c` を加えて、常に bash を通します。
- `Remove-MinGW-Path` は、末尾に追加したフォルダーだけを取り除きます。`git\bin` は、通常はユーザー PATH に含まれているため、先頭に残ります。
- ユーザー環境変数 PATH に devbin-win の `git\usr\bin` が残っている場合は、いずれかのパッケージをインストール、再インストール、またはアンインストールしたときに取り除かれます。別に導入した Git のフォルダーは変更しません。
- `.cmd` は、PATH が 7,000 文字を大きく超えると、cmd.exe の行の長さの上限により正しく動作しません。その場合は PowerShell 版を使ってください。
- `.cmd` は CRLF である必要があります。LF のみの `Add-MinGW-Path.cmd` / `Remove-MinGW-Path.cmd` がインストール済みの場合は、リポジトリを更新して CRLF で取り出し直したうえで `git` パッケージを再インストールしてください。`Add-VSBT-Env-*.cmd` も LF で生成済みの場合は、`Setup-VSBT.ps1` を再実行して再生成してください。

### テレメトリ設定

PowerShell、.NET SDK、GitHub CLI、GitLab CLI の導入時に、それぞれユーザー環境変数 `POWERSHELL_TELEMETRY_OPTOUT=1`、`DOTNET_CLI_TELEMETRY_OPTOUT=1`、`GH_TELEMETRY=false`、`GLAB_SEND_TELEMETRY=false` を設定します。環境変数は新しく起動するプロセスに反映され、同じユーザーの外部インストールにも影響します。既に導入済みのコンポーネントには、再インストール時に適用されます。個別アンインストール時は、値が導入時の値と一致する場合に削除します。

VS Code については [ポータブル版の説明](vscode-portable.md) を参照してください。GitHub Copilot CLI は起動時に `copilot --disable-client-telemetry` を指定すると、その呼び出しのクライアント側テレメトリを無効化できます。このオプションは保存されず、サーバー側の収集には影響しません。

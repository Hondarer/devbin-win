<!--
生成元: agree-before-implement スキル
文書種別: 簡易 ADR (lightadr)
最終更新日時: 2026-12-27 09:55:09 JST
最終更新エージェント: claude code
稼働 OS: Windows
上流文書: `261226-mingw-path-order-overview.md`、`261226-mingw-path-order-discussion.md` (削除あり)
再開手順: 作業前に agree-before-implement スキル (`SKILL.md`) を読み込んでください (正規のスキル配置先に見つからない場合は、ワークスペースや環境内のパスから探索してください)。上流の `overview.md` がある場合はそこから進行位置を確認し、なければ単体の決定事項の記録として扱います。
-->

# 261226 MinGW PATH 順序改善 簡易 ADR

この文書は、検討で得られた事実、ユーザーの選択とコメント、および現時点で有効な決定事項をまとめた簡易 ADR (Architectural Decision Record) です。

## 決定事項一覧

| 決定 ID | 題名 | 最終更新日 | 源泉 |
| --- | --- | --- | --- |
| [LADR-001](#ladr-001-対応の対象範囲) | 対応の対象範囲 | 2026-12-27 | [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲)、[Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象)、[Q-006](261226-mingw-path-order-discussion.md#q-006-gitucrt64bin-だけを持つ-git-への対応)、[Q-009](261226-mingw-path-order-discussion.md#q-009-c-modernization-kit-の-vs-code-起動スクリプトの扱い) |
| [LADR-002](#ladr-002-add-mingw-path-での-gitusrbin-配置方針) | `Add-MinGW-Path` での `git\usr\bin` 配置方針 | 2026-12-27 | [Q-002](261226-mingw-path-order-discussion.md#q-002-add-mingw-path-での-gitusrbin-配置方針)、[Q-007](261226-mingw-path-order-discussion.md#q-007-gitexe-があるフォルダーを追加する位置) |
| [LADR-003](#ladr-003-テストとドキュメント更新の範囲) | テストとドキュメント更新の範囲 | 2026-12-27 | [Q-004](261226-mingw-path-order-discussion.md#q-004-テストとドキュメント更新の範囲) |
| [LADR-004](#ladr-004-既存-path-および再インストール時の-gitusrbin-の扱い) | 既存 `PATH` および再インストール時の `git\usr\bin` の扱い | 2026-12-27 | [Q-003](261226-mingw-path-order-discussion.md#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い)、[Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象)、[Q-008](261226-mingw-path-order-discussion.md#q-008-ユーザー-path-から-gitusrbin-を除去する時点) |
| [LADR-005](#ladr-005-新しい-git-のフォルダー構成への対応) | 新しい Git のフォルダー構成への対応 | 2026-12-27 | [Q-006](261226-mingw-path-order-discussion.md#q-006-gitucrt64bin-だけを持つ-git-への対応) |
| [LADR-006](#ladr-006-vs-code-起動スクリプトの-path-の並び) | VS Code 起動スクリプトの `PATH` の並び | 2026-12-27 | [Q-010](261226-mingw-path-order-discussion.md#q-010-vs-code-起動スクリプトの変更方法) |
| [LADR-007](#ladr-007-作業中に見つかった残課題の扱い) | 作業中に見つかった残課題の扱い | 2026-12-27 | 対話セッションの指示 |

## LADR-001 対応の対象範囲

決定者: ユーザー  
最終更新日: 2026-12-27

### 背景と課題

`C:\ProgramData\<ユーザー名>\devbin-win\bin\git\usr\bin\tar.exe` (GNU tar) が `C:\WINDOWS\system32\tar.exe` (bsdtar) より先に呼ばれる事象について、どこまでを今回の対応範囲に含めるかを決める必要がありました。

### 得られた事実

- `subscripts/config/packages.psd1` の `git` 定義は `PathDirs = @("git", "git\bin", "git\cmd")` であり、既定では `git\usr\bin` をユーザー `PATH` に含めない (`subscripts/config/packages.psd1`)。
- `subscripts/Add-MinGW-Path.ps1` および `subscripts/Add-MinGW-Path.cmd` が現在のセッションの `PATH` の先頭に `git\mingw64\bin` と `git\usr\bin` を追加している (`subscripts/Add-MinGW-Path.ps1`、`subscripts/Add-MinGW-Path.cmd`)。
- `subscripts/Update-MinGW-Profile.ps1` は起動時に `Add-MinGW-Path.ps1` を実行する Windows Terminal プロファイル (`Windows PowerShell (w/MinGW)`) を登録する (`subscripts/Update-MinGW-Profile.ps1`)。
- c-modernization-kit の `app/general/bin_internal/Start-VSCode-With-Env.ps1` は、`git\ucrt64\bin`、`git\usr\bin` の順に、それぞれ `PATH` の先頭へ追加している (2026-12-27 にソースとセッションの `PATH` で確認)。

### 決定

`Add-MinGW-Path.{ps1,cmd}` の追加位置の改善、`Add-MinGW-Path.{ps1,cmd}` と `Remove-MinGW-Path.{ps1,cmd}` の新しい Git の構成への対応、部品の導入・削除時のユーザー環境変数 `PATH` 同期による `<InstallDir>\git\usr\bin` 除去 (`packages.psd1` / `UserPath.ps1`)、c-modernization-kit の `Start-VSCode-With-Env.ps1` の `PATH` の並びの改善、関連ドキュメント更新、および回帰テストを対象とします。

### 経緯

| 日時 (JST) | 源泉 | ユーザーの選択 | ユーザーのコメント | 決定への反映 |
| --- | --- | --- | --- | --- |
| 2026-12-27 08:28 | [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲) | A: (推奨) `Add-MinGW-Path.ps1` / `Add-MinGW-Path.cmd` の順序・追加方針の改善と、関連ドキュメント更新 (および必要時の回帰テスト) を対象とする | なし | 新規に決定 |
| 2026-12-27 08:41 | [Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象) | A: (推奨) `git` のインストール / 再インストール時の `PATH` 同期で、ユーザー環境変数 `PATH` にある `<InstallDir>\git\usr\bin` を除去する | なし | 決定を補足 (対象範囲に `PATH` 同期での除去を追加) |
| 2026-12-27 09:09 | [Q-006](261226-mingw-path-order-discussion.md#q-006-gitucrt64bin-だけを持つ-git-への対応) | A: (推奨) `git.exe` がある方を探して使い、`Remove-MinGW-Path` は両方を除去する | なし | 決定を補足 (`Remove-MinGW-Path.{ps1,cmd}` を対象に追加) |
| 2026-12-27 09:09 | [Q-009](261226-mingw-path-order-discussion.md#q-009-c-modernization-kit-の-vs-code-起動スクリプトの扱い) | B: この案件の対象に加え、c-modernization-kit 側の変更も検討する | なし | 決定を補足 (起動スクリプトを対象に追加) |

## LADR-002 Add-MinGW-Path での git\usr\bin 配置方針

決定者: ユーザー  
最終更新日: 2026-12-27

### 背景と課題

`Add-MinGW-Path.{ps1,cmd}` で `git\usr\bin` を先頭に追加すると Windows 標準の `tar` / `find` / `sort` と衝突する一方、削除すると `awk` / `diff` / `grep` 等の利用用途が失われるため、配置方針を決める必要がありました。

### 得られた事実

- GNU `tar` は `C:\...` のようなドライブ文字付きパスをリモートホスト `C` 上のパスと解釈し、`Cannot connect to C: resolve failed` で展開に失敗する (ユーザー報告事象、2026-12-26)。
- `docs/Update-MinGW-Profile.md` および `docs/Install-Bin.md` では、`Add-MinGW-Path` は `awk`、`diff`、`grep` 等の MinGW ツールを利用可能にする目的と記載されている。
- `C:\WINDOWS\system32` と同名の実行ファイルは、`git\ucrt64\bin` に `curl.exe` の 1 個、`git\usr\bin` に `tar.exe`、`find.exe`、`sort.exe` など 8 個がある (2026-12-27 に Git 2.56.1.2 で確認)。
- `git\usr\bin` を末尾に置いても、`git\bin` が `PATH` にあれば、`make` は `git\bin\bash.exe` を使い、GNU の `find`、`sort`、`tar` を呼ぶ。`git\bin` がない場合は WSL の `bash` が使われ、終了コード 0 のままファイル一覧が空になった (2026-12-27 に子プロセスで確認)。

### 決定

`Add-MinGW-Path.ps1` および `Add-MinGW-Path.cmd` では、`git.exe` があるフォルダー (`git\ucrt64\bin` または `git\mingw64\bin`) と `git\usr\bin` の両方を `PATH` の末尾に追加 (`Append`) し、`C:\WINDOWS\system32` を優先します。

### 経緯

| 日時 (JST) | 源泉 | ユーザーの選択 | ユーザーのコメント | 決定への反映 |
| --- | --- | --- | --- | --- |
| 2026-12-27 08:28 | [Q-002](261226-mingw-path-order-discussion.md#q-002-add-mingw-path-での-gitusrbin-配置方針) | A: (推奨) `git\usr\bin` を `PATH` の末尾に追加 (Append) し、`C:\WINDOWS\system32` を優先する | なし | 新規に決定 |
| 2026-12-27 09:09 | [Q-007](261226-mingw-path-order-discussion.md#q-007-gitexe-があるフォルダーを追加する位置) | A: (推奨) 末尾に追加し、`curl.exe` も Windows 標準を優先する | なし | 決定を補足 (`git\mingw64\bin` を先頭に追加する仕様を変更) |

## LADR-003 テストとドキュメント更新の範囲

決定者: ユーザー  
最終更新日: 2026-12-27

### 背景と課題

`Add-MinGW-Path.{ps1,cmd}` に対する単体テストが存在せず、挙動変更に合わせたテストとドキュメントの更新範囲を決める必要がありました。

### 得られた事実

- `tests\` 配下には `Add-MinGW-Path.ps1` / `Add-MinGW-Path.cmd` の動作を直接検証するテストは存在しない (`tests/Platform.Tests.ps1` には `Update-MinGW-Profile.ps1` のコマンドライン検証のみ)。
- `AGENTS.md` の規定により、`.cmd` は UTF-8 (BOM なし)・CRLF、`.ps1` は UTF-8 with BOM・LF であり、テストは一時ファイルとモックのみを使用する。

### 決定

`tests\` に `Add-MinGW-Path` の回帰テスト (一時ディレクトリとプロセス内 `PATH` による検証) を追加し、`docs\Install-Bin.md` と `docs\Update-MinGW-Profile.md` を更新します。

### 経緯

| 日時 (JST) | 源泉 | ユーザーの選択 | ユーザーのコメント | 決定への反映 |
| --- | --- | --- | --- | --- |
| 2026-12-27 08:28 | [Q-004](261226-mingw-path-order-discussion.md#q-004-テストとドキュメント更新の範囲) | A: (推奨) `tests\` に `Add-MinGW-Path` の回帰テスト (一時ディレクトリとプロセス内 `PATH` による検証) を追加し、`docs\Install-Bin.md` と `docs\Update-MinGW-Profile.md` を更新する | なし | 新規に決定 |

## LADR-004 既存 PATH および再インストール時の git\usr\bin の扱い

決定者: ユーザー  
最終更新日: 2026-12-27

### 背景と課題

既に `PATH` に `git\usr\bin` が含まれているケースについて、`Add-MinGW-Path.{ps1,cmd}` のセッション内動作と、`git` の個別再インストール時のユーザー環境変数 `PATH` 同期の双方の振る舞いを決める必要がありました。

### 得られた事実

- `Add-MinGW-Path.cmd` は `findstr /C:"%USR_PATH%"` で部分一致判定しており、完全一致判定とは異なる振る舞いをする (`subscripts/Add-MinGW-Path.cmd`)。
- `Sync-ComponentManagerPath` (`subscripts/Devbin/Platform/UserPath.ps1`) は `packages.psd1` の `PathDirs = @("git", "git\bin", "git\cmd")` のみを管理対象とするため、従来のままでは `git` の再インストール時にユーザー環境変数 `PATH` 内の `<InstallDir>\git\usr\bin` は除去されない。
- `PostExtract.CopyFiles` により、`git` の再インストール時は `subscripts\Add-MinGW-Path.{ps1,cmd}` と `Remove-MinGW-Path.{ps1,cmd}` が `<InstallDir>\` に上書き配置される (`subscripts/config/packages.psd1`)。
- `Sync-ComponentManagerPath` は、どの部品の導入・更新・削除でも呼ばれ、`Get-ManagedUserPathValue` は定義されている全部品を処理する (`subscripts/Devbin/Install/ComponentInstall.ps1`、`subscripts/Devbin/Install/ComponentUninstall.ps1`、`subscripts/Devbin/Platform/UserPath.ps1`)。

### 決定

- `Add-MinGW-Path.{ps1,cmd}` の実行時は、`git\bin` を除き、既に `PATH` に存在するエントリの位置は変更せず、重複追加のみを防ぎます。`git\bin` は先頭へ移します (LADR-007)。
- ユーザー環境変数 `PATH` の同期 (`Sync-ManagedUserPath` / `Get-ManagedUserPathValue`) では、`PATH` に `<InstallDir>\git\usr\bin` が含まれていた場合にこれを除去します。`git` に限らず、どの部品の導入・再インストール・削除でも除去します。

### 経緯

| 日時 (JST) | 源泉 | ユーザーの選択 | ユーザーのコメント | 決定への反映 |
| --- | --- | --- | --- | --- |
| 2026-12-27 08:28 | [Q-003](261226-mingw-path-order-discussion.md#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い) | A: (推奨) 既存エントリの位置は変更せず、重複追加のみ防ぐ | git の個別再インストールでは適正になるようにしたい | 補足の意図確認のため保留 |
| 2026-12-27 08:41 | [Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象) | A: (推奨) `git` のインストール / 再インストール時の `PATH` 同期で、ユーザー環境変数 `PATH` にある `<InstallDir>\git\usr\bin` を除去する | なし | 新規に決定 (Q-003 も同時に確定) |
| 2026-12-27 09:09 | [Q-008](261226-mingw-path-order-discussion.md#q-008-ユーザー-path-から-gitusrbin-を除去する時点) | A: (推奨) どの部品の導入、削除でも除去する | なし | 除去する時点を「`git` のインストール / 再インストール時」から変更 |

## LADR-005 新しい Git のフォルダー構成への対応

決定者: ユーザー  
最終更新日: 2026-12-27

### 背景と課題

`Add-MinGW-Path` と `Remove-MinGW-Path` は `git\mingw64\bin` だけを扱いますが、現在の Git は `git.exe` などを `git\ucrt64\bin` に置いているため、対応するかどうかを決める必要がありました。

### 得られた事実

- 導入済みの Git 2.56.0.windows.3 には `git\mingw64` がなく、導入済みの `Add-MinGW-Path.ps1` は `Error: MinGW path not found` を表示して終了コード 1 で終わる (2026-12-27 に子プロセスで確認)。
- Git 2.56.1.2 の `git\mingw64\bin` は `git-credential-manager.exe` の 1 個だけで、`git.exe` は `git\ucrt64\bin` にある (2026-12-27 に展開して確認)。
- `awk`、`diff`、`grep` は `git\usr\bin` にある (同上)。

### 決定

`Add-MinGW-Path.{ps1,cmd}` は、`git.exe` があるフォルダーを `git\ucrt64\bin`、`git\mingw64\bin` の順に探して使います。`Remove-MinGW-Path.{ps1,cmd}` は、両方と `git\usr\bin` を `PATH` から除去します。

### 経緯

| 日時 (JST) | 源泉 | ユーザーの選択 | ユーザーのコメント | 決定への反映 |
| --- | --- | --- | --- | --- |
| 2026-12-27 09:09 | [Q-006](261226-mingw-path-order-discussion.md#q-006-gitucrt64bin-だけを持つ-git-への対応) | A: (推奨) `git.exe` がある方を `git\ucrt64\bin`、`git\mingw64\bin` の順に探して使い、`Remove-MinGW-Path` は両方を除去する | なし | 新規に決定 |

## LADR-006 VS Code 起動スクリプトの PATH の並び

決定者: ユーザー
最終更新日: 2026-12-27

### 背景と課題

c-modernization-kit の `Start-VSCode-With-Env.ps1` から起動した VS Code でも GNU の `tar` が先に呼ばれるため、`make` の動作を保ちながら Windows 標準コマンドを優先する方法を決める必要がありました。

### 得られた事実

- `git\bin` が `PATH` にない環境で `ucrt64\bin` と `usr\bin` を末尾へ移すだけにすると、WSL の `bash` が使われ、`make` は終了コード 0 のままファイル一覧が空になった (2026-12-27 に子プロセスで確認)。
- `git\bin` を先頭、ほかを末尾に置くと、`tar` は Windows 標準、`make` が使う `bash` は Git のものになり、ファイル一覧も正しかった (同上)。
- `git\bin` にあるのは `bash.exe`、`git.exe`、`sh.exe` の 3 個だけである (同上)。
- 実際のビルドとテストでは確認していない。

### 決定

`git\bin` を `PATH` の先頭に置き (すでにある場合も先頭へ移す)、`git\ucrt64\bin` (または `git\mingw64\bin`) と `git\usr\bin` は末尾に追加します。

### 経緯

| 日時 (JST) | 源泉 | ユーザーの選択 | ユーザーのコメント | 決定への反映 |
| --- | --- | --- | --- | --- |
| 2026-12-27 09:17 | [Q-010](261226-mingw-path-order-discussion.md#q-010-vs-code-起動スクリプトの変更方法) | A: (推奨) `git\bin` を先頭に置き、`ucrt64\bin` (または `mingw64\bin`) と `usr\bin` は末尾に追加する | なし | 新規に決定 |

## LADR-007 作業中に見つかった残課題の扱い

決定者: ユーザー
最終更新日: 2026-12-27

### 背景と課題

実装中に、最終仕様の範囲外の問題が 3 件見つかったため、この案件で直すかどうかを決める必要がありました。

### 得られた事実

- `git\bin` が `PATH` になく、WSL の `bash.exe` が見つかる環境では、`Add-MinGW-Path` の後の `make` が WSL の `bash` を使い、終了コード 0 のままファイル一覧が空になった (`e4bae42` で確認)。
- `Remove-MinGW-Path.cmd` は、`PATH` の `C:\Tools!Old!\bin` を `C:\Tools\bin` に変えた (変更前のコードでも同じ)。
- `tests/Platform.Tests.ps1` は、リポジトリが `%TEMP%` の中にあると、リポジトリの `tests` フォルダーを削除した。

### 決定

3 件とも、この案件の中で直します。`Add-MinGW-Path.{ps1,cmd}` は、起動スクリプト (LADR-006) と同じく `git\bin` を `PATH` の先頭に置きます。`Remove-MinGW-Path.{ps1,cmd}` は `git\bin` を残します。

### 経緯

| 日時 (JST) | 源泉 | ユーザーの選択 | ユーザーのコメント | 決定への反映 |
| --- | --- | --- | --- | --- |
| 2026-12-27 09:55 | 対話セッション (`git\bin` を先頭に置く対策を加えてよいかの質問への回答) | 自由回答 | 残件は可能な限り、この案件内で対処。追加質問は受け付ける。 | 新規に決定。`Remove-MinGW-Path` が `git\bin` を残す点は、エージェントの判断として成果物の承認の際に示す |

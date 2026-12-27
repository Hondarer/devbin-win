<!--
生成元: agree-before-implement スキル
文書種別: 最終仕様 (design)
最終更新日時: 2026-12-27 09:55:09 JST
最終更新エージェント: claude code
稼働 OS: Windows
上流文書: `261226-mingw-path-order-overview.md`、`261226-mingw-path-order-discussion.md`、`261226-mingw-path-order-lightadr.md` (削除あり)
再開手順: 作業前に agree-before-implement スキル (`SKILL.md`) を読み込んでください (正規のスキル配置先に見つからない場合は、ワークスペースや環境内のパスから探索してください)。上流の `overview.md` がある場合はそこから進行位置を確認し、なければ単体の最終仕様として扱います。
-->

# 261226 MinGW PATH 順序改善 最終仕様

## 目的と背景

Git for Windows の `git\usr\bin` が `PATH` で `C:\WINDOWS\system32` より先にあると、GNU の `tar.exe` が Windows 標準の `tar.exe` (bsdtar) より先に呼ばれます。GNU の `tar` は `C:\...` の `C` をリモート ホスト名と解釈するため、`Cannot connect to C: resolve failed` で展開に失敗します。`find.exe` や `sort.exe` なども、同じ名前の Windows 標準コマンドと入れ替わります。

本仕様では、次の 3 点を変更します。

- `awk`、`diff`、`grep` などを使える状態を保ちながら、Windows 標準コマンドを優先します。
- 現在の Git のフォルダー構成 (`git\ucrt64\bin`) に対応します。
- ユーザー環境変数 `PATH` に残った `<InstallDir>\git\usr\bin` を、部品の導入や削除のときに除去します。

> [!NOTE]
> devbin-win は、`git` の既定の `PATH` (`PathDirs`) に `git\usr\bin` を含めません。`Add-MinGW-Path` を実行したセッションでだけ有効にする設計です。

確認済みの前提は次のとおりです (2026-12-27)。

| 対象 | 事実 |
| --- | --- |
| Git 2.56.0.windows.3 | `git\mingw64` がなく、現在の `Add-MinGW-Path.ps1` は終了コード 1 で失敗する |
| Git 2.56.1.2 | `git\mingw64\bin` は `git-credential-manager.exe` だけで、`git.exe` は `git\ucrt64\bin` にある |
| `system32` と同名の実行ファイル | `git\ucrt64\bin` は `curl.exe`、`git\usr\bin` は `expand.exe`、`find.exe`、`hostname.exe`、`reset.exe`、`sort.exe`、`tar.exe`、`timeout.exe`、`whoami.exe` |
| `git\bin` | `bash.exe`、`git.exe`、`sh.exe` だけがある。`git\bin\bash.exe` から起動した `bash` の中では、GNU のコマンドが優先される |

## 変更仕様 (devbin-win)

### Add-MinGW-Path.ps1 と Add-MinGW-Path.cmd

1. `git.exe` があるフォルダーを、`git\ucrt64\bin`、`git\mingw64\bin` の順に探し、最初に見つかった 1 つを使います。どちらにもない場合は、現行と同じく `Error: MinGW path not found` を表示し、`PATH` を変えずに終了コード 1 で終わります。
2. `git\usr\bin` の存在確認は現行のままとします。
3. `git\bin` を `PATH` の先頭に置きます。すでに `PATH` にある場合は、元の要素をすべて除いてから先頭に置きます。大文字と小文字の違い、末尾の `\` の有無は、同じ要素とみなします。別の Git の `git\bin` は、位置を変えずに残します。`git\bin\bash.exe` がない場合は、`PATH` を変えずに終了コード 1 で終わります。
4. 1 のフォルダー、`git\usr\bin` の順に、どちらも `PATH` の末尾へ追加します。すでにあるかどうかは、セミコロンで区切った要素の完全一致 (大文字と小文字は区別しない) で判定します。すでにある要素は位置を変えず、重複して追加しません。
5. 完了メッセージと、`.cmd` が呼び出し元のセッションへ `PATH` を反映する動作は維持します。
6. `.cmd` は、`PATH` に `!` や `(x86)` を含むフォルダーがあっても、ほかの要素を壊さないようにします。

> [!IMPORTANT]
> `git\usr\bin\bash.exe` を直接起動した場合は、`bash` の中でも Windows 標準の `find`、`sort`、`tar` が呼ばれます。GNU のコマンドを使うスクリプトは、`git\bin\bash.exe` から起動します。`Add-MinGW-Path` は `git\bin` を先頭に置くため、`make` は `git\bin\bash.exe` を使います。

### Remove-MinGW-Path.ps1 と Remove-MinGW-Path.cmd

`git\ucrt64\bin`、`git\mingw64\bin`、`git\usr\bin` の 3 つを、フォルダーの有無を問わず `PATH` から除去します。`git\bin` は、通常はユーザー `PATH` に含まれているため残します。`Remove-MinGW-Path.cmd` でも、`!` や `(x86)` を含む要素を壊さないようにします。

### packages.psd1 と UserPath.ps1

1. `packages.psd1` の `git` の定義に、`RemovePathDirs = @("git\usr\bin")` を追加します。
2. `UserPath.ps1` の `Get-ManagedUserPathValue` は、`RemovePathDirs` の相対パスを、フォルダーの有無を問わず管理対象に加えます。これにより、ユーザー `PATH` から除去され、再び追加されることもありません。`PathDirs` がない部品でも有効とします。
3. 除去は、`git` に限らず、どの部品の導入、再インストール、削除でも行います。
4. `MsiInstall` の部品と、公式の導入先を使う部品の扱いは、`PathDirs` と同じとします。

devbin-win 以外の Git の `usr\bin` は対象外です。

### 回帰テスト

一時フォルダーと、子プロセスの `PATH` だけを使います。

1. `tests/AddMinGWPath.Tests.ps1` (新規) で、`.ps1` と `.cmd` の両方について次を確認します。
   - `git\ucrt64\bin` だけの構成、`git\mingw64\bin` だけの構成、両方あって `git.exe` が `ucrt64` にある構成で、正しいフォルダーが `system32` より後ろに追加される。
   - 再実行しても、重複せず、既存の要素の位置も変わらない。
   - `git\usr\bin2` のような似たパスだけがある場合は、`git\usr\bin` が追加される。
   - `git.exe` がどちらにもない場合は、終了コード 1 で終わり、`PATH` が変わらない。
   - `!` や `(x86)` を含む要素が、そのまま残る。
   - `Remove-MinGW-Path` が 3 つのフォルダーを除去し、ほかの要素を残す。
2. `tests/ManagedPath.Tests.ps1` に、`RemovePathDirs` の確認を追加します。
   - `<InstallDir>\git\usr\bin` を除去し、`PathDirs` と外部の要素を残す。
   - `git` 以外の部品だけが導入済みの場合も除去する。
3. `tests/Catalog.Tests.ps1` に、`git` の `RemovePathDirs` が `git\usr\bin` であり、`PathDirs` と重ならないことの確認を追加します。
4. `tests/Platform.Tests.ps1` の「一時領域の外は消さない」を、使い捨てのフォルダーで確認する形に改めます。リポジトリを `%TEMP%` の中に置いてテストしても、リポジトリのファイルを削除しないようにするためです。

## 変更仕様 (c-modernization-kit)

対象は `app/general/bin_internal/Start-VSCode-With-Env.ps1` です。変更、コミット、確認は、c-modernization-kit の担当セッション (c-mod-main-wsl) が行います。

1. 選んだ Git の `git\bin` を `PATH` の先頭に置きます。すでに `PATH` にある場合は、元の要素をすべて除いてから先頭に置き、重複を残しません。大文字と小文字の違い、末尾の `\` の有無は、同じ要素とみなします。選んだ Git 以外の `git\bin` は、位置を変えずに残します。
2. `git\ucrt64\bin` (または `git\mingw64\bin`) と `git\usr\bin` は末尾に追加します。すでにある要素は位置を変えず、重複して追加しません。
3. Git の自動検出では、`git\bin\bash.exe` があることも条件に加えます。
4. Visual Studio Build Tools のフォルダーを先頭に追加する処理は変えません。
5. `app/general/bin_test/git_binary_paths_selftest.ps1` を新しい条件に合わせ、`PATH` の並びの確認を追加します。`git\bin` が `PATH` にない場合、末尾にある場合、`WindowsApps` の `bash.exe` が先にある場合の 3 つで、選んだ Git の `git\bin\bash.exe` が使われることを確かめます。

> [!IMPORTANT]
> `ucrt64\bin` と `usr\bin` を末尾へ移すだけでは不十分です。`git\bin` が `PATH` にない環境では WSL の `bash` が呼ばれ、`make` が終了コード 0 のまま、ファイルの一覧を空にすることを確認しています。

## 永続的知見の反映計画

| 対象ファイル | 反映内容 |
| --- | --- |
| `docs/Install-Bin.md` | 「MinGW ツール」の節に、末尾に追加して Windows 標準コマンドを優先すること、対応する Git の構成、`bash` の起動方法による違い、ユーザー `PATH` の `<InstallDir>\git\usr\bin` を部品の導入や削除のときに除去することを書きます。 |
| `docs/Update-MinGW-Profile.md` | 「動作について」と「注意事項」に、Windows 標準コマンドが優先されることを書きます。 |
| `docs/packages-psd1-specification.md` | コンポーネント管理プロパティの一覧に `RemovePathDirs` を追加します。 |
| c-modernization-kit の文書 | `app/general/docs/skill-guide/08-dev-environment/wsl-mingw.md` の `PATH` の説明を、新しい並びに合わせます。 |

## 作業の進め方

1. devbin-win は、`feature/toolchain-refresh` (`9899aa7`) から別ブランチ `feature/mingw-path-order` を作り、別の作業フォルダー (git worktree) で実装、テスト、ローカルでのコミットを行います。
2. main への取り込みは、案件 261226-toolchain-refresh の main への取り込み、タグ、リリースが終わった後とします。プッシュ、プル リクエスト、main への取り込み、タグ、リリースは、成果物の承認の際に、改めてユーザーの許可を得てから行います。
3. 261226-toolchain-refresh の公開が終わるまで、`feature/toolchain-refresh`、`packages`、`dist\devbin-win-261226.zip` は変更しません。`Get-Packages.ps1` と `Make-Dist.ps1` も実行しません。この変更は、次に作る配布物から入ります。
4. 導入済みの devbin-win と、実際のユーザー環境変数は変更しません。

## 受入条件

1. `Add-MinGW-Path.ps1` と `Add-MinGW-Path.cmd` が、`git\bin` を `PATH` の先頭に、`git.exe` のあるフォルダーと `git\usr\bin` を末尾に置き、重複を残さず、そのほかの既存の要素を移動しないこと。WSL の `bash.exe` が先に見つかる環境でも、`make` が Git の `bash` を使うこと。
2. Git 2.56.1.2 の実物を展開したフォルダーで、`Add-MinGW-Path` の実行後に、`tar`、`find`、`sort`、`curl` は Windows 標準が、`awk`、`diff`、`grep` は Git 同梱のものが見つかること。
3. `Remove-MinGW-Path` が 3 つのフォルダーを `PATH` から除去すること。
4. `Get-ManagedUserPathValue` が、どの部品の導入や削除でも `<InstallDir>\git\usr\bin` を除去し、`PathDirs` と外部の要素を残すこと。
5. `tests` の全テストが、Windows PowerShell 5.1 と Pester 3.4 で合格すること。リポジトリを `%TEMP%` の中に置いた場合も合格し、`tests` フォルダーが残ること。
6. c-modernization-kit で、変更した起動スクリプトの自己テストが合格すること。また、検証機で `-EnvOnly` により整えた環境で、C/C++ の app 1 つと `app/calc.net` の `make` と `make test`、および makefw の `bin_test` が、変更の前後で同じ結果になること。全 app の全体テストは対象に含めません。
7. 変更したファイルの文字コードと改行コードが、各リポジトリの規定に合うこと。devbin-win では、`.md` は UTF-8 (BOM なし) と LF、`.ps1` と `.psd1` は UTF-8 (BOM 付き) と LF、`.cmd` は UTF-8 (BOM なし) と CRLF です。

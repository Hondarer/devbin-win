<!--
生成元: agree-before-implement スキル
文書種別: 検討用 Markdown (discussion)
最終更新日時: 2026-12-27 09:17:07 JST
最終更新エージェント: claude code
稼働 OS: Windows
上流文書: `261226-mingw-path-order-overview.md` (削除あり)
下流文書: `261226-mingw-path-order-lightadr.md`、`261226-mingw-path-order-design.md`、`261226-mingw-path-order-backlog.md` (未作成・削除あり)
再開手順: 作業前に agree-before-implement スキル (`SKILL.md`) を読み込んでください (正規のスキル配置先に見つからない場合は、ワークスペースや環境内のパスから探索してください)。最新版を読み直し、上流の `overview.md` がある場合はその `← **CURRENT**` から、なければ未回答・未解決の Q から再開します。
-->

# 261226 MinGW PATH 順序改善 検討

## 明確化のための確認項目

### Q-001 対応の対象範囲

**Status**

解決済み

**Question**

今回の改善検討では、どの範囲を対応対象としますか。

**Context**

- **経緯と背景**: 報告された事象では、`C:\ProgramData\<ユーザー名>\devbin-win\bin\git\usr\bin\tar.exe` (GNU tar) が `C:\WINDOWS\system32\tar.exe` (bsdtar) より先に呼ばれ、ドライブ文字付きパス (`C:\...`) をリモートホスト `C` と誤認して `Cannot connect to C: resolve failed` が発生しています。
- **調査で確認した事実**:
  - [packages.psd1](../../../subscripts/config/packages.psd1) の `git` 定義は `PathDirs = @("git", "git\bin", "git\cmd")` であり、既定では `git\usr\bin` をユーザー `PATH` に含めません。
  - [Add-MinGW-Path.ps1](../../../subscripts/Add-MinGW-Path.ps1) および [Add-MinGW-Path.cmd](../../../subscripts/Add-MinGW-Path.cmd) は、現在のセッションの `PATH` の先頭に `git\mingw64\bin` と `git\usr\bin` を追加します。
  - [Update-MinGW-Profile.ps1](../../../subscripts/Update-MinGW-Profile.ps1) は Windows Terminal に `Windows PowerShell (w/MinGW)` プロファイルを登録し、起動時に `Add-MinGW-Path.ps1` を実行します。
  - 一方、ユーザーが手動でユーザー環境変数 `PATH` に `git\usr\bin` を追加しているケースや、他ツールが設定しているケースもあり得ます。

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) `Add-MinGW-Path.ps1` / `Add-MinGW-Path.cmd` の順序・追加方針の改善と、関連ドキュメント更新 (および必要時の回帰テスト) を対象とする
- ➖ B: `Add-MinGW-Path.ps1` / `Add-MinGW-Path.cmd` のスクリプト修正のみを対象とする
- ➖ C: 上記に加え、`UserPath.ps1` や `Manage-Bin` / `Manage-Env` 側での既存ユーザー `PATH` 内の `git\usr\bin` 検出・警告または整理まで対象に含める
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足:

回答者: ユーザー  
回答日時: 2026-12-27 08:28:55 JST

**Recommendation**

推奨: A  
優先した基準: 原因箇所への局所対応と保守性・安全性のバランス優先  
理由: `devbin-win` が `git\usr\bin` を `PATH` に入れる唯一の実装は `Add-MinGW-Path.{ps1,cmd}` です。ここを修正しドキュメントとテストを整合させれば、ユーザーの外部環境変数への意図しない書き換えを避けつつ、`Windows PowerShell (w/MinGW)` 利用時や手動実行時の衝突を防げます。

**Assessment**

選択 A は他の回答 ([Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針)、[Q-004](#q-004-テストとドキュメント更新の範囲)) と整合しています。LADR-001 に反映しました。なお、[Q-003](#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い) の補足により `git` 個別再インストール時のユーザー `PATH` 整理が求められる場合は、[Q-005](#q-005-git-個別再インストール時に適正化する対象) の回答を踏まえて LADR-001 の範囲を更新します。

### Q-002 Add-MinGW-Path での git\usr\bin 配置方針

**Status**

解決済み

**Question**

`Add-MinGW-Path.ps1` および `Add-MinGW-Path.cmd` で `git\usr\bin` をどのように扱うべきですか。

**Context**

- **経緯と背景**: 現状では `git\mingw64\bin` を先頭に追加した後に `git\usr\bin` を先頭に追加するため、`git\usr\bin` が `C:\WINDOWS\system32` より前に来ます。その結果、`tar.exe` だけでなく `find.exe` や `sort.exe` も Windows 標準コマンドと衝突します。一方、[Update-MinGW-Profile.md](../../Update-MinGW-Profile.md) と [Install-Bin.md](../../Install-Bin.md) では、`Add-MinGW-Path` は `awk`, `diff`, `grep` などの MinGW ツールを有効化する目的と説明されています。
- **現状のコード引用** ([Add-MinGW-Path.ps1](../../../subscripts/Add-MinGW-Path.ps1)):

```powershell
$pathsToAdd = @($mingwPath, $usrPath)
...
foreach ($pathToAdd in $pathsToAdd) {
    ...
    $env:PATH = "$pathToAdd;$env:PATH"
}
```

- **各案の振る舞い比較**:

```text
案 A (推奨): git\usr\bin を PATH 末尾に追加 (Append)
  結果: C:\WINDOWS\system32 が優先され、tar / find / sort は Windows 標準が呼ばれる。
        awk / diff / grep など Windows に存在しないツールは引き続き利用可能。

案 B: git\usr\bin を PATH に追加しない (git\mingw64\bin のみ追加)
  結果: 衝突は完全に起きないが、git\usr\bin にある awk / diff / grep 等も使えなくなる。

案 C: 既定は Append (または非追加) とし、明示オプション指定時のみ先頭追加 (Prepend) を許可
  結果: 既定動作は安全になり、明示的に GNU ツールを優先したい用途も残せるが、オプション設計と保守対象が増える。
```

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) `git\usr\bin` を `PATH` の末尾に追加 (Append) し、`C:\WINDOWS\system32` を優先する
- ➖ B: `git\usr\bin` を `PATH` に追加しない (`git\mingw64\bin` のみ追加する)
- ➖ C: 既定は末尾追加 (Append) とし、明示オプション指定時のみ先頭追加 (Prepend) を許可する
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足:

回答者: ユーザー  
回答日時: 2026-12-27 08:28:55 JST

**Recommendation**

推奨: A  
優先した基準: Windows 標準コマンドとの互換性維持と既存利用用途 (`awk`/`diff`/`grep`) の両立優先  
理由: `git\usr\bin` を末尾へ置けば、`C:\WINDOWS\system32` の `tar.exe` / `find.exe` / `sort.exe` が優先されて今回の障害を防げる一方、`Add-MinGW-Path` の本来の目的である `awk` / `diff` / `grep` 等の利用も維持できます。

**Assessment**

選択 A は Windows 標準コマンド優先と MinGW ツール利用の両立を満たし、他回答と矛盾ありません。LADR-002 に反映しました。

**Related**

- [Q-001](#q-001-対応の対象範囲)

### Q-003 既存 PATH に git\usr\bin が含まれていた場合の扱い

**Status**

解決済み

**Question**

`Add-MinGW-Path.ps1` / `Add-MinGW-Path.cmd` の実行時点で、既に `PATH` に `git\usr\bin` が含まれていた場合はどのように扱いますか。

**Context**

- **経緯と背景**: 既にユーザー環境変数 `PATH` や親プロセスの `PATH` に `git\usr\bin` が先頭付近で含まれている場合、新規追加を末尾 (Append) に変更しただけでは、既存の先頭エントリが残るため衝突が解消しません。また、[Add-MinGW-Path.cmd](../../../subscripts/Add-MinGW-Path.cmd) は現在 `findstr /C:"%USR_PATH%"` で部分一致判定しており、完全一致判定とは異なる振る舞いをします。
- **現状のコード引用** ([Add-MinGW-Path.cmd](../../../subscripts/Add-MinGW-Path.cmd)):

```cmd
echo %PATH% | findstr /C:"%USR_PATH%" >nul
if %ERRORLEVEL% neq 0 (
    set "PATH=%USR_PATH%;%PATH%"
    set "PATH_CHANGED=1"
)
```

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) 既存エントリの位置は変更せず、重複追加のみ防ぐ
- ➖ B: 既に `C:\WINDOWS\system32` より前に `git\usr\bin` が存在する場合、位置は変更せずに警告メッセージのみ表示する
- ➖ C: 既存の `git\usr\bin` を一度除去し、末尾 (Append) へ移動する
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足: git の個別再インストールでは適正になるようにしたい

回答者: ユーザー  
回答日時: 2026-12-27 08:28:55 JST

**Recommendation**

推奨: A  
優先した基準: 変更量抑制とユーザー環境への意図しない干渉回避優先  
理由: 既存の `PATH` 順序はユーザーが意図して設定している可能性があり、セッション用スクリプトが勝手に順序を組み替えると予期せぬ挙動になるため、重複防止のみに留める案が安全です。一方、再発防止の気づきを重視する場合は B、即座に衝突を解消したい場合は C が選択肢になります。

**Assessment**

[Q-005](#q-005-git-個別再インストール時に適正化する対象) の回答 A により、セッション用スクリプト (`Add-MinGW-Path.{ps1,cmd}`) の実行時は既存エントリの位置を変更せず重複追加のみ防ぎ、`git` のインストール / 再インストール時のユーザー環境変数 `PATH` 同期では `<InstallDir>\git\usr\bin` を除去する方針で整合しました。LADR-004 に反映しました。

**Related**

- [Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針)
- [Q-005](#q-005-git-個別再インストール時に適正化する対象)

### Q-004 テストとドキュメント更新の範囲

**Status**

解決済み

**Question**

検証用の自動テストとドキュメント更新はどこまで実施しますか。

**Context**

- **経緯と背景**: 現在の `tests\` 配下には `Add-MinGW-Path.ps1` / `Add-MinGW-Path.cmd` の動作を直接検証する単体テストがありません (`tests\Platform.Tests.ps1` では `Update-MinGW-Profile.ps1` 関連のコマンドライン検証のみ)。また、[AGENTS.md](../../../AGENTS.md) では `.cmd` を UTF-8 (BOM なし)・CRLF、`.ps1` を UTF-8 with BOM・LF で保つ必要があり、テストは一時ファイルとモックのみを使用する規定です。
- **対象候補ドキュメント**:
  - [Install-Bin.md](../../Install-Bin.md) (MinGW PATH の追加・削除および注意事項)
  - [Update-MinGW-Profile.md](../../Update-MinGW-Profile.md) (`Add-MinGW-Path.ps1` による PATH 追加動作の説明)

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) `tests\` に `Add-MinGW-Path` の回帰テスト (一時ディレクトリとプロセス内 `PATH` による検証) を追加し、`docs\Install-Bin.md` と `docs\Update-MinGW-Profile.md` を更新する
- ➖ B: 既存テスト (`tests\Run-Tests.ps1`) の実行確認と、`docs\Install-Bin.md`・`docs\Update-MinGW-Profile.md` の更新のみ行う
- ➖ C: ドキュメント更新のみ行い、テスト追加・既存テスト実行は行わない
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足:

回答者: ユーザー  
回答日時: 2026-12-27 08:28:55 JST

**Recommendation**

推奨: A  
優先した基準: 再発防止の機械的検証と仕様ドキュメントの整合性維持優先  
理由: `PATH` 順序の変更は `Add-MinGW-Path.ps1` と `.cmd` の両方にまたがり、将来的な回帰を起きやすくします。一時ディレクトリと子プロセスの `PATH` のみを使えば外部通信や環境変数変更なしで Pester 3.4 テストを追加できます。

**Assessment**

選択 A は [Q-001](#q-001-対応の対象範囲) および [AGENTS.md](../../../AGENTS.md) のテスト方針と整合しています。LADR-003 に反映しました。

**Related**

- [Q-001](#q-001-対応の対象範囲)

### Q-005 git 個別再インストール時に適正化する対象

**Status**

解決済み

**Question**

[Q-003](#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い) の補足「`git` の個別再インストールでは適正になるようにしたい」は、具体的にどの動作を意図していますか。

**Context**

- **経緯と背景**: `Manage-Bin.cmd` で `git` を個別再インストールした際、現状の仕組みで更新されるものとされないものがあります。
  - **更新されるもの**: `PostExtract.CopyFiles` により、`subscripts\Add-MinGW-Path.{ps1,cmd}` と `Remove-MinGW-Path.{ps1,cmd}` の最新版が `<InstallDir>\` に上書き配置されます。また、`PostInstallScripts` により `Update-MinGW-Profile.ps1 -Install -Force` が実行されます。
  - **更新されないもの**: `Sync-ComponentManagerPath` ([UserPath.ps1](../../../subscripts/Devbin/Platform/UserPath.ps1)) は `packages.psd1` の `PathDirs = @("git", "git\bin", "git\cmd")` だけを管理対象としてユーザー `PATH` を再構成します。そのため、ユーザー環境変数 `PATH` に既に `<InstallDir>\git\usr\bin` が含まれている場合、`git` を再インストールしても削除も末尾への移動もされません。
- **各案の影響比較**:

```text
案 A (推奨): git のインストール / 再インストール時の PATH 同期で、
             ユーザー環境変数 PATH にある <InstallDir>\git\usr\bin を除去する。
  影響: 「git\usr\bin は既定では PATH に含めない (Add-MinGW-Path でのみ一時追加)」
        という packages.psd1 / Install-Bin.md の設計と完全に一致する。
        また、過去の環境でユーザー PATH に入ってしまっていた場合も再インストールで解消する。

案 B: git のインストール / 再インストール時の PATH 同期で、
      ユーザー環境変数 PATH にある <InstallDir>\git\usr\bin を除去せず末尾 (Append) へ移動する。
  影響: 既存ユーザーが意図してユーザー PATH に置いていたケースでも awk/diff/grep は使えるまま、
        tar/find/sort の衝突だけを解消する。ただし「既定では PATH に入れない」設計とは異なる。

案 C: ユーザー環境変数 PATH は触らず、PostExtract.CopyFiles による
      最新の Add-MinGW-Path.{ps1,cmd} への上書き配置のみを指している。
  影響: UserPath.ps1 / ComponentPath.ps1 への追加変更は不要 (Q-001 A の範囲のまま)。
        既にユーザー PATH へ手動追加された git\usr\bin は再インストールでも残る。
```

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) `git` のインストール / 再インストール時の `PATH` 同期で、ユーザー環境変数 `PATH` にある `<InstallDir>\git\usr\bin` を除去する
- ➖ B: `git` のインストール / 再インストール時の `PATH` 同期で、ユーザー環境変数 `PATH` にある `<InstallDir>\git\usr\bin` を末尾 (`Append`) へ移動する
- ➖ C: ユーザー環境変数 `PATH` は変更せず、最新の `Add-MinGW-Path.{ps1,cmd}` の上書き配置のみを対象とする
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足:

回答者: ユーザー  
回答日時: 2026-12-27 08:41:41 JST

**Recommendation**

推奨: A  
優先した基準: 既存設計 (`packages.psd1` の「`git\usr\bin` は既定では `PATH` に入れない」) との一貫性および再発防止の確実性優先  
理由: `devbin-win` では `git\usr\bin` は `Add-MinGW-Path` でセッションごとに有効化する設計です。個別再インストール時にユーザー `PATH` 内の `<InstallDir>\git\usr\bin` を除去すれば、設計と実態が一致し、かつ `PostExtract.CopyFiles` で配置された新しい `Add-MinGW-Path` (末尾追加版) が使われるようになります。

**Assessment**

選択 A により、`packages.psd1` の「`git\usr\bin` は既定では `PATH` に含めない」設計と完全に整合し、[Q-003](#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い) の補足意図も解消しました。LADR-001 (対象範囲の更新) および LADR-004 に反映しました。

**Related**

- [Q-001](#q-001-対応の対象範囲)
- [Q-003](#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い)

### Q-006 git\ucrt64\bin だけを持つ Git への対応

**Status**

解決済み

**Question**

`Add-MinGW-Path` と `Remove-MinGW-Path` を、Git の新しいフォルダー構成 (`git\ucrt64\bin`) に対応させますか。

**Context**

- **経緯と背景**: 最終仕様の「1. `Add-MinGW-Path.ps1`」と「2. `Add-MinGW-Path.cmd`」は、`git\mingw64\bin` の存在確認を現行のまま維持すると定めています。実物を確かめたところ、この前提が現在の Git と合っていませんでした。このまま実装すると、ダミーのフォルダーを使うテストは合格しても、実際の環境では動かない場合があります。
- **調査で確認した事実** (2026-12-27):
  - 導入済みの Git 2.56.0.windows.3 には `git\mingw64` がなく、`git\ucrt64` があります。導入済みの `Add-MinGW-Path.ps1` を子プロセスで実行すると、`Error: MinGW path not found` を表示し、終了コード 1 で終わりました。`awk`、`diff`、`grep` も追加されません。
  - 261226-toolchain-refresh で採用した 2.56.1.2 を展開すると、`git\mingw64\bin` は `git-credential-manager.exe` の 1 個だけで、`git.exe` などは `git\ucrt64\bin` (112 個) にあります。存在確認は通る見込みですが、`git\ucrt64\bin` は追加されません。
  - `awk`、`diff`、`grep` は、どちらの版でも `git\usr\bin` にあります。
  - `Remove-MinGW-Path.{ps1,cmd}` も `git\mingw64\bin` だけを対象としており、今回の更新予定の成果物には入っていません。

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) `git.exe` がある方を `git\ucrt64\bin`、`git\mingw64\bin` の順に探して使い、`Remove-MinGW-Path` は両方を除去する
- ➖ B: 今回は対応せず、`git\mingw64\bin` だけを扱う (残課題に記録する)
- ➖ C: `git\ucrt64\bin` と `git\mingw64\bin` は扱わず、`git\usr\bin` だけを追加する
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足: なし

回答者: ユーザー (対話セッションでの選択)  
回答日時: 2026-12-27 09:09:19 JST

**Recommendation**

推奨: A  
優先した基準: 実際の環境での動作の確保優先  
理由: 現在の Git では、追加順を直してもスクリプト自体が失敗するか、一部のフォルダーが追加されません。c-modernization-kit の `Start-VSCode-With-Env.ps1` も、`ucrt64`、`mingw64` の順に `git.exe` を探しており、同じ考え方にそろえられます。

**Assessment**

選択 A は [Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針) の配置方針と矛盾しません。`Remove-MinGW-Path.{ps1,cmd}` を対象成果物に加えます。LADR-001、LADR-005 に反映しました。

**Related**

- [Q-001](#q-001-対応の対象範囲)
- [Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針)

### Q-007 git.exe があるフォルダーを追加する位置

**Status**

解決済み

**Question**

`git\ucrt64\bin` (または `git\mingw64\bin`) を、`PATH` の先頭と末尾のどちらに追加しますか。

**Context**

- **経緯と背景**: 最終仕様では、`git\mingw64\bin` を現行どおり先頭に追加します。`git\ucrt64\bin` には Windows 標準と同じ名前の `curl.exe` があるため、先頭に置くと Git 同梱の `curl.exe` が先に呼ばれます。
- **調査で確認した事実** (2026-12-27、`C:\WINDOWS\system32` と同名の実行ファイル):
  - `git\ucrt64\bin`: `curl.exe` の 1 個
  - `git\usr\bin`: `expand.exe`、`find.exe`、`hostname.exe`、`reset.exe`、`sort.exe`、`tar.exe`、`timeout.exe`、`whoami.exe` の 8 個

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) 末尾に追加し、`curl.exe` も Windows 標準を優先する
- ➖ B: 先頭に追加し、Git 同梱の `curl.exe` を優先する (現在の最終仕様どおり)
- ➖ C: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足: なし

回答者: ユーザー (対話セッションでの選択)  
回答日時: 2026-12-27 09:09:19 JST

**Recommendation**

推奨: A  
優先した基準: Windows 標準コマンドを優先する方針との一貫性優先  
理由: [Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針) で決めた「`C:\WINDOWS\system32` を優先する」という方針を、`curl.exe` にも同じように適用できます。`git` は既定の `PATH` にある `git\bin` と `git\cmd` から使えるため、先頭に置く必要はありません。現在の `curl.exe` の優先順位を変えたくない場合は B が適しています。

**Assessment**

選択 A により、`git\mingw64\bin` を先頭に追加するという版 3 の最終仕様を変更します。[Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針) の「`C:\WINDOWS\system32` を優先する」と整合しています。LADR-002 に反映しました。

**Related**

- [Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針)
- [Q-006](#q-006-gitucrt64bin-だけを持つ-git-への対応)

### Q-008 ユーザー PATH から git\usr\bin を除去する時点

**Status**

解決済み

**Question**

ユーザー環境変数 `PATH` の `<InstallDir>\git\usr\bin` は、`git` 以外の部品を導入、削除したときにも除去してよいですか。

**Context**

- **経緯と背景**: LADR-004 と受入条件は「`git` のインストール / 再インストール時」に除去すると定めています。一方、最終仕様の実装方法 (`RemovePathDirs` を `$managedEntries` に登録) では、それ以外の時点でも除去されます。
- **調査で確認した事実**: `Sync-ComponentManagerPath` は、どの部品の導入、更新、削除でも呼ばれ、`Get-ManagedUserPathValue` は定義されている全部品を処理します ([ComponentInstall.ps1](../../../subscripts/Devbin/Install/ComponentInstall.ps1)、[ComponentUninstall.ps1](../../../subscripts/Devbin/Install/ComponentUninstall.ps1)、[UserPath.ps1](../../../subscripts/Devbin/Platform/UserPath.ps1))。

```text
案 A (推奨): どの部品の導入、削除でも除去する。
  影響: git を再インストールしなくても、次に何かの部品を操作した時点で整理される。
        利用者が手動で <InstallDir>\git\usr\bin を追加しても、部品を操作するたびに外れる。

案 B: git を導入、再インストール、削除したときだけ除去する。
  影響: 決定の文面どおりになる。操作した部品名を PATH の同期処理へ渡す変更が必要になり、
        変更するファイルが増える。
```

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) どの部品の導入、削除でも除去する
- ➖ B: `git` を導入、再インストール、削除したときだけ除去する
- ➖ C: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足: なし

回答者: ユーザー (対話セッションでの選択)  
回答日時: 2026-12-27 09:09:19 JST

**Recommendation**

推奨: A  
優先した基準: 既存の仕組みとの一貫性および変更量抑制優先  
理由: `PathDirs` も、どの部品を操作したときでも同じように整理されます。対象は devbin-win の導入先にある `git\usr\bin` だけで、別に導入した Git の `PATH` は変わりません。

**Assessment**

選択 A は最終仕様の実装方法と一致します。LADR-004 の「`git` のインストール / 再インストール時」という条件を、部品を問わない形に改めました。

**Related**

- [Q-005](#q-005-git-個別再インストール時に適正化する対象)

### Q-009 c-modernization-kit の VS Code 起動スクリプトの扱い

**Status**

解決済み

**Question**

c-modernization-kit の `Start-VSCode-With-Env.ps1` も `git\usr\bin` を `PATH` の先頭に追加しています。これをどのように扱いますか。

**Context**

- **経緯と背景**: devbin-win 側を直しても、このスクリプトから起動した VS Code と、その中のターミナルでは、GNU の `tar.exe` が Windows 標準より先に呼ばれ続けます。
- **調査で確認した事実** (2026-12-27):
  - `app/general/bin_internal/Start-VSCode-With-Env.ps1` は、`git\ucrt64\bin`、`git\usr\bin` の順に、それぞれ `PATH` の先頭へ追加します。調査に使ったセッションの `PATH` もこの並びで、`git\usr\bin` が `C:\WINDOWS\system32` より前にありました。
  - 導入済みの `Add-MinGW-Path.ps1` は、[Q-006](#q-006-gitucrt64bin-だけを持つ-git-への対応) のとおり現在の Git では失敗します。このため、報告された事象は、このスクリプトの `PATH` で起きた可能性があります。事象が起きたときの `PATH` は確認できていません。
  - c-modernization-kit の makefile は、`$(shell find . -type d ...)` のように GNU の `find` を使います (`framework/makefw/makefiles/makesrc_dotnet.mk` など)。このため、`make` への影響を子プロセスで確かめました。
  - `git\usr\bin` を末尾に置いた `PATH` でも、`make` は `git\bin\bash.exe` を使い、その中では GNU の `find`、`sort`、`tar` が呼ばれました。`git\bin` は既定のユーザー `PATH` に入っています。ファイルの一覧も正しく得られました。
  - 一方、`git\usr\bin\bash.exe` を直接起動した場合は、Windows の `find`、`sort`、`tar` が呼ばれました。`git\bin` が `PATH` にない環境では、`make` もこの状態になるおそれがあります。

**Answer**

選択方式: 単一選択

- ➖ A: (推奨) この案件では変更せず、残課題に記録し、c-modernization-kit 側の別案件として検討する
- ✅ B: この案件の対象に加え、c-modernization-kit 側の変更も検討する
- ➖ C: 現状のままとし、残課題にも記録しない
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足: なし

回答者: ユーザー (対話セッションでの選択)  
回答日時: 2026-12-27 09:09:19 JST

**Recommendation**

推奨: A  
優先した基準: 変更範囲の分離とビルドの安全性優先  
理由: 別のリポジトリであり、公式の起動方法として使われているため、変更する場合は実際のビルドとテストでの確認が必要です。確認した範囲では末尾へ移しても `make` は動作しましたが、`git\bin` が `PATH` にない環境や、`bash.exe` を直接起動する処理への影響は確かめていません。c-modernization-kit の担当からも、変更する場合はそちらで対応するとの返答を得ています。

**Assessment**

選択 B により、[Q-001](#q-001-対応の対象範囲) の対象範囲に c-modernization-kit の起動スクリプトを加えます。単純に末尾へ移すと `make` が誤った結果を返す環境があるため、変更方法を [Q-010](#q-010-vs-code-起動スクリプトの変更方法) で確認します。対象範囲は LADR-001 に反映しました。

**Related**

- [Q-001](#q-001-対応の対象範囲)
- [Q-010](#q-010-vs-code-起動スクリプトの変更方法)

### Q-010 VS Code 起動スクリプトの変更方法

**Status**

解決済み

**Question**

c-modernization-kit の `Start-VSCode-With-Env.ps1` で、Git のフォルダーを `PATH` のどこに置きますか。

**Context**

- **経緯と背景**: [Q-009](#q-009-c-modernization-kit-の-vs-code-起動スクリプトの扱い) で、このスクリプトも対象に加えると決まりました。このスクリプトは devbin-win 以外の Git も使えるため、`git\bin` が `PATH` に入っているとは限りません。
- **調査で確認した事実** (2026-12-27、導入済みの Git 2.56.0.windows.3 と `make` を使い、子プロセスの `PATH` だけを変えて小さな makefile を実行):

| `PATH` の並び | Windows から見た `tar` | `make` が使う `bash` | `make` のファイル一覧 |
| --- | --- | --- | --- |
| 現行 (`ucrt64\bin` と `usr\bin` を先頭) | GNU | Git の `bash` | 正しい |
| 末尾へ移すだけ、`git\bin` あり | Windows 標準 | Git の `bash` | 正しい |
| 末尾へ移すだけ、`git\bin` なし | Windows 標準 | WSL の `bash` (`WindowsApps\bash.exe`) | 空になる (終了コードは 0) |
| `git\bin` を先頭、ほかは末尾 | Windows 標準 | Git の `bash` | 正しい |

- `git\bin` にあるのは `bash.exe`、`git.exe`、`sh.exe` の 3 個だけです。
- c-modernization-kit のテストの多くは、`shutil.which("bash")` で見つけた `bash` を使います。Windows 標準と同じ名前の GNU コマンドを `bash` を経由せずに呼ぶ箇所は、検索した範囲では見つかりませんでした。実際のビルドとテストでは確かめていません。

**Answer**

選択方式: 単一選択

- ✅ A: (推奨) `git\bin` を先頭に置き (すでに `PATH` にある場合も先頭へ移す)、`ucrt64\bin` (または `mingw64\bin`) と `usr\bin` は末尾に追加する
- ➖ B: `ucrt64\bin` (または `mingw64\bin`) と `usr\bin` を末尾に追加するだけにする
- ➖ C: `PATH` の順序は変えず、`tar` を使う場合は `C:\WINDOWS\system32\tar.exe` を指定するよう文書に書く
- ➖ D: その他
- ➖ X: 意図不明 (詳細な質問内容に再生成すること)

その他の回答 / 補足: なし

回答者: ユーザー (対話セッションでの選択)  
回答日時: 2026-12-27 09:17:07 JST

**Recommendation**

推奨: A
優先した基準: Windows 標準コマンドの優先とビルドの安全性の両立優先
理由: B は、`git\bin` が `PATH` にない環境で、エラーにならないまま誤った結果になります。A は `bash` を必ず Git のものにするため、この問題を避けられます。

**Assessment**

選択 A は、[Q-002](#q-002-add-mingw-path-での-gitusrbin-配置方針) と [Q-007](#q-007-gitexe-があるフォルダーを追加する位置) の方針と整合し、`make` が誤った結果になる問題も避けられます。実際のビルドとテストでの確認を受入条件に加えます。LADR-006 に反映しました。

**Related**

- [Q-009](#q-009-c-modernization-kit-の-vs-code-起動スクリプトの扱い)

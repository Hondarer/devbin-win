<!--
生成元: agree-before-implement スキル
文書種別: 全体管理文書 (overview)
最終更新日時: 2026-12-28 20:44:59 JST
最終更新エージェント: claude code
稼働 OS: Windows
下流文書: `261226-mingw-path-order-discussion.md`、`261226-mingw-path-order-lightadr.md`、`261226-mingw-path-order-design.md`、`261226-mingw-path-order-backlog.md` (削除あり)
再開手順: 作業前に agree-before-implement スキル (`SKILL.md`) を読み込んでください (正規のスキル配置先に見つからない場合は、ワークスペースや環境内のパスから探索してください)。この文書と最新の検討用 Markdown、対象成果物の実態を照合し、作業 WBS の `← **CURRENT**` (並行待機時は `🔁️`) から再開します。
-->

# 261226 MinGW PATH 順序改善 全体管理

## 案件の識別

検討 ID: 261226-mingw-path-order

検討用 Markdown の版: 6

状態: 完了

## 作業 WBS と進捗管理

凡例: ⏸️ 未着手、🔁️ 実施中、🚫 ブロック中、⚠️ 要注意、✅ 完了。現在取り組んでいる末端項目の末尾に `← **CURRENT**` を付けます。

- ✅ 1. 検討用 Markdown のための情報収集と質問の実施
    - ✅ 1.1. 前提条件と要求事項の調査 (`packages.psd1`、`Add-MinGW-Path.{ps1,cmd}`、`Remove-MinGW-Path.{ps1,cmd}`、`Update-MinGW-Profile.ps1`、`UserPath.ps1`、関連ドキュメント)
    - ✅ 1.2. 課題・論点の抽出と確認項目 ([Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲)〜[Q-004](261226-mingw-path-order-discussion.md#q-004-テストとドキュメント更新の範囲)) の作成
    - ✅ 1.3. ユーザー回答の受付と記録 (版 1: Q-001〜Q-004)
    - ✅ 1.4. 回答検証、簡易 ADR (`lightadr.md`) 反映、WBS 見直し (Q-001/Q-002/Q-004 解決、Q-003 補足確認のため Q-005 を追加)
    - ✅ 1.5. ユーザー回答の受付と記録 (版 2: [Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象))
    - ✅ 1.6. 回答検証 ([Q-003](261226-mingw-path-order-discussion.md#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い)・[Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象))、簡易 ADR 反映、WBS 見直し
    - ✅ 1.7. 最終仕様と実物の照合 (導入済みの Git 2.56.0.windows.3、採用版 2.56.1.2、`Start-VSCode-With-Env.ps1`) と追加質問 (Q-006〜Q-009) の作成
    - ✅ 1.8. ユーザー回答の受付と記録 (版 4: Q-006〜Q-009)
    - ✅ 1.9. 回答検証、簡易 ADR 反映、WBS 見直し (Q-006〜Q-009 解決、起動スクリプトの変更方法を確認する Q-010 を追加)
    - ✅ 1.10. ユーザー回答の受付と記録 (版 5: Q-010)
    - ✅ 1.11. 回答検証、簡易 ADR 反映、WBS 見直し
- ✅ 2. 前提合意と残懸念の解消 (第 1 ゲート: 追加質問のため再実施し、自動通過)
    - ✅ 2.1. 全論点の未解決事項・質問の解消確認
    - ✅ 2.2. 方針確定・簡易 ADR 一致確認・合意版記録
- ✅ 3. 最終仕様 (`design.md`) の作成と承認の受付 (第 2 ゲート)
    - ✅ 3.1. 最終仕様 (`261226-mingw-path-order-design.md`) の改版
    - ✅ 3.2. 受入条件と整合性の確認
    - ✅ 3.3. 最終仕様の承認の受付 (第 2 ゲート)
- ✅ 4. 承認された最終仕様に従った作業の実施
    - ✅ 4.1. 合意範囲の対象ファイル更新
    - ✅ 4.2. 正本ドキュメント・コード コメントへの永続的知見の反映
    - ✅ 4.3. 局所テストおよび機械的検証 (`tests\Run-Tests.ps1`、文字コード・改行コード確認) の実施
    - ✅ 4.4. 受入条件への適合確認 (受入条件 6 は c-mod-main-wsl の報告で確認)
    - ✅ 4.5. 簡易 ADR (`lightadr.md`) の最終確認
    - ✅ 4.6. 残課題一覧 (`backlog.md`) の再構築と整理
- ✅ 5. 成果物の承認の受付 (第 3 ゲート)
    - ✅ 5.1. 成果物・検証結果・残課題の提示
    - ✅ 5.2. 成果物の承認の受付 (第 3 ゲート・終了処理)

## 対象と参照資料

対象成果物: `subscripts/Add-MinGW-Path.{ps1,cmd}`、`subscripts/Remove-MinGW-Path.{ps1,cmd}`、`subscripts/config/packages.psd1`、`subscripts/Devbin/Platform/UserPath.ps1`、回帰テスト (`tests/`)、関連ドキュメント (`docs/Install-Bin.md`、`docs/Update-MinGW-Profile.md`、`docs/packages-psd1-specification.md`)、c-modernization-kit の `app/general/bin_internal/Start-VSCode-With-Env.ps1` とその自己テスト、関連ドキュメント (担当は c-mod-main-wsl)

今回の対象範囲: `C:\ProgramData\<ユーザー名>\devbin-win\bin\git\usr\bin` が `C:\WINDOWS\system32` より前に `PATH` へ配置されることによる `tar.exe` 等のコマンド衝突の再発防止策の検討

書き込み可能な検討文書: この文書、`261226-mingw-path-order-discussion.md`、`261226-mingw-path-order-lightadr.md`、`261226-mingw-path-order-backlog.md` (必要時)

参照資料と版:

- ユーザー提示の事象・対処メモ (2026-12-26)
- [AGENTS.md](../../../AGENTS.md)
- [packages.psd1](../../../subscripts/config/packages.psd1) (46 行目付近: `git` 定義)
- [Add-MinGW-Path.ps1](../../../subscripts/Add-MinGW-Path.ps1)
- [Add-MinGW-Path.cmd](../../../subscripts/Add-MinGW-Path.cmd)
- [Remove-MinGW-Path.ps1](../../../subscripts/Remove-MinGW-Path.ps1)
- [Remove-MinGW-Path.cmd](../../../subscripts/Remove-MinGW-Path.cmd)
- [Update-MinGW-Profile.ps1](../../../subscripts/Update-MinGW-Profile.ps1)
- [UserPath.ps1](../../../subscripts/Devbin/Platform/UserPath.ps1)
- [Install-Bin.md](../../Install-Bin.md) (660〜707 行目付近)
- [Update-MinGW-Profile.md](../../Update-MinGW-Profile.md)

## 観点別の確認

| 観点 | 状態 | 根拠・関連 Q |
| --- | --- | --- |
| 目的・利用者 | 確認済み | ユーザー提示事象と [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲)・[Q-002](261226-mingw-path-order-discussion.md#q-002-add-mingw-path-での-gitusrbin-配置方針) (LADR-001、LADR-002) |
| 範囲・境界 | 確認済み | [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲)・[Q-004](261226-mingw-path-order-discussion.md#q-004-テストとドキュメント更新の範囲)・[Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象) (LADR-001、LADR-003、LADR-004)、[Q-006](261226-mingw-path-order-discussion.md#q-006-gitucrt64bin-だけを持つ-git-への対応)、[Q-009](261226-mingw-path-order-discussion.md#q-009-c-modernization-kit-の-vs-code-起動スクリプトの扱い) (LADR-001)、[Q-010](261226-mingw-path-order-discussion.md#q-010-vs-code-起動スクリプトの変更方法) (LADR-006) |
| 入力・根拠 | 確認済み | 上記「参照資料と版」を実ファイルで確認済み (`packages.psd1` は `git\usr\bin` を含めず、`Add-MinGW-Path.{ps1,cmd}` が `git\usr\bin` を先頭追加している事実を確認)、[Q-006](261226-mingw-path-order-discussion.md#q-006-gitucrt64bin-だけを持つ-git-への対応) (LADR-005) |
| 整合性・依存関係 | 確認済み | [Q-002](261226-mingw-path-order-discussion.md#q-002-add-mingw-path-での-gitusrbin-配置方針) で末尾追加 (`Append`) に決定し、Windows 標準優先と `awk`/`diff`/`grep` 利用の両立方針を確定 (LADR-002)、[Q-007](261226-mingw-path-order-discussion.md#q-007-gitexe-があるフォルダーを追加する位置) (LADR-002) |
| 実現性・例外 | 確認済み | [Q-003](261226-mingw-path-order-discussion.md#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い)・[Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象) で既存エントリおよび再インストール時の扱いを確定 (LADR-004)、[Q-008](261226-mingw-path-order-discussion.md#q-008-ユーザー-path-から-gitusrbin-を除去する時点) (LADR-004) |
| 受入条件・検証 | 確認済み | [Q-004](261226-mingw-path-order-discussion.md#q-004-テストとドキュメント更新の範囲) で回帰テスト追加とドキュメント更新を決定 (LADR-003) |

## 質問一覧

| Q-ID | 論点 | 状態 | 依存・関連 | 反映先の決定 |
| --- | --- | --- | --- | --- |
| [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲) | 対応の対象範囲 | 解決済み | なし | LADR-001 |
| [Q-002](261226-mingw-path-order-discussion.md#q-002-add-mingw-path-での-gitusrbin-配置方針) | `Add-MinGW-Path` での `git\usr\bin` 配置方針 | 解決済み | [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲) | LADR-002 |
| [Q-003](261226-mingw-path-order-discussion.md#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い) | 既存 `PATH` に `git\usr\bin` が含まれていた場合の扱い | 解決済み | [Q-002](261226-mingw-path-order-discussion.md#q-002-add-mingw-path-での-gitusrbin-配置方針)、[Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象) | LADR-004 |
| [Q-004](261226-mingw-path-order-discussion.md#q-004-テストとドキュメント更新の範囲) | テストとドキュメント更新の範囲 | 解決済み | [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲) | LADR-003 |
| [Q-005](261226-mingw-path-order-discussion.md#q-005-git-個別再インストール時に適正化する対象) | `git` 個別再インストール時に適正化する対象 | 解決済み | [Q-001](261226-mingw-path-order-discussion.md#q-001-対応の対象範囲)、[Q-003](261226-mingw-path-order-discussion.md#q-003-既存-path-に-gitusrbin-が含まれていた場合の扱い) | LADR-001、LADR-004 |
| [Q-006](261226-mingw-path-order-discussion.md#q-006-gitucrt64bin-だけを持つ-git-への対応) | 新しい Git のフォルダー構成への対応 | 解決済み | Q-001、Q-002 | LADR-001、LADR-005 |
| [Q-007](261226-mingw-path-order-discussion.md#q-007-gitexe-があるフォルダーを追加する位置) | `git.exe` があるフォルダーの追加位置 | 解決済み | Q-002、Q-006 | LADR-002 |
| [Q-008](261226-mingw-path-order-discussion.md#q-008-ユーザー-path-から-gitusrbin-を除去する時点) | ユーザー `PATH` から除去する時点 | 解決済み | Q-005 | LADR-004 |
| [Q-009](261226-mingw-path-order-discussion.md#q-009-c-modernization-kit-の-vs-code-起動スクリプトの扱い) | c-modernization-kit の起動スクリプトの扱い | 解決済み | Q-001 | LADR-001 |
| [Q-010](261226-mingw-path-order-discussion.md#q-010-vs-code-起動スクリプトの変更方法) | 起動スクリプトの変更方法 | 解決済み | Q-009 | LADR-006 |

## 対象成果物と合意版

最終仕様の設計書: `261226-mingw-path-order-design.md`

検討用 Markdown の合意版 (第 1 ゲート): 版 6 (2026-12-27 09:17 自動通過)

最終仕様の合意版 (第 2 ゲート): 承認済み (2026-12-27 09:35、最終更新 2026-12-27 の改版)

更新予定の成果物 (devbin-win):

- `subscripts/Add-MinGW-Path.ps1`、`subscripts/Add-MinGW-Path.cmd`
- `subscripts/Remove-MinGW-Path.ps1`、`subscripts/Remove-MinGW-Path.cmd`
- `subscripts/config/packages.psd1`、`subscripts/Devbin/Platform/UserPath.ps1`
- `tests/AddMinGWPath.Tests.ps1` (新規)、`tests/ManagedPath.Tests.ps1`、`tests/Catalog.Tests.ps1`
- `docs/Install-Bin.md`、`docs/Update-MinGW-Profile.md`、`docs/packages-psd1-specification.md`

更新予定の成果物 (c-modernization-kit、担当は c-mod-main-wsl):

- `app/general/bin_internal/Start-VSCode-With-Env.ps1`
- `app/general/bin_test/git_binary_paths_selftest.ps1`
- `app/general/docs/skill-guide/08-dev-environment/wsl-mingw.md`

受入条件: 最終仕様の「受入条件」の 7 項目とします。

## 経緯

| 日時 (JST) | 出来事 | 内容・参照先 |
| --- | --- | --- |
| 2026-12-26 21:44 | 案件の開始 | ユーザー依頼に基づき、既存コード・ドキュメントの事実確認を実施し、全体管理文書と検討用 Markdown (版 1) を作成 |
| 2026-12-27 08:28 | 回答検証と追加質問 (版 2) | Q-001/Q-002/Q-004 を解決し `lightadr.md` (LADR-001〜LADR-003) を作成。Q-003 の補足を照合し、具体動作を確認する Q-005 を追加 |
| 2026-12-27 08:41 | 回答検証と第 1 ゲート通過 (版 3) | Q-005 回答 A を受領し Q-003・Q-005 を解決、`lightadr.md` (LADR-001 更新・LADR-004 追加) を反映。全 6 観点の確認完了により第 1 ゲートを自動通過し、`261226-mingw-path-order-design.md` を作成 |
| 2026-12-27 08:58 | 担当の引き継ぎと追加質問 (版 4) | ユーザーの指示により claude code が推進を引き継ぎ、c-mod-main-wsl へ進め方を相談。最終仕様と実物を照合して前提の相違を確認したため、第 2 ゲートの提示前にフェーズ 1 へ戻り、Q-006〜Q-009 を追加 |
| 2026-12-27 08:59 | 進め方の合意と影響の確認 | c-mod-main-wsl と進め方を合意 (`feature/toolchain-refresh` から別ブランチを作り、別の作業フォルダーで実装とテストを行う。main への取り込みは 261226-toolchain-refresh の公開後。評価済みの配布物と `packages` は変更しない)。末尾に追加した場合の `make` への影響を子プロセスで確かめ、Q-009 の説明を補強 |
| 2026-12-27 09:09 | 回答検証と追加質問 (版 5) | Q-006〜Q-009 の回答を受領して解決し、LADR-001、LADR-002、LADR-004 を更新、LADR-005 を追加。起動スクリプトの並びごとに `make` の動作を確かめ、変更方法を確認する Q-010 を追加 |
| 2026-12-27 09:17 | 回答検証と第 1 ゲート再通過 (版 6) | Q-010 の回答 A を受領して解決し、LADR-006 を追加。全 6 観点の確認を終え、第 1 ゲートを自動通過。`261226-mingw-path-order-design.md` を改版し、第 2 ゲートの承認を依頼 |
| 2026-12-27 09:18 | 最終仕様の案の補足 | c-mod-main-wsl が起動スクリプトの担当を了承。提案を受け、`git\bin` の要素の判定方法、自己テストの 3 条件、実際のビルドとテストの対象を最終仕様の案に追記 (第 2 ゲートの承認前) |
| 2026-12-27 09:35 | 第 2 ゲート通過 | ユーザーが対話セッションで最終仕様を承認。devbin-win 側の実装に着手 |
| 2026-12-27 09:41 | devbin-win 側の実装完了 | `feature/mingw-path-order` のコミット `e4bae42` に実装、テスト、文書をまとめ、残課題 3 件を記録。成果物の承認を依頼。受入条件 6 (c-modernization-kit) は未実施 |
| 2026-12-27 09:51 | 残課題の対処の指示 | ユーザーの指示「残件は可能な限り、この案件内で対処」により、BL-001〜BL-003 を対象に追加。最終仕様を改版し、実装を再開 |
| 2026-12-27 09:55 | 残課題の解消 | BL-001〜BL-003 を `df90f41` と `2d49979` で解消し、最終仕様と LADR-004 を更新、LADR-007 を追加。残課題がなくなったため backlog.md を削除。成果物の承認を依頼 |
| 2026-12-27 10:35 | devbin-win 側の成果物の承認 | ユーザーが対話セッションで devbin-win 側の成果物を承認し、案件の記録のコミットと、261226-toolchain-refresh の公開後のプッシュ、プル リクエスト、main への取り込みを許可。受入条件 6 の結果を待って案件を完了する |
| 2026-12-27 13:04 | 261226-toolchain-refresh の公開 | 公開 (main `9899aa7`、`v20261227.0.0`) を確認。許可に従い、devbin-win 側の変更をプル リクエストで main へ取り込む |
| 2026-12-27 18:28 | make の 1 行のコマンドの扱い | PR #6 で main (`30b957b`) へ取り込んだ後、`make` が bash を通さずに起動するコマンドでは Windows 標準の `find` や `sort` が使われることを確認。c-modernization-kit の make ファイル 1,170 件に該当はなし。説明書への追記を `1b83ac8` に用意 (未プッシュ) |
| 2026-12-27 19:34 | 説明書への追記の公開 | ユーザーの許可を受け、`1b83ac8` をプル リクエスト #7 で main (`b0df34a`) へ取り込んだ |
| 2026-12-27 19:41 | 起動スクリプトの前後の比較 | c-mod-main-wsl から、`app/calc` と `app/calc.net` の結果が前後で同じとの報告を受領。残りは makefw の `bin_test` の Windows での再確認と、起動スクリプトのコミット、取り込み |
| 2026-12-27 20:01 | 受入条件 6 の確認 | makefw のテストの修正が Windows でも合格したとの報告を受け、受入条件 6 を満たすと判断。残りは c-modernization-kit の main への取り込み |
| 2026-12-27 22:49 | 完了の条件の決定 | ユーザーが、c-mod-main-wsl の完了の宣言を条件に、案件の完了、最後の記録の main への取り込み、未追跡の記録と作業フォルダーの片付けを許可 |
| 2026-12-28 20:44 | 案件の完了 | c-mod-main-wsl から担当分の完了の連絡を受け、c-modernization-kit の main (`e6bfa145`) に変更が入ったことを GitHub で確認。ユーザーの許可した条件を満たしたため、案件を完了とした |

## 反映と検証の記録

### devbin-win

ブランチ `feature/mingw-path-order` のコミット `e4bae42`、`df90f41`、`2d49979` を、プル リクエスト #6 で main (`30b957b`) へ取り込みました。`make` の 1 行のコマンドについての `docs/Install-Bin.md` への追記 (`1b83ac8`) は、プル リクエスト #7 で main (`b0df34a`) へ取り込みました。対応箇所は「更新予定の成果物 (devbin-win)」と `tests/Platform.Tests.ps1` です。

| 受入条件 | 結果 | 確認した内容 |
| --- | --- | --- |
| 1. Add-MinGW-Path の並び | 合格 | `tests/AddMinGWPath.Tests.ps1` の 38 件。WSL の `bash.exe` が先に見つかる環境で小さな makefile を実行し、変更前 (`e4bae42`) は一覧が空、変更後は正しいことを確認 |
| 2. 実物の Git 2.56.1.2 | 合格 | `.ps1` と `.cmd` で、`tar`、`find`、`sort`、`curl` は Windows 標準、`awk`、`diff`、`grep` は Git 同梱のものが見つかる |
| 3. Remove-MinGW-Path | 合格 | 3 つのフォルダーを除去し、`!` や `(x86)` を含む要素と `git\bin` を残す |
| 4. ユーザー `PATH` からの除去 | 合格 | `tests/ManagedPath.Tests.ps1` と、実際の `packages.psd1` を使った計算で確認。実際の導入と、ユーザー環境変数の書き換えは行っていない |
| 5. 全テスト | 合格 | 全 20 ファイル、509 件。`%TEMP%` の中の複製でも 509 件が合格し、`tests` は 22 ファイルのまま。`tests\Run-Tests.ps1` ではなく、ファイルごとの並列実行 |
| 6. c-modernization-kit | 合格 | 担当は c-mod-main-wsl (結果は同セッションの報告による)。自己テストは合格 (`WindowsApps` の `bash.exe` は模擬)。`app/calc` (検証機) は前後とも 56 件合格。`app/calc.net` は前後とも 23 件合格 (検証機に .NET SDK がないため、別の Windows の PC で実施)。makefw の `bin_test` は、変更後だけ `test_build_signature.py` の 1 件が失敗し、テストを修正。修正後の 11 件は Linux と Windows で合格 (`bin_test` 全体の再実行の報告はなし)。ほかの失敗 3 件は変更前からあるもの。`resolve_app_deps.sh` が見つからない失敗が 1 回あり、再発なし、原因は不明。起動スクリプトの変更と makefw のテストの修正は main へ取り込み済み |
| 7. 文字コードと改行コード | 合格 | 変更した 13 ファイルを確認 |

残課題 3 件 (LADR-007) は、すべてこの案件で解消しました。残る制限として、`.cmd` は `PATH` が 7,300 文字前後を超えると、cmd.exe の行の長さの上限により正しく動きません (変更前の `Add-MinGW-Path.cmd` は 8,000 文字前後)。PowerShell 版には影響せず、`docs/Install-Bin.md` に記載しました。

### c-modernization-kit

起動スクリプト、自己テスト、文書の 3 ファイルの変更 (`a5941ed9`) が、main (`e6bfa145`) に入りました。取り込み前の CI (実行 52228402488) は合格しています。main の CI (実行 52287877469) は、この記録の時点では実行中です。

起動スクリプトが WSL の `bash.exe` より Git の `bash.exe` を優先することは、模擬のファイルで確かめたもので、実物では確かめていません。

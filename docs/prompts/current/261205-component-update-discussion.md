<!--
生成元: agree-before-implement スキル
文書種別: discussion
最終更新日時: 2026-12-05 16:48:09 JST
最終更新エージェント: codex
稼働 OS: Windows
関連文書: 261205-component-update-overview.md、同接頭辞の discussion.md、lightadr.md、design.md（未作成または削除の場合あり）
再開手順: スキルを読み、overview の CURRENT と discussion の回答を確認してください。
-->

# 261205 コンポーネント更新 検討

## 明確化のための確認項目

### Q-001 更新候補に含めるリリース系列

**Status** 解決済み

**Context**  
.NET SDK の定義名は dotnet10sdk です。Microsoft は 10 LTS と 11 STS の両方をサポートしています。Node.js は定義が 26.12.1、公式の Latest LTS が 26.14.0 で、27 は Alpha です。[.NET](https://dotnet.microsoft.com/en-us/download/dotnet)・[Node.js](https://nodejs.org/en/about/previous-releases)

**Question**  
現行系列より新しい安定系列がある場合、一覧にどこまで載せますか。

**Answer**（単一選択）

- [x] A（推奨）現行系列の更新と、別系列への移行候補を別欄に載せる。例：.NET 10 SDK の更新と 11 SDK への移行を区別する。
- [ ] B 現行系列の更新だけを載せる。例：.NET 10 SDK のみ比較する。
- [ ] C その他（対象系列やプレビュー版の扱いを記入）
- [ ] X 意図不明（質問の再提示を希望）

その他の回答 / 補足：マイナーとメジャー更新の双方をチェックする（対話での補足）。

**Recommendation**  
A を推奨します。同じ系列で適用できる更新を選びつつ、定義名や依存関係の見直しを伴う移行も検討できます。


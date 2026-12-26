# コンポーネント更新可否一覧（2026-12-05 JST）

全 64 定義のうち、更新候補ありは **42 件**、公開された安定版に更新なしは **21 件**、既知の回帰により更新不可は **1 件**、確認不能は **0 件**です。現行メジャー内は 40 件、上位メジャーは 6 件あり、このうち 4 件には両方の候補があります。

比較元は [packages.psd1](../../../subscripts/config/packages.psd1) の定義値です。配布元の公開メタデータから安定版を比較しました。「なし」は調査日に確認した対象配布元の範囲を示します。確認日はすべて 2026 年の日本時間です。Windows 配布形式や依存条件は適用判断のためのメモで、実機での更新検証は行っていません。

| ShortName | 定義版 | 現行メジャー内の更新候補 | 上位メジャー候補 | 配布形式・判断材料 | 根拠 | 確認日 |
| --- | --- | --- | --- | --- | --- | --- |
| pwsh | 7.6.6 | 7.7.0 | なし | 配布物 PowerShell-7.7.0-win-x64.zip 7.6 系を維持する場合は 7.6.10。 | [配布元](https://github.com/PowerShell/PowerShell/releases) | 12-05 |
| git | 2.56.0.4 | 2.56.1.2 | なし | 配布物 PortableGit-2.56.1.2-64-bit.7z.exe | [配布元](https://github.com/git-for-windows/git/releases) | 12-05 |
| vscode | 1.143.1 | 1.149.0 | なし | stable / win32-x64-archive。 | [配布元](https://update.code.visualstudio.com/api/releases/stable) | 12-05 |
| nodejs | 26.12.1 | 26.14.0 | なし | win-x64-zip。 | [配布元](https://nodejs.org/dist/index.json) | 12-05 |
| get-pip | 26.2.2 | 26.3 | なし | 現行方式のソース配布 pip-26.3.tar.gz を確認。 | [配布元](https://pypi.org/pypi/pip/json) | 12-05 |
| python | 3.14.9 | 3.15.2 | なし | 3.14 系を維持する場合は 3.14.10。3.15 はマイナー更新だが、組み込み Python とネイティブ wheel の ABI を再確認。 | [配布元](https://www.python.org/downloads/windows/) | 12-05 |
| jdk | 25.0.4.1 | 25.0.5.1 | なし | Microsoft Build の Windows x64 ZIP・LTS 系列で比較。 | [配布元](https://learn.microsoft.com/en-us/java/openjdk/download) | 12-05 |
| dotnet10sdk | 10.0.403 | 10.0.404 | 11.0.100 | Windows x64 SDK。11 に移行する場合は定義名 dotnet10sdk も要検討。 | [配布元](https://builds.dotnet.microsoft.com/dotnet/release-metadata/releases-index.json) | 12-05 |
| go | 1.27.4 | なし | なし | Windows amd64 ZIP。 | [配布元](https://go.dev/dl/?mode=json&include=all) | 12-05 |
| vc-runtime | 14.44.35211 | 14.52.37029.0 | なし | x64 再頒布パッケージ。14.44 から 14.52 への系列変更。 | [配布元](https://github.com/microsoft/winget-pkgs/tree/master/manifests/m/Microsoft/VCRedist/2015%2B/x64) | 12-05 |
| pnpm | 12.5.1 | 12.26.0 | なし | npm 配布。要求 {'node': '>=18'} | [配布元](https://registry.npmjs.org/pnpm) | 12-05 |
| antfu-ni | 30.5.0 | 30.6.0 | なし | npm 配布。要求 {'node': '>=20.19.0'} | [配布元](https://registry.npmjs.org/@antfu/ni) | 12-05 |
| nuget | 7.9.0 | なし | 8.0.0 | nuget.exe の ReleasedAndBlessed 版。 | [配布元](https://dist.nuget.org/tools.json) | 12-05 |
| vswhere | 3.1.7 | なし | なし | 配布物 vswhere.exe | [配布元](https://github.com/microsoft/vswhere/releases) | 12-05 |
| vsbt | 14.44 | 14.52 | なし | MSVC 版で比較。14.52 は Visual Studio 2026（v145）。現行は VS 2022（v143）・SDK 26100 指定で、セットアップの変更要否を要確認。 | [配布元](https://learn.microsoft.com/en-us/cpp/overview/what-s-new-for-msvc) | 12-05 |
| cmake | 4.3.5 | 4.5.1 | なし | 配布物 cmake-4.5.1-windows-x86_64.zip | [配布元](https://github.com/Kitware/CMake/releases) | 12-05 |
| mingw64-gcc-libs | 16.2.0-3 | 16.2.0-7 | なし | mingw64 の mingw-w64-x86_64-gcc-libs-16.2.0-7-any.pkg.tar.zst | [配布元](https://repo.msys2.org/mingw/mingw64/) | 12-05 |
| mingw64-libiconv | 1.19-1 | 1.19.1-1 | なし | mingw64 の mingw-w64-x86_64-libiconv-1.19.1-1-any.pkg.tar.zst | [配布元](https://repo.msys2.org/mingw/mingw64/) | 12-05 |
| mingw64-gettext-runtime | 1.0-1 | なし | なし | mingw64 の mingw-w64-x86_64-gettext-runtime-1.0-1-any.pkg.tar.zst | [配布元](https://repo.msys2.org/mingw/mingw64/) | 12-05 |
| make | 4.4.1-5 | 4.4.1-7 | なし | mingw64 の mingw-w64-x86_64-make-4.4.1-7-any.pkg.tar.zst | [配布元](https://repo.msys2.org/mingw/mingw64/) | 12-05 |
| nasm | 3.02 | なし | なし | Stable は 3.02。 | [配布元](https://www.nasm.us/) | 12-05 |
| strawberry-perl | 5.42.3.1 | なし | なし | 配布物 strawberry-perl-5.42.3.1-64bit-portable.zip | [配布元](https://github.com/StrawberryPerl/Perl-Dist-Strawberry/releases) | 12-05 |
| winflexbison | 2.5.25 | 2.5.26 | なし | 配布物 win_flex_bison-2.5.26.zip | [配布元](https://github.com/lexxmark/winflexbison/releases) | 12-05 |
| clang-format | 23.1.1 | 23.1.7 | なし | 配布物 clang+llvm-23.1.7-x86_64-pc-windows-msvc.tar.xz | [配布元](https://github.com/llvm/llvm-project/releases) | 12-05 |
| libclang | 18.1.1 | なし | なし | libclang-18.1.1-py2.py3-none-win_amd64.whl | [配布元](https://pypi.org/pypi/libclang/json) | 12-05 |
| editorconfig-checker | 3.7.0 | 3.11.3 | 4.0.2 | 3.11.3 は ec-windows-amd64.zip を提供。4.0.2 は editorconfig-checker-windows-amd64.zip に変更。取得 URL とアーカイブ名、内部 EXE の抽出・改名設定を要照合。 | [配布元](https://github.com/editorconfig-checker/editorconfig-checker/releases) | 12-05 |
| yamllint | 1.38.0 | なし | なし | yamllint-1.38.0-py3-none-any.whl | [配布元](https://pypi.org/pypi/yamllint/json) | 12-05 |
| textlint | 15.8.0 | なし | 16.1.4 | npm 配布。要求 {'node': '>=22.12.0'} | [配布元](https://registry.npmjs.org/textlint) | 12-05 |
| rg | 16.0.0 | なし | なし | 配布物 ripgrep-16.0.0-x86_64-pc-windows-msvc.zip | [配布元](https://github.com/BurntSushi/ripgrep/releases) | 12-05 |
| cloc | 2.10 | 2.12 | なし | 配布物 cloc-2.12.exe | [配布元](https://github.com/AlDanial/cloc/releases) | 12-05 |
| innoextract | 1.9 | なし | なし | 配布物 innoextract-1.9-windows.zip | [配布元](https://github.com/dscharrer/innoextract/releases) | 12-05 |
| opencppcoverage | 0.9.9.0 | なし | なし | 配布物 OpenCppCoverageSetup-x64-0.9.9.0.exe | [配布元](https://github.com/OpenCppCoverage/OpenCppCoverage/releases) | 12-05 |
| reportgenerator | 5.5.11 | 5.6.2 | なし | 配布物 ReportGenerator_5.6.2.zip | [配布元](https://github.com/danielpalme/ReportGenerator/releases) | 12-05 |
| pandoc | 3.11 | 3.14 | なし | 配布物 pandoc-3.14-windows-x86_64.zip | [配布元](https://github.com/jgm/pandoc/releases) | 12-05 |
| pandoc-crossref | 0.3.25a | 0.3.26b | なし | 配布物 pandoc-crossref-Windows-X64.7z 公式記載で Windows X64 版は Pandoc 3.14 でビルド。 | [配布元](https://github.com/lierdakil/pandoc-crossref/releases) | 12-05 |
| doxygen | 1.17.0 | 更新不可（1.18.0） | なし | C 関数の自己参照を誤検出する回帰のため 1.17.0 固定。 | [配布元](https://github.com/doxygen/doxygen/releases/tag/Release_1_18_0) | 12-05 |
| doxybook2 | 1.6.1 | なし | なし | 配布物 doxybook2-windows-win64-v1.6.1.zip | [配布元](https://github.com/Antonz0/doxybook2/releases) | 12-05 |
| widdershins | 4.0.1 | なし | なし | npm 配布。engines 指定なし。 | [配布元](https://registry.npmjs.org/widdershins) | 12-05 |
| markitdown | 0.1.8 | 0.1.10 | なし | markitdown-0.1.10-py3-none-any.whl | [配布元](https://pypi.org/pypi/markitdown/json) | 12-05 |
| mkdocs | 1.6.1 | なし | なし | mkdocs-1.6.1-py3-none-any.whl | [配布元](https://pypi.org/pypi/mkdocs/json) | 12-05 |
| mkdocs-material | 9.7.7 | 9.8.2 | なし | mkdocs_material-9.8.2-py3-none-any.whl | [配布元](https://pypi.org/pypi/mkdocs-material/json) | 12-05 |
| markdown-callouts | 0.4.0 | なし | なし | markdown_callouts-0.4.0-py3-none-any.whl | [配布元](https://pypi.org/pypi/markdown-callouts/json) | 12-05 |
| mkdocs-awesome-nav | 3.3.0 | なし | なし | mkdocs_awesome_nav-3.3.0-py3-none-any.whl | [配布元](https://pypi.org/pypi/mkdocs-awesome-nav/json) | 12-05 |
| marp-cli | 4.5.1 | なし | なし | npm 配布。要求 {'node': '>=18'} | [配布元](https://registry.npmjs.org/@marp-team/marp-cli) | 12-05 |
| mermaid-cli | 11.17.0 | 11.17.1 | 12.2.0 | npm 配布。要求 {'node': '&gt;=22.13.0'}（12.2.0） Puppeteer の peer 依存は 11.17.1 が 23～25 系、12.2.0 が 25 系。どちらも 26 系は範囲外。Edge での描画は未検証。 | [配布元](https://registry.npmjs.org/@mermaid-js/mermaid-cli) | 12-05 |
| graphviz | 16.1.0 | 16.1.2 | なし | Windows win64 ZIP。 | [配布元](https://graphviz.org/download/) | 12-05 |
| plantuml | 1.2026.8 | 1.2026.10 | なし | 配布物 plantuml-1.2026.10.jar | [配布元](https://github.com/plantuml/plantuml/releases) | 12-05 |
| inkscape | 1.4.4 | なし | なし | 公式の安定版リンクは 1.4.4。 | [配布元](https://inkscape.org/release/) | 12-05 |
| ffmpeg | 9.0.1 | 9.1 | なし | 配布物 ffmpeg-9.1-essentials_build.zip | [配布元](https://github.com/GyanD/codexffmpeg/releases) | 12-05 |
| udev-gothic-hsrf-jpdoc-em | 2.2.0.1 | なし | なし | 配布物 UDEVGothic_HSRF_EM_v2.2.0.1.zip | [配布元](https://github.com/Hondarer/udev-gothic-rf/releases) | 12-05 |
| puppeteer | 25.11.0 | 25.19.0 | 26.0.0 | npm 配布。要求 {'node': '>=22.12.0'} | [配布元](https://registry.npmjs.org/puppeteer) | 12-05 |
| minisearch | 7.2.0 | なし | なし | npm 配布。engines 指定なし。 | [配布元](https://registry.npmjs.org/minisearch) | 12-05 |
| plantuml-core | 1.2026.8 | 1.2026.10 | なし | npm 配布。engines 指定なし。 | [配布元](https://registry.npmjs.org/@plantuml/core) | 12-05 |
| sharp | 0.35.4 | 0.35.6 | なし | npm 配布。要求 {'node': '>=20.9.0'} | [配布元](https://registry.npmjs.org/sharp) | 12-05 |
| minimist | 1.2.8 | なし | なし | npm 配布。engines 指定なし。 | [配布元](https://registry.npmjs.org/minimist) | 12-05 |
| gh | 2.102.1 | 2.106.1 | なし | 配布物 gh_2.106.1_windows_amd64.zip | [配布元](https://github.com/cli/cli/releases) | 12-05 |
| glab | 1.118.0 | 1.135.0 | なし | 公式リリース資産 glab_1.135.0_windows_amd64.zip。 | [配布元](https://gitlab.com/gitlab-org/cli/-/releases/v1.135.0) | 12-05 |
| copilot | 1.0.114 | 1.0.121 | なし | 配布物 copilot-win32-x64.zip | [配布元](https://github.com/github/copilot-cli/releases) | 12-05 |
| agy | 1.5.12 | 1.5.25 | なし | 配布物 agy_cli_windows_x64.zip | [配布元](https://github.com/google-antigravity/antigravity-cli/releases) | 12-05 |
| claude | 2.1.311 | 2.1.337 | なし | ネイティブ CLI の公式 latest と npm の版が一致。 | [配布元](https://downloads.claude.ai/claude-code-releases/latest) | 12-05 |
| kiro-cli | 3.7.1 | 3.8.1 | なし | 版別の Windows x64 MSI URL に HEAD で HTTP 200 を確認。 | [配布元](https://kiro.dev/changelog/cli/) | 12-05 |
| pstools | 2.52 | 2.55 | なし | 定義値は DownloadVersion。公式 ZIP 内の psversion.txt から定義の正規表現で 2.55 を取得。 | [公式 ZIP](https://download.sysinternals.com/files/PSTools.zip) | 12-05 |
| nkf | 2.1.5 | なし | なし | 配布物 nkf-bin-v2_1_5-windows.zip | [配布元](https://github.com/Hondarer/nkf-bin/releases) | 12-05 |
| iconv | 1.19-1 | 1.19.1-1 | なし | mingw64 の mingw-w64-x86_64-iconv-1.19.1-1-any.pkg.tar.zst | [配布元](https://repo.msys2.org/mingw/mingw64/) | 12-05 |

PsTools の調査対象 ZIP は 5,150,080 バイト、SHA-256 は `740AC6FB1131E51E3698615388143E2A43FF45D65B8169BE20EA8A40AAA6EFB3` です。版の判定には同梱の psversion.txt の記載「PsTools Version in this package: 2.55」を使用しました。

## 確認結果と適用時の判断

| 対象 | 確認結果 | 適用時の判断 |
| --- | --- | --- |
| Mermaid CLI / Puppeteer | Mermaid CLI 11.17.1 は Puppeteer 23～25 系、12.2.0 は 25 系を依存範囲に指定しています。[11.17.1](https://registry.npmjs.org/@mermaid-js/mermaid-cli/11.17.1)・[12.2.0](https://registry.npmjs.org/@mermaid-js/mermaid-cli/12.2.0) | 現行の Puppeteer 25.11.0 と更新候補 25.19.0 はどちらの条件も満たします。26.0.0 は両方の範囲外です。採用する組み合わせで Edge による図の出力を確認します。 |
| editorconfig-checker | 3.11.3 は現行と同名の ec-windows-amd64.zip を提供しています。4.0.2 の配布名は editorconfig-checker-windows-amd64.zip です。[3.11.3](https://github.com/editorconfig-checker/editorconfig-checker/releases/tag/v3.11.3)・[4.0.2](https://github.com/editorconfig-checker/editorconfig-checker/releases/tag/v4.0.2) | 4.0.2 を選ぶ場合は取得 URL を変更し、保存名と ArchivePattern、ZIP 内の EXE 名と FilePattern・RenameFiles の対応を確認します。 |
| Python | 3.14.10 は現行 3.14 系のパッチ更新、3.15.2 は次のマイナー系列です。[Windows 版の配布一覧](https://www.python.org/downloads/windows/) | 3.14 系を維持する場合は 3.14.10 が候補です。3.15.2 を選ぶ場合は、組み込み Python 向けのネイティブ wheel が依存分もそろい、オフラインで導入・読み込みできることを確認します。 |
| Visual Studio Build Tools | 現行定義は VS 2022 の MSVC 14.44（v143）と Windows SDK 26100 を指定しています。MSVC 14.52（v145）は VS 2026 のツールセットです。[MSVC 14.52 のリリース情報](https://learn.microsoft.com/en-us/cpp/overview/what-s-new-for-msvc) | 14.52 を選ぶ場合は、セットアップが VS 2026 のツールセットを検出・配置できるか、指定 SDK と組み合わせてビルドできるかを確認します。 |
| .NET SDK | 定義名は dotnet10sdk です。10 系には 10.0.404、上位系列には 11.0.100 があります。[SDK のリリース情報](https://builds.dotnet.microsoft.com/dotnet/release-metadata/releases-index.json) | 10 系を維持する場合は 10.0.404 が候補です。11 系へ移行する場合は、定義名とその参照先の扱いを決めてから適用します。 |
| Pandoc / pandoc-crossref | pandoc-crossref 0.3.26b の Windows X64 版は Pandoc 3.14 でビルドされています。[リリース情報](https://github.com/lierdakil/pandoc-crossref/releases/tag/v0.3.26b) | 両方を更新する場合はこの組み合わせを選べます。適用時は相互参照を含む文書で変換結果を確認します。 |
| Doxygen | 最新正式版 1.18.0 では非再帰の C 関数が References と Referenced by で自身を参照し、コールグラフに自己ループが生じます。修正はマージ済みで、Issue の状態は fixed but not released です。[Issue #12385](https://github.com/doxygen/doxygen/issues/12385)・[修正 PR #12304](https://github.com/doxygen/doxygen/pull/12304) | 1.17.0 を維持します。1.19.0 以降の正式版が公開された時点で修正の収録を確認し、更新候補に戻します。[リポジトリの固定条件](../../../README.md#doxygen) |


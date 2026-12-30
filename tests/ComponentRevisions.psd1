# ComponentRevisions.psd1
# リポジトリのファイルを使って bin にファイルを置く部品の、版、改訂番号 (Revision)、ファイルの内容のハッシュ値の一覧
# Catalog.Tests.ps1 が、いまの定義とファイルの内容をこの一覧と比べ、改訂番号の増やし忘れを見つけます。
# 版か改訂番号を変えたら、テストが示す新しい内容に置き換えてください。改行の違いは、ハッシュ値に影響しません。
@{
    "git" = @{
        Version = "2.56.1.2"
        Revision = 1
        Files = @(
            "subscripts\Add-MinGW-Path.cmd -> Add-MinGW-Path.cmd: f8b4069a9894a1bd92e34faca31d4b5d6bc0417d956f0857dea7177c4b4a5e31",
            "subscripts\Add-MinGW-Path.ps1 -> Add-MinGW-Path.ps1: 02b4d1a7df477cb2a344707b262f1d845beb9f87a61aee7a23fd9f3ddac59f31",
            "subscripts\Remove-MinGW-Path.cmd -> Remove-MinGW-Path.cmd: 588f803b5d2b906b79ba5fe15b55560722c9dcd53da133b26d1cb0425eee3b7b",
            "subscripts\Remove-MinGW-Path.ps1 -> Remove-MinGW-Path.ps1: c7712c2e2cd8d5c242ac85809bc2c078bebcf02d958b264730655dc21cb7fa3d"
        )
    }
    "vsbt" = @{
        Version = "14.44"
        Revision = 1
        Files = @(
            "subscripts\config\templates\vsbt-env.cmd.template: d2799fab6ee95f125cea5d64511cf81f5d1ae97a5c4beba36b38e4ff933b9e76",
            "subscripts\config\templates\vsbt-env.ps1.template: a4513f6f19d035bb8d931624ffa4c313983eebd89b1b38651f63f5416afb801f"
        )
    }
}

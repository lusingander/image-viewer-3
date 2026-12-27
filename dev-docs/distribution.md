# Phase 6-3　配布の検証

配布物は Apple Silicon 搭載 Mac、macOS 27 向けの `dist/ImageViewer.app`。アプリをコピーするときは `.app` 全体を移す。開発用のスクリプト、テスト画像、計測データ、タグ DB は同梱しない。

## 署名と公証

広く配布する予定がないため、ローカル利用向けに Xcode のアドホック署名を使う。Apple への公証申請は行わない。

`codesign --verify --strict` では署名とアプリの整合性を検証する。別の Mac でダウンロードした場合などは、Gatekeeper によって起動が制限されることがある。[Apple「Mac でアプリを安全に開く」](https://support.apple.com/ja-jp/102445)

将来、外部向けに配布する場合は Developer ID Application 署名、Hardened Runtime、タイムスタンプ、公証とチケット添付を準備し、配布経路を含めて改めて検証する。[Apple「Notarizing macOS software before distribution」](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

## 生成と検証

Xcode のある開発用 Mac でリポジトリのルートから実行する。

```sh
scripts/package.sh
```

[生成スクリプト](../scripts/package.sh)は Release ビルドと `dist/` へのコピー後の両方で[検証スクリプト](../scripts/verify-package.sh)を実行する。既存のアプリは `scripts/verify-package.sh dist/ImageViewer.app` だけで再検証できる。将来アイコンなどのリソースを追加する場合は同梱物の許可リストも更新する。

| 検証項目 | 今回の結果 |
| --- | --- |
| 対象環境 | 実行ファイルは arm64 専用。実行ファイルと Info.plist の最低対応 OS はともに macOS 27.0 |
| 同梱ファイル | 実行ファイル、Info.plist、PkgInfo、署名の CodeResources の 4 ファイルだけ |
| 直接リンク先 | 26 件すべてが OS 標準のフレームワークまたはライブラリ。Swift と SQLite も OS 提供分を使用 |
| コピーと署名 | Release ビルドと配布先の内容が一致。別の場所にコピーしたアプリも検証に成功。署名は `codesign -dv` で `adhoc` を確認 |
| 異常時の検出 | 一時コピーに画像追加、シンボリックリンク追加、最低 OS 変更、外部リンク先への変更、署名除去を個別に行い、全 5 ケースで検証が失敗することを確認 |

一般配布の可否は別途 `syspolicy_check distribution dist/ImageViewer.app` で診断した。アドホック署名の警告と公証チケット不足のエラーで不合格だった。現在の署名方針ではこの診断をリリース生成の成功条件に含めない。

## GitHub Actions での手動ビルド

[Build ImageViewer](../.github/workflows/build.yml) は手動実行専用。デフォルトブランチに反映後、GitHub の **Actions → Build ImageViewer → Run workflow** で対象のブランチを選んで実行する。push やプルリクエストでの自動実行、GitHub Releases への公開は行わない。[GitHub の手動実行手順](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)

1. [xcode-27 ランナー](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)で Xcode 27.2 を選択し、`scripts/test.sh` と `scripts/package.sh` を実行する。
2. `ditto` でアプリを ZIP にまとめ、一時フォルダに展開して `scripts/verify-package.sh` で再検証する。
3. 成功すると実行結果の **Artifacts** から `ImageViewer-macOS-arm64.zip` をダウンロードできる。保存期間は 30 日。ZIP を展開して `ImageViewer.app` を使用する。

**確認結果**　ユーザーが GitHub Actions で手動ビルドを実行し、Artifact からダウンロードした ZIP を展開して `ImageViewer.app` を起動できることを確認した。

署名と公証の方針はローカルビルドと同じ。公開リポジトリの Artifact は GitHub にログインしてリポジトリを読める人もダウンロードできる。[GitHub の Artifact ダウンロード手順](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)

### アクションの更新

ワークフローの `uses:` を変更したら、リポジトリのルートで [`gh actions-lock`](https://github.com/github/gh-actions-lock) を実行する。続けて `gh actions-lock --verify` で検証し、ワークフローと自動生成された [actions.lock](../.github/workflows/actions.lock) の差分を確認して一緒にコミットする。

## 手動確認

**確認結果**　ユーザーが配布版を手動で確認し、同じ Apple Account を使う別の Mac にコピーした場合も問題なく動作した。外付け SSD と異なる Apple Account での動作は未確認。今回の結果だけでは、Apple Account の一致が起動に影響したかは判断できない。

### 再確認する場合の手順

1. 起動中の画像ビューアを終了する。`dist/ImageViewer.app` だけを空のフォルダにコピーし、コピー先から起動する。「フォルダを開いてください」と表示されることを確認する。
2. ⌘O で [test-images](../test-images/) を開く。サブフォルダ込みで 7 枚が表示され、拡大表示と前後移動ができることを確認する。
3. 1 枚に未使用の確認用タグを付ける。⌘Q で終了し、コピー先から再起動して同じ画像フォルダを開く。そのタグを選ぶと 1 枚に絞られることを確認する。必要に応じて確認用タグを画像から外す。
4. 可能なら外付け SSD 上の画像でも閲覧とタグの再読み込みを試す。別の対象 Mac では開発環境を追加せず、起動と手順 2〜3 を試す。起動が制限された場合は警告内容とコピー方法を記録する。

同じ Mac では Debug 版もコピー先のアプリも通常のタグ DB を使う。タグの付け外しは保存される。別の Mac にアプリだけをコピーしてもタグは引き継がれない。

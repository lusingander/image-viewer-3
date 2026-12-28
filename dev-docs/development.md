# 画像ビューアの開発手順

変更する機能の[仕様](specification.md)と影響範囲を確認し、動作を確認できる単位で実装する。各段階でビルドとテストを実行し、確認用の `.app`、試す操作と期待結果、検証済み・未確認の範囲を共有する。GUI はユーザーが手動で確認し、問題があれば同じ段階で修正する。仕様が変わったら仕様書も更新する。

## 実装の参照先

Swift 6 と SwiftUI を使い、SwiftUI で実現できない操作に限り AppKit を使う。[ImageViewer/](../ImageViewer/) に画面、[ImageViewerCore/](../ImageViewerCore/) にアプリと[単体テスト](../ImageViewerTests/)で共有する処理を置く。

| 変更箇所 | 実装と注意点 |
| --- | --- |
| フォルダとウィンドウ | [ContentView](../ImageViewer/ContentView.swift) がウィンドウごとの設定と検索条件を保持する。フォルダや再帰設定の変更時には右ペインを作り直す。[FolderScanner](../ImageViewerCore/FolderScanner.swift) はツリーの子フォルダ取得と画像の走査を担当する。 |
| 一覧と検索 | [ImageBrowser](../ImageViewer/ImageBrowser.swift) はウィンドウの設定や検索条件を [ImageBrowserModel](../ImageViewerCore/ImageBrowserModel.swift) に渡す。モデルが [ImageList](../ImageViewerCore/ImageFile.swift) に走査結果を順次マージする。グリッドのちらつきを抑えるため、走査結果の反映は原則として前回から 200 ミリ秒以上空ける。反映済みの画像が絞り込み前の総数で 48 枚未満のとき、並び順が変わったとき、走査が完了したときは待たずに反映する。並べ替え時は大量の行移動を避けるため一覧を再構築し、選択と列幅は外側で保持する。 |
| 選択と移動 | [ImageNavigation](../ImageViewerCore/ImageNavigation.swift) が入力のたびに最新の選択位置と移動先を求める。[ImageGrid](../ImageViewer/ImageGrid.swift) はリサイズ直後の上下移動と自動スクロールに描画と同じ列数を使う。[ImageTable](../ImageViewer/ImageTable.swift) は列見出しの並び順をメニューと共有する。 |
| 画像の読み込み | [ThumbnailLoader](../ImageViewerCore/ThumbnailLoader.swift) が Image I/O で縮小し、同時処理数とキャッシュ容量を制限する。[ImageViewerPane](../ImageViewer/ImageViewerPane.swift) は前後の先読みと拡大操作、[ImageViewport](../ImageViewerCore/ImageViewport.swift) は倍率、拡大・縮小後の表示位置と再読み込みに必要な解像度を計算する。 |
| SQLite | [AppDatabase](../ImageViewerCore/AppDatabase.swift) が接続とテーブルの初期化を担当し、[履歴](../ImageViewerCore/AppDatabase+RecentFolders.swift)と[タグ](../ImageViewerCore/AppDatabase+Tags.swift)の操作を同じ接続で直列化する。 |
| 最近開いたフォルダ | [WelcomeView](../ImageViewer/WelcomeView.swift) が履歴を表示する。起点を開く処理は ContentView にまとめ、[RecentFolders](../ImageViewerCore/RecentFolders.swift) が保存・消去後に他のウィンドウに更新を通知する。 |
| タグ | [タグ名の検証](../ImageViewerCore/TagName.swift)を入力欄と DB で共有する。[TagLibrary](../ImageViewerCore/TagLibrary.swift) が保存後に全ウィンドウに通知する。[TagMatches](../ImageViewerCore/ImageFilter.swift) はタグ条件・更新番号・再試行を基に該当パスを再取得する。 |
| タグの管理 | [左ペイン](../ImageViewer/TagSidebar.swift)と[管理画面](../ImageViewer/TagManager.swift)で[名前変更](../ImageViewer/RenameTagSheet.swift)と[削除確認](../ImageViewer/DeleteTagSheet.swift)を共用する。各ウィンドウの [ImageFilter](../ImageViewerCore/ImageFilter.swift) はタグ ID を使って選択中の名前を更新し、削除時はその条件のみを解除する。 |

走査・画像処理・検索はメインスレッドを塞がないようにする。キャンセルされた処理の結果は破棄する。検索結果を反映する前に、検索条件、走査済み枚数、並び順が現在の一覧と一致することを確認する。

## ビルドとテスト

Xcode の共有スキームは `ImageViewer`。リポジトリのルートで実行する。

| コマンド | 内容 |
| --- | --- |
| `scripts/build.sh` | Debug 版を `build/DerivedData/Build/Products/Debug/ImageViewer.app` に生成 |
| `scripts/test.sh` | Swift Testing の単体テストを実行。データ保存、複雑な分岐、不具合の再発防止を優先する |
| `scripts/package.sh` | Release 版を `dist/ImageViewer.app` に生成し、コピー前後に検証 |
| `scripts/verify-package.sh dist/ImageViewer.app` | 既存のアプリの同梱物、対象 OS、アーキテクチャ、直接リンク先、署名を検証 |

### 変更箇所に応じた手動確認

- Finder から `test-images` をホーム画面にドラッグする。枠が表示され、領域外への移動や Esc で消えることを確認する。ドロップするとサブフォルダ込みで 7 枚が表示され、履歴の先頭に入る。
- 2 ウィンドウで、片方のツリー、グリッド、リスト、拡大表示に順に別のフォルダをドロップする。対象のウィンドウだけが新しい起点の一覧に切り替わり、検索・タグ条件が解除され、表示設定は維持されることを確認する。画像の拡大時のドラッグ移動や検索欄の文字編集も試す。
- 画像単体、パッケージ、シンボリックリンク、複数フォルダ、フォルダと画像の混在ではドロップしても表示と履歴が変わらず、複数項目では枠が出ないことを確認する。
- 起点を 6 件開き、新規ウィンドウと再起動後に最新 5 件が並ぶことを確認する。履歴の行をクリックして開くと先頭に移り、ツリー内の移動では順序が変わらない。開けない項目ではエラー後も履歴が残る。
- ホーム画面を 2 ウィンドウで表示し、行にポインタを重ねたときに右端に現れる「×」と右クリックの「履歴から削除」をそれぞれ試す。フォルダは開かず、確認なしで両方の画面から対象の行だけが消えることを確認する。最後の 1 件を削除すると履歴欄全体が消える。「履歴をすべて消去」は Debug 版と配布版で共有する履歴を確認なしで全件削除する。
- 一覧と拡大表示の両方で、ツールバーの家のアイコンからホームに戻る。履歴の順序と別ウィンドウの表示が変わらず、同じ起点を開き直すと子フォルダや画像の選択、検索・タグ条件が解除されていることを確認する。表示形式、並び順、サムネイルサイズ、サブフォルダを含める設定は維持される。
- 大量の画像を走査中にホームに戻り、すぐに別のフォルダを開いても前の画像やタグ候補が混ざらないことを確認する。
- [test-images/](../test-images/) を開くと、サブフォルダ込みで 7 枚、直下のみで 3 枚。サブフォルダ込みで `.PNG` を検索すると 4 枚。グリッドとリストの切り替えや並べ替えでも選択が残る。
- `test-images` を起点に `寒色` を選び、サブフォルダ込みで `05-六角形.gif` を選択する。グリッドとリストの両方で `06-星.png` を右クリックし、「Finder で開く」で `夜` フォルダが開き、「相対パスをコピー」で `寒色/夜/06-星.png` が得られることを確認する。検索欄に `.gif` を入力してからツリーの `暖色` を右クリックし、絶対パスをコピーしても `寒色` と画像の選択、検索条件が維持されることを確認する。
- グリッドをリサイズした直後に上下キーで同じ列を移動できる。`07-拡大チェック.png` で原寸表示とドラッグを、`寒色/夜` で画像が 1 枚のときの前後移動を確認する。
- ファイル名昇順で 02・04・06 に同じ未使用のタグを付けて絞り込む。04 を開き、表示中の画像から順にタグを外すと、06、02、検索結果なしの一覧へと移る。手動確認でのタグ編集は通常の DB に保存される。
- 手動確認には専用の新しいタグを使う。別フォルダの画像 2 枚に同じタグを付け、2 ウィンドウで絞り込む。左ペインで名前を変更し、両方で選択が残ることを確認する。一方で削除確認を開き、他方でタグを外すと、確認した枚数のままでは削除できない。再読み込み後に削除し、他のタグやファイル名の条件が残ることを確認する。
- 最後の画像から「×」で外したタグが「タグを管理…」で 0 枚と表示され、検索・名前変更・削除ができることを確認する。未使用タグと重複する名前への変更は拒否される。

## 大量画像での性能確認

初回のみ `scripts/benchmark.sh generate` でテスト画像を複製し、専用 DB とともに `build/benchmark/` に生成する（約 3 GiB）。通常のタグ DB は使わない。生成済みのデータは再利用できる。リポジトリを移動すると DB 内の絶対パスが一致しなくなるため、生成先を退避して再生成する。

`scripts/benchmark.sh run` は直下 1 万枚、直下 5 万枚、100 フォルダ × 500 枚の 3 条件を各 3 回計測し、CSV を標準出力に書き出す。変更前後を同じ環境で測り、条件ごとの中央値を比較する。

- 初回バッチ取得、一覧更新を含む走査、キャンセル、並べ替え、ファイル名検索、タグ検索、常駐メモリを測る。タグ検索時間には DB からのパス取得と全画像との照合を含む。[計測コード](../scripts/benchmark/Measure.swift)を参照。
- 画面描画や画像デコードは計測対象外。走査中もスクロールや並べ替えができ、フォルダを切り替えると前の画像が混ざらないことを手動で確認する。`nested50k` で `MATCH` を検索すると 5,000 / 50,000 枚になる。

## 配布と CI

配布物はアドホック署名した `ImageViewer.app` 単体。公証は行わない。入手経路によっては macOS が起動を制限する。[Apple の案内](https://support.apple.com/ja-jp/102445)を参照。リソースを追加するときは[配布物の許可リスト](../scripts/verify-package.sh)も更新する。

GitHub の **Actions → [Build ImageViewer](../.github/workflows/build.yml) → Run workflow** から手動で実行する。単体テストと Release ビルド、ZIP 展開後の検証が成功すると、実行結果の **Artifacts** から `ImageViewer-macOS-arm64.zip` を 30 日間取得できる。公開リポジトリでは他の利用者もダウンロードできるため、個人データを含めない。

アクションの `uses:` を変更したら、[`gh actions-lock`](https://github.com/github/gh-actions-lock) で [actions.lock](../.github/workflows/actions.lock) を再生成し、`gh actions-lock --verify` で検証する。ワークフローとロックファイルの差分を確認し、一緒にコミットする。

# 開発と不具合調査

[仕様書](specification.md)で変更対象と影響範囲を確認し、[AGENTS.md](../AGENTS.md) の手順で検証する。Swift 6・SwiftUI の画面は [ImageViewer](../ImageViewer/)、共有ロジックは [ImageViewerCore](../ImageViewerCore/)、Swift Testing のテストは [ImageViewerTests](../ImageViewerTests/) にある。

## 症状別の調査先

| 症状 | 最初に確認する処理 | 関連テスト |
| --- | --- | --- |
| 起点の切り替えやドロップ後に古い状態が残る | [ContentView](../ImageViewer/ContentView.swift) の `open` と `.id`、[FolderScanner](../ImageViewerCore/FolderScanner.swift) の受け入れ判定と列挙 | [FolderScannerTests](../ImageViewerTests/FolderScannerTests.swift) |
| メニューの対象ウィンドウや有効状態が違う | [ImageViewerCommands](../ImageViewer/ImageViewerCommands.swift) と [ContentView](../ImageViewer/ContentView.swift)・[ImageBrowser](../ImageViewer/ImageBrowser.swift) の `focusedSceneValue` | 手動確認 |
| 履歴の順序や別ウィンドウへの反映がおかしい | [ContentView](../ImageViewer/ContentView.swift) の履歴読み込み → [RecentFolders](../ImageViewerCore/RecentFolders.swift) → [履歴の SQL](../ImageViewerCore/AppDatabase+RecentFolders.swift) | [RecentFoldersTests](../ImageViewerTests/RecentFoldersTests.swift) |
| コピーしたパスの基準が違う | [FileMenus](../ImageViewer/FileMenus.swift) の起点と [RelativePath](../ImageViewerCore/RelativePath.swift) | [RelativePathTests](../ImageViewerTests/RelativePathTests.swift) |
| 走査中に一覧が戻る、検索結果や順序が違う | [ImageBrowser](../ImageViewer/ImageBrowser.swift) の各 `.task` → [ImageBrowserModel](../ImageViewerCore/ImageBrowserModel.swift) → [ImageList](../ImageViewerCore/ImageFile.swift) | [非同期更新](../ImageViewerTests/ImageBrowserModelTests.swift)、[並べ替えと検索](../ImageViewerTests/ImageListTests.swift) |
| リサイズや絞り込み後に選択がずれる | [ImageGrid](../ImageViewer/ImageGrid.swift) の列数、[ImageTable](../ImageViewer/ImageTable.swift) の並び順、[ImageNavigation](../ImageViewerCore/ImageNavigation.swift) の移動先 | [グリッド](../ImageViewerTests/ThumbnailGridLayoutTests.swift)、[移動](../ImageViewerTests/ImageNavigationTests.swift) |
| 画像が粗い、拡大位置がずれる | [ImageViewerPane](../ImageViewer/ImageViewerPane.swift) の先読み、[ImageViewport](../ImageViewerCore/ImageViewport.swift) の要求解像度、[ThumbnailLoader](../ImageViewerCore/ThumbnailLoader.swift) の縮小・同時処理数・キャッシュ | [倍率と位置](../ImageViewerTests/ImageViewportTests.swift)、[読み込み](../ImageViewerTests/ThumbnailLoaderTests.swift) |
| タグの保存や候補の更新に失敗する | [TagName](../ImageViewerCore/TagName.swift) の共通検証、[タグの SQL](../ImageViewerCore/AppDatabase+Tags.swift)、[TagLibrary](../ImageViewerCore/TagLibrary.swift) の保存後の通知 | [DB](../ImageViewerTests/DatabaseTagTests.swift)、[通知と候補](../ImageViewerTests/TagLibraryTests.swift) |
| 名前変更・削除が検索条件に反映されない | [左ペイン](../ImageViewer/TagSidebar.swift)と[管理画面](../ImageViewer/TagManager.swift)が共用する[名前変更](../ImageViewer/RenameTagSheet.swift)・[削除確認](../ImageViewer/DeleteTagSheet.swift)、[ImageFilter](../ImageViewerCore/ImageFilter.swift) のタグ ID | [TagManagementTests](../ImageViewerTests/TagManagementTests.swift) |

### 走査と検索の更新順序

1. `ContentView` がウィンドウごとに設定と検索条件を保持する。選択フォルダ・再帰設定・起点を開くたびに増える `revision` のいずれかが変わると右ペインを作り直す。条件のリセットは `selection ?? root` の変化で判定する。
2. `ImageBrowserModel.scan` がバッチを並べ替えてマージし、`publish` が絞り込み前の `allImages` を更新する。ちらつきを抑えるためグリッドは原則 200 ms 間隔。反映済みが 48 枚未満、並び順変更、走査完了、リスト表示では待たない。
3. `TagMatches` はタグ ID 集合・ライブラリ更新番号・再試行番号で該当パスを再取得する。文字入力・並べ替え・走査の進行だけなら再利用する。`ImageList.filtered` に渡すパスの `nil` は制限なし、空集合は該当なしを表す。
4. `apply` は非同期処理後にキャンセル、ファイル名、タグクエリ、走査済み枚数、並び順を再確認してから `navigation.list` を更新する。並べ替え時は大量の行移動を避けるため `.id(list.sort)` で一覧を作り直し、選択と列幅は外側に保持する。

## ビルドとテスト

Xcode の共有スキームは `ImageViewer`。リポジトリのルートで実行する。

| コマンド | 内容 |
| --- | --- |
| `scripts/build.sh` | Debug 版を `build/DerivedData/Build/Products/Debug/ImageViewer.app` に生成 |
| `scripts/test.sh` | Swift Testing の単体テストを実行。データ保存、複雑な分岐、不具合の再発防止を優先する |
| `scripts/package.sh` | Release 版を `dist/ImageViewer.app` に生成し、コピー前後に検証 |
| `scripts/verify-package.sh dist/ImageViewer.app` | 既存のアプリの同梱物、対象 OS、アーキテクチャ、直接リンク先、署名を検証 |

### About のビルド情報

ImageViewer ターゲットの Generate Credits フェーズで [generate-credits.sh](../scripts/generate-credits.sh) を実行し、署名前に `Contents/Resources/Credits.rtf` を生成する。Debug・Release とも差分ビルドでも毎回更新する。Git 情報を取得できない場合は警告を出してビルドを続行する。

About を開き、Commit が `git rev-parse --short HEAD` と作業ツリーの状態に合っていること、Built がビルド時の日本時間になっていることを確認する。

### 手動確認の再現例

**Debug 版と配布版は同じ DB を使う。** 履歴の更新・消去は配布版にも反映される。タグの確認には新しい専用タグを使う。以下は [test-images](../test-images/) を起点に、変更に関係する項目をユーザーが確認する。

| 対象 | 操作と期待結果 |
| --- | --- |
| ファイルメニュー | ⌘N でホームを追加し、⌘O でフォルダを開く。元のウィンドウだけで履歴を開き直す。両方の履歴が同じ順に更新され、手前のウィンドウだけが移動する。一覧で画像を選ぶと「選択した画像を開く」が有効になり、拡大表示に移ると無効になる |
| ドロップ | Finder からホームにドラッグし、Esc で枠が消えることを確認する。ドロップすると 7 枚を表示し、履歴の先頭に入る。画像単体や複数項目では表示と履歴が変わらない |
| 状態の分離 | 2 ウィンドウの片方で走査中にホームへ戻り、別の起点を開く。前の画像・タグ候補・検索条件が混ざらず、表示設定と他方の閲覧状態は残る |
| 履歴 | 起点を 6 件開き、新規ウィンドウと再起動後に最新 5 件が並ぶ。ツリー内の移動では順序が変わらず、開けない履歴も残る |
| 走査・検索 | 直下 3 枚、再帰 7 枚、再帰で `.PNG` は 4 枚。表示形式や並び順を変えても選択が残る |
| 右クリック | `寒色` で `05-六角形.gif` を選び、再帰表示で `06-星.png` の相対パスをコピーする。選択は変わらず、結果は `寒色/夜/06-星.png` |
| 移動・拡大 | リサイズ直後に上下キーで同じ列を移動する。`07-拡大チェック.png` で原寸表示とドラッグ、`寒色/夜` で 1 枚のときに前後移動しないことを確認する |
| 絞り込み | ファイル名昇順で 02・04・06 に同じタグを付けて絞り込む。04 を開き、順にタグを外すと 06 → 02 → 結果なしの一覧に移る。管理画面には 0 枚で残る |
| タグの競合 | 別フォルダの画像 2 枚に同じタグを付け、2 ウィンドウで絞り込む。改名後も両方で選択が残る。一方で削除確認を開き、他方で関連を 1 件外すと、元の件数では削除できない |

## 大量画像での性能確認

初回のみ `scripts/benchmark.sh generate` でテスト画像を複製し、専用 DB とともに `build/benchmark/` に生成する（約 3 GiB）。通常のタグ DB は使わない。生成済みのデータは再利用できる。リポジトリを移動すると DB 内の絶対パスが一致しなくなるため、生成先を退避して再生成する。

`scripts/benchmark.sh run` は直下 1 万枚、直下 5 万枚、100 フォルダ × 500 枚の 3 条件を各 3 回計測し、CSV を標準出力に書き出す。変更前後を同じ環境で測り、条件ごとの中央値を比較する。

- 初回バッチ取得、一覧更新を含む走査、キャンセル、並べ替え、ファイル名検索、タグ検索、常駐メモリを測る。タグ検索時間には DB からのパス取得と全画像との照合を含む。[計測コード](../scripts/benchmark/Measure.swift)を参照。
- 画面描画や画像デコードは計測対象外。走査中もスクロールや並べ替えができ、フォルダを切り替えると前の画像が混ざらないことを手動で確認する。`nested50k` で `MATCH` を検索すると 5,000 / 50,000 枚になる。

## 配布と CI

配布物はアドホック署名した未公証の `ImageViewer.app` 単体。リソース追加時は[同梱物の許可リスト](../scripts/verify-package.sh)も更新する。

[Build ImageViewer](../.github/workflows/build.yml) は手動実行。単体テスト、Release ビルド、ZIP 展開後の検証を経て `ImageViewer-macOS-arm64.zip` を生成する。

アクションの `uses:` を変更したら、[`gh actions-lock`](https://github.com/github/gh-actions-lock) で [actions.lock](../.github/workflows/actions.lock) を再生成し、`gh actions-lock --verify` で検証する。ワークフローとロックファイルの差分を確認し、一緒にコミットする。

## SQLite の調査と保守

保存先は `~/Library/Application Support/image-viewer-3/data.sqlite3`。単体テストは一時 DB を使う。[AppDatabase](../ImageViewerCore/AppDatabase.swift) が初回アクセス時に不足テーブルを作成し、同じ接続で操作を直列化する。[SQLiteConnection](../ImageViewerCore/SQLiteConnection.swift) は接続ごとにトランザクション開始前に外部キー制約を有効にする。

- `recent_folders` は ID 降順。同じパスの削除、登録、最新 5 件を超えた分の削除を一括で確定する。
- `images`・`tags`・`image_tags` の登録は同一トランザクションで行う。改名は `tags.name` のみ更新する。削除はトランザクション内で確認内容を照合し、`tags` の削除に伴い `ON DELETE CASCADE` で関連を消す。

### フォルダ移動後の手動更新

関連は画像 ID を参照するため、タグの移行には `images.path` だけを更新する。履歴は別途開き直して登録する。SQL を変更するときは [FolderMoveTests](../ImageViewerTests/FolderMoveTests.swift) の更新文も合わせる。

アプリを終了し、DB のバックアップを取る。移動元と移動先のフォルダの絶対パスを、それぞれ末尾に `/` を一つ付けて `:old_prefix` と `:new_prefix` にバインドする。末尾の区切りで似た名前の隣接フォルダを除外し、文字列の先頭だけを置換する。

```sql
BEGIN IMMEDIATE;

SELECT path AS old_path,
       :new_prefix || substr(path, length(:old_prefix) + 1) AS new_path
FROM images
WHERE substr(path, 1, length(:old_prefix)) = :old_prefix;
```

対象と変更後のパスを確認し、意図どおりなら同じ接続・同じパラメータで次を実行する。中止する場合は `ROLLBACK;` を実行する。

```sql
UPDATE OR ROLLBACK images
SET path = :new_prefix || substr(path, length(:old_prefix) + 1)
WHERE substr(path, 1, length(:old_prefix)) = :old_prefix;

SELECT changes() AS updated_count;
```

更新件数を確認して `COMMIT;` で確定する。確定前なら `ROLLBACK;` で取り消せる。パスの一意制約に違反した場合は更新全体が自動で取り消される。エラー時は処理を止め、衝突したレコードを確認する。
